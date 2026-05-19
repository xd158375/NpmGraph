import Foundation

public struct OutdatedPackage: Equatable, Sendable {
    public let name: String
    public let current: String?
    public let wanted: String?
    public let latest: String?

    public init(name: String, current: String?, wanted: String?, latest: String?) {
        self.name = name
        self.current = current
        self.wanted = wanted
        self.latest = latest
    }
}

public enum OutdatedParseError: Error, Equatable, LocalizedError {
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let message):
            "过期依赖输出不是有效 JSON：\(message)"
        }
    }
}

public struct OutdatedService: Sendable {
    private let runner: CommandRunning

    public init(runner: CommandRunning = ProcessCommandRunner()) {
        self.runner = runner
    }

    public func check(project: NpmProject) async throws -> [OutdatedPackage] {
        let result = try await runner.run(
            project.packageManager.executableName,
            arguments: project.packageManager.outdatedArguments,
            workingDirectory: project.directoryURL
        )

        // npm/pnpm/yarn commonly return a non-zero status when outdated packages exist.
        let json = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !json.isEmpty else {
            if result.exitCode != 0 {
                throw CommandError.commandFailed(
                    command: project.packageManager.executableName,
                    exitCode: result.exitCode,
                    message: result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            return []
        }

        return try Self.parseOutdatedPackages(from: json)
    }

    public static func parseOutdatedPackages(from json: String) throws -> [OutdatedPackage] {
        guard let data = json.data(using: .utf8) else {
            throw OutdatedParseError.invalidJSON("无法读取 UTF-8 文本。")
        }

        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw OutdatedParseError.invalidJSON(error.localizedDescription)
        }

        guard let dictionary = rawObject as? [String: Any] else {
            throw OutdatedParseError.invalidJSON("顶层结构必须是 JSON 对象。")
        }

        return dictionary.compactMap { name, value in
            guard let details = value as? [String: Any] else {
                return nil
            }
            return OutdatedPackage(
                name: name,
                current: details["current"] as? String,
                wanted: details["wanted"] as? String,
                latest: details["latest"] as? String
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func applying(_ outdatedPackages: [OutdatedPackage], to dependencies: [PackageDependency]) -> [PackageDependency] {
        let outdatedByName = Dictionary(uniqueKeysWithValues: outdatedPackages.map { ($0.name, $0) })

        return dependencies.map { dependency in
            var dependency = dependency
            if let outdated = outdatedByName[dependency.name] {
                dependency.status = .outdated(
                    current: outdated.current,
                    wanted: outdated.wanted,
                    latest: outdated.latest
                )
            } else {
                dependency.status = .current
            }
            return dependency
        }
    }
}
