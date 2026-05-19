import Foundation

public enum ProjectLoadError: Error, Equatable, LocalizedError {
    case missingPackageJSON(URL)
    case unreadablePackageJSON(String)
    case invalidPackageJSON(String)

    public var errorDescription: String? {
        switch self {
        case .missingPackageJSON:
            "所选目录中没有 package.json。"
        case .unreadablePackageJSON(let message):
            "无法读取 package.json：\(message)"
        case .invalidPackageJSON(let message):
            "package.json 格式无效：\(message)"
        }
    }
}

public struct ProjectLoader {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func loadProject(at directoryURL: URL) throws -> NpmProject {
        let packageURL = directoryURL.appendingPathComponent("package.json")
        guard fileManager.fileExists(atPath: packageURL.path) else {
            throw ProjectLoadError.missingPackageJSON(packageURL)
        }

        let data: Data
        do {
            data = try Data(contentsOf: packageURL)
        } catch {
            throw ProjectLoadError.unreadablePackageJSON(error.localizedDescription)
        }

        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ProjectLoadError.invalidPackageJSON(error.localizedDescription)
        }

        guard let package = rawObject as? [String: Any] else {
            throw ProjectLoadError.invalidPackageJSON("顶层结构必须是 JSON 对象。")
        }

        let name = package["name"] as? String
        let version = package["version"] as? String
        let dependencies = DependencyType.allCases.flatMap { type in
            parseDependencies(from: package[type.rawValue], type: type)
        }
        .sorted { lhs, rhs in
            if lhs.type.rawValue == rhs.type.rawValue {
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            } else {
                DependencyType.allCases.firstIndex(of: lhs.type) ?? 0 < DependencyType.allCases.firstIndex(of: rhs.type) ?? 0
            }
        }

        return NpmProject(
            directoryURL: directoryURL,
            name: name?.isEmpty == false ? name! : directoryURL.lastPathComponent,
            version: version,
            packageManager: PackageManager.detect(in: directoryURL, fileManager: fileManager),
            dependencies: dependencies
        )
    }

    private func parseDependencies(from value: Any?, type: DependencyType) -> [PackageDependency] {
        guard let dictionary = value as? [String: Any] else {
            return []
        }

        return dictionary.compactMap { name, version in
            guard let version = version as? String else {
                return nil
            }
            return PackageDependency(name: name, declaredVersion: version, type: type)
        }
    }
}
