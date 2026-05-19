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

public struct ProcessCommandRunner: CommandRunning {
    public init() {}

    public func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult {
        guard let executableURL = Self.findExecutable(named: command) else {
            throw CommandError.executableNotFound(command)
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let outputPipe = Pipe()
            let errorPipe = Pipe()

            process.executableURL = executableURL
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            process.terminationHandler = { finishedProcess in
                let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: outputData, encoding: .utf8) ?? ""
                let error = String(data: errorData, encoding: .utf8) ?? ""
                continuation.resume(returning: CommandResult(
                    exitCode: finishedProcess.terminationStatus,
                    standardOutput: output,
                    standardError: error
                ))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: CommandError.launchFailed(error.localizedDescription))
            }
        }
    }

    private static func findExecutable(named command: String) -> URL? {
        let searchPaths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]

        for path in searchPaths {
            let url = URL(fileURLWithPath: path).appendingPathComponent(command)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }

        return nil
    }
}
