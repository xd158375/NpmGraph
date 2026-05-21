import Foundation

public enum PackageInventoryTarget: Equatable, Sendable {
    case project(directoryURL: URL, packageManager: PackageManager)
    case global(nodeModulesURL: URL?)
}

public enum PackageInventoryError: Error, Equatable, LocalizedError {
    case invalidPackageSpecifier
    case invalidInstallCommand
    case invalidPackageName
    case unsupportedRecordSource
    case missingInstalledPackage(String)
    case invalidPackageJSON(String)
    case commandFailed(command: String, exitCode: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidPackageSpecifier:
            "包名、版本范围或 URL 不能为空。"
        case .invalidInstallCommand:
            "请输入 npm install、npm i、pnpm add 或 yarn add 开头的安装命令。"
        case .invalidPackageName:
            "包名不能为空。"
        case .unsupportedRecordSource:
            "这条记录没有可直接管理的本地安装目录。"
        case .missingInstalledPackage(let path):
            "未找到已安装包目录：\(path)"
        case .invalidPackageJSON(let message):
            "package.json 格式无效：\(message)"
        case .commandFailed(let command, let exitCode, let message):
            "\(command) 执行失败（退出码 \(exitCode)）：\(message.isEmpty ? "没有错误输出。" : message)"
        }
    }
}

public struct PackageInventoryManager: @unchecked Sendable {
    private let runner: CommandRunning
    private let fileManager: FileManager

    public init(
        runner: CommandRunning = ProcessCommandRunner(),
        fileManager: FileManager = .default
    ) {
        self.runner = runner
        self.fileManager = fileManager
    }

    public func install(
        specifier: String,
        dependencyType: DependencyType,
        target: PackageInventoryTarget
    ) async throws {
        let specifier = specifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !specifier.isEmpty else {
            throw PackageInventoryError.invalidPackageSpecifier
        }

        let command: String
        let arguments: [String]
        let workingDirectory: URL

        switch target {
        case .project(let directoryURL, let packageManager):
            command = packageManager.executableName
            arguments = packageManager.installArguments(specifier: specifier, dependencyType: dependencyType)
            workingDirectory = directoryURL
        case .global:
            command = PackageManager.npm.executableName
            arguments = ["install", "-g", specifier]
            workingDirectory = FileManager.default.homeDirectoryForCurrentUser
        }

        try await runAndValidate(command, arguments: arguments, workingDirectory: workingDirectory)
    }

    public func install(commandLine: String, target: PackageInventoryTarget) async throws {
        let command = try InstallCommand.parse(commandLine)

        let workingDirectory: URL
        switch target {
        case .project(let directoryURL, _):
            workingDirectory = directoryURL
        case .global:
            workingDirectory = FileManager.default.homeDirectoryForCurrentUser
        }

        try await runAndValidate(command.executable, arguments: command.arguments, workingDirectory: workingDirectory)
    }

