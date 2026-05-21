import Foundation

public protocol CommandRunning: Sendable {
    func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult
}

public struct CommandResult: Equatable, Sendable {
    public let exitCode: Int32
    public let standardOutput: String
    public let standardError: String

    public init(exitCode: Int32, standardOutput: String, standardError: String) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

public enum CommandError: Error, Equatable, LocalizedError {
    case executableNotFound(String)
    case launchFailed(String)
    case commandFailed(command: String, exitCode: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let command):
            "找不到命令 \(command)，请先在系统中安装它。"
        case .launchFailed(let message):
            "命令启动失败：\(message)"
        case .commandFailed(let command, let exitCode, let message):
            "\(command) 执行失败（退出码 \(exitCode)）：\(message.isEmpty ? "没有错误输出。" : message)"
        }
    }
}

private final class RunningProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var isCancelled = false

    func set(_ process: Process) {
        let shouldTerminate: Bool
        lock.lock()
        self.process = process
        shouldTerminate = isCancelled
        lock.unlock()

        if shouldTerminate {
            terminateIfRunning(process)
        }
    }

    func cancel() {
        let process: Process?
        lock.lock()
        isCancelled = true
        process = self.process
        lock.unlock()

        if let process {
            terminateIfRunning(process)
        }
    }

    func terminateIfCancelled() {
        let process: Process?
        let shouldTerminate: Bool
        lock.lock()
        process = self.process
        shouldTerminate = isCancelled
        lock.unlock()

        if shouldTerminate, let process {
            terminateIfRunning(process)
        }
    }

    func clear() {
        lock.withLock {
            process = nil
        }
    }

    private func terminateIfRunning(_ process: Process) {
        if process.isRunning {
            process.terminate()
        }
    }
}

public struct ProcessCommandRunner: CommandRunning {
    public init() {}

    public func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult {
        guard let executableURL = Self.findExecutable(named: command) else {
            throw CommandError.executableNotFound(command)
        }

        try Task.checkCancellation()

        let runningProcess = RunningProcess()
        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                let outputPipe = Pipe()
                let errorPipe = Pipe()

                process.executableURL = executableURL
                process.arguments = arguments
                process.currentDirectoryURL = workingDirectory
                process.environment = Self.launchEnvironment()
                process.standardOutput = outputPipe
                process.standardError = errorPipe
                runningProcess.set(process)

                process.terminationHandler = { finishedProcess in
                    let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: outputData, encoding: .utf8) ?? ""
                    let error = String(data: errorData, encoding: .utf8) ?? ""
                    runningProcess.clear()
                    continuation.resume(returning: CommandResult(
                        exitCode: finishedProcess.terminationStatus,
                        standardOutput: output,
                        standardError: error
                    ))
                }

                do {
                    try process.run()
                    runningProcess.terminateIfCancelled()
                } catch {
                    runningProcess.clear()
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        continuation.resume(throwing: CommandError.launchFailed(error.localizedDescription))
                    }
                }
            }
        } onCancel: {
            runningProcess.cancel()
        }
        try Task.checkCancellation()
        return result
    }

    static func executableSearchPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        var paths: [String] = []
        var seen = Set<String>()

        func appendPath(_ path: String) {
            let normalizedPath: String
            if path == "~" {
                normalizedPath = homeDirectory.path
            } else if path.hasPrefix("~/") {
                normalizedPath = homeDirectory.appendingPathComponent(String(path.dropFirst(2))).path
            } else {
                normalizedPath = path
            }

            guard !normalizedPath.isEmpty, !seen.contains(normalizedPath) else {
                return
            }
            seen.insert(normalizedPath)
            paths.append(normalizedPath)
        }

        environment["PATH"]?
            .split(separator: ":", omittingEmptySubsequences: true)
            .forEach { appendPath(String($0)) }

        [
            homeDirectory.appendingPathComponent(".npm-global/bin").path,
            homeDirectory.appendingPathComponent(".local/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ].forEach(appendPath)

        return paths
    }

    static func launchEnvironment(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String: String] {
        var launchEnvironment = environment
        launchEnvironment["PATH"] = executableSearchPaths(
            environment: environment,
            homeDirectory: homeDirectory
        ).joined(separator: ":")
        return launchEnvironment
    }

    private static func findExecutable(named command: String) -> URL? {
        for path in executableSearchPaths() {
            let url = URL(fileURLWithPath: path).appendingPathComponent(command)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }

        return nil
    }
}