    public func uninstall(name: String, target: PackageInventoryTarget) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw PackageInventoryError.invalidPackageName
        }

        let command: String
        let arguments: [String]
        let workingDirectory: URL

        switch target {
        case .project(let directoryURL, let packageManager):
            command = packageManager.executableName
            arguments = packageManager.uninstallArguments(name: name)
            workingDirectory = directoryURL
        case .global:
            command = PackageManager.npm.executableName
            arguments = ["uninstall", "-g", name]
            workingDirectory = FileManager.default.homeDirectoryForCurrentUser
        }

        try await runAndValidate(command, arguments: arguments, workingDirectory: workingDirectory)
    }

    public func latestVersion(for name: String, workingDirectory: URL) async throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw PackageInventoryError.invalidPackageName
        }

        let result = try await runAndValidate(
            PackageManager.npm.executableName,
            arguments: ["view", name, "version"],
            workingDirectory: workingDirectory
        )
        return result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func updateToLatest(
        name: String,
        dependencyType: DependencyType?,
        target: PackageInventoryTarget
    ) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw PackageInventoryError.invalidPackageName
        }

        let command: String
        let arguments: [String]
        let workingDirectory: URL

        switch target {
        case .project(let directoryURL, let packageManager):
            command = packageManager.executableName
            if let dependencyType {
                arguments = packageManager.installArguments(
                    specifier: "\(name)@latest",
                    dependencyType: dependencyType
                )
            } else {
                arguments = packageManager.updateArguments(name: name)
            }
            workingDirectory = directoryURL
        case .global:
            command = PackageManager.npm.executableName
            arguments = ["install", "-g", "\(name)@latest"]
            workingDirectory = FileManager.default.homeDirectoryForCurrentUser
        }

        try await runAndValidate(command, arguments: arguments, workingDirectory: workingDirectory)
    }

    public func deleteInstalledPackage(record: LocalPackageRecord) throws {
        let packageURL = try installedPackageURL(for: record)
        guard fileManager.fileExists(atPath: packageURL.path) else {
            throw PackageInventoryError.missingInstalledPackage(packageURL.path)
        }
        try fileManager.removeItem(at: packageURL)
    }

    public func updateInstalledPackageMetadata(
        record: LocalPackageRecord,
        name: String,
        version: String,
        resolvedURL: String?
    ) throws {
        let packageURL = try installedPackageURL(for: record)
        let manifestURL = packageURL.appendingPathComponent("package.json")
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            throw PackageInventoryError.missingInstalledPackage(manifestURL.path)
        }

        let data = try Data(contentsOf: manifestURL)
        let rawObject = try JSONSerialization.jsonObject(with: data)
        guard var package = rawObject as? [String: Any] else {
            throw PackageInventoryError.invalidPackageJSON("顶层结构必须是 JSON 对象。")
        }

        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw PackageInventoryError.invalidPackageName
        }
        guard !version.isEmpty else {
            throw PackageManifestEditError.invalidDependencyVersion
        }

        package["name"] = name
        package["version"] = version

        if let resolvedURL, !resolvedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            package["_resolved"] = resolvedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            package.removeValue(forKey: "_resolved")
        }

        let output = try JSONSerialization.data(withJSONObject: package, options: [.prettyPrinted, .withoutEscapingSlashes])
        try (String(decoding: output, as: UTF8.self) + "\n").write(to: manifestURL, atomically: true, encoding: .utf8)
    }

    public static func installedPackageURL(for record: LocalPackageRecord) throws -> URL {
        switch record.source {
        case .projectInstall:
            return appendPackagePath(
                name: record.name,
                to: URL(fileURLWithPath: record.sourcePath).appendingPathComponent("node_modules")
            )
        case .globalInstall:
            return appendPackagePath(name: record.name, to: URL(fileURLWithPath: record.sourcePath))
        case .manifestDeclaration:
            throw PackageInventoryError.unsupportedRecordSource
        }
    }

    private func installedPackageURL(for record: LocalPackageRecord) throws -> URL {
        try Self.installedPackageURL(for: record)
    }

    private static func appendPackagePath(name: String, to nodeModulesURL: URL) -> URL {
        let parts = name.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        return parts.reduce(nodeModulesURL) { url, part in
            url.appendingPathComponent(part)
        }
    }

    @discardableResult
    private func runAndValidate(
        _ command: String,
        arguments: [String],
        workingDirectory: URL
    ) async throws -> CommandResult {
        try Task.checkCancellation()
        let result = try await runner.run(command, arguments: arguments, workingDirectory: workingDirectory)
        try Task.checkCancellation()
        if result.exitCode != 0 {
            throw PackageInventoryError.commandFailed(
                command: command,
                exitCode: result.exitCode,
                message: result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return result
    }
}

private struct InstallCommand {
    let executable: String
    let arguments: [String]

    static func parse(_ commandLine: String) throws -> InstallCommand {
        var tokens = try tokenize(commandLine)
        if tokens.first == "$" {
            tokens.removeFirst()
        }

        guard tokens.count >= 2 else {
            throw PackageInventoryError.invalidInstallCommand
        }

        let executable = tokens[0]
        let subcommand = tokens[1]
        let arguments = Array(tokens.dropFirst())

        guard isSupportedInstallCommand(executable: executable, subcommand: subcommand),
              !containsShellControlToken(arguments)
        else {
            throw PackageInventoryError.invalidInstallCommand
        }

        return InstallCommand(executable: executable, arguments: arguments)
    }

    private static func isSupportedInstallCommand(executable: String, subcommand: String) -> Bool {
        switch executable {
        case "npm":
            subcommand == "install" || subcommand == "i"
        case "pnpm":
            subcommand == "install" || subcommand == "i" || subcommand == "add"
        case "yarn":
            subcommand == "install" || subcommand == "add"
        default:
            false
        }
    }

    private static func containsShellControlToken(_ tokens: [String]) -> Bool {
        tokens.contains { token in
            [";", "&&", "||", "|", ">", ">>", "<"].contains(token)
        }
    }

    private static func tokenize(_ commandLine: String) throws -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var isEscaping = false

        for character in commandLine.trimmingCharacters(in: .whitespacesAndNewlines) {
            if isEscaping {
                current.append(character)
                isEscaping = false
                continue
            }

            if character == "\\" {
                isEscaping = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                continue
            }

            if character == "\"" || character == "'" {
                quote = character
                continue
            }

            if character.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                continue
            }

            current.append(character)
        }

        guard quote == nil, !isEscaping else {
            throw PackageInventoryError.invalidInstallCommand
        }

        if !current.isEmpty {
            tokens.append(current)
        }

        return tokens
    }
}

private extension PackageManager {
    func installArguments(specifier: String, dependencyType: DependencyType) -> [String] {
        switch self {
        case .npm:
            ["install", specifier] + npmSaveFlag(for: dependencyType)
        case .pnpm:
            ["add", specifier] + pnpmSaveFlag(for: dependencyType)
        case .yarn:
            ["add", specifier] + yarnSaveFlag(for: dependencyType)
        }
    }

    func uninstallArguments(name: String) -> [String] {
        switch self {
        case .npm:
            ["uninstall", name]
        case .pnpm:
            ["remove", name]
        case .yarn:
            ["remove", name]
        }
    }

    func updateArguments(name: String) -> [String] {
        switch self {
        case .npm:
            ["update", name]
        case .pnpm:
            ["update", name, "--latest"]
        case .yarn:
            ["upgrade", name, "--latest"]
        }
    }

    private func npmSaveFlag(for dependencyType: DependencyType) -> [String] {
        switch dependencyType {
        case .production:
            ["--save-prod"]
        case .development:
            ["--save-dev"]
        case .peer:
            ["--save-peer"]
        case .optional:
            ["--save-optional"]
        }
    }

    private func pnpmSaveFlag(for dependencyType: DependencyType) -> [String] {
        switch dependencyType {
        case .production:
            []
        case .development:
            ["--save-dev"]
        case .peer:
            ["--save-peer"]
        case .optional:
            ["--save-optional"]
        }
    }

    private func yarnSaveFlag(for dependencyType: DependencyType) -> [String] {
        switch dependencyType {
        case .production:
            []
        case .development:
            ["--dev"]
        case .peer:
            ["--peer"]
        case .optional:
            ["--optional"]
        }
    }
}
