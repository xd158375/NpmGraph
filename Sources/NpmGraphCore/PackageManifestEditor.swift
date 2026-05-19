import Foundation

public enum PackageManifestEditError: Error, Equatable, LocalizedError {
    case invalidDependencyName
    case invalidDependencyVersion
    case duplicateDependency(name: String, type: DependencyType)
    case missingDependency(name: String, type: DependencyType)
    case unreadablePackageJSON(String)
    case invalidPackageJSON(String)
    case unwritablePackageJSON(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDependencyName:
            "依赖名称不能为空，也不能包含空白字符。"
        case .invalidDependencyVersion:
            "依赖版本不能为空。"
        case .duplicateDependency(let name, let type):
            "\(type.displayName) 中已经存在 \(name)。"
        case .missingDependency(let name, let type):
            "\(type.displayName) 中没有找到 \(name)。"
        case .unreadablePackageJSON(let message):
            "无法读取 package.json：\(message)"
        case .invalidPackageJSON(let message):
            "package.json 格式无效：\(message)"
        case .unwritablePackageJSON(let message):
            "无法写入 package.json：\(message)"
        }
    }
}

public struct PackageManifestEditor {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func addDependency(_ dependency: PackageDependency, to directoryURL: URL) throws {
        let dependency = try normalized(dependency)
        var package = try readPackageJSON(in: directoryURL)
        var section = dependencySection(dependency.type, in: package)

        if section[dependency.name] != nil {
            throw PackageManifestEditError.duplicateDependency(name: dependency.name, type: dependency.type)
        }

        section[dependency.name] = dependency.declaredVersion
        package[dependency.type.rawValue] = section
        try writePackageJSON(package, in: directoryURL)
    }

    public func updateDependency(
        originalName: String,
        originalType: DependencyType,
        with updatedDependency: PackageDependency,
        in directoryURL: URL
    ) throws {
        let updatedDependency = try normalized(updatedDependency)
        var package = try readPackageJSON(in: directoryURL)
        var originalSection = dependencySection(originalType, in: package)

        guard originalSection[originalName] != nil else {
            throw PackageManifestEditError.missingDependency(name: originalName, type: originalType)
        }

        let isSameDependency = originalName == updatedDependency.name && originalType == updatedDependency.type
        if !isSameDependency {
            let targetSection = dependencySection(updatedDependency.type, in: package)
            if targetSection[updatedDependency.name] != nil {
                throw PackageManifestEditError.duplicateDependency(
                    name: updatedDependency.name,
                    type: updatedDependency.type
                )
            }
        }

        originalSection.removeValue(forKey: originalName)

        if originalType == updatedDependency.type {
            originalSection[updatedDependency.name] = updatedDependency.declaredVersion
            setDependencySection(originalSection, type: originalType, in: &package)
        } else {
            setDependencySection(originalSection, type: originalType, in: &package)

            var targetSection = dependencySection(updatedDependency.type, in: package)
            targetSection[updatedDependency.name] = updatedDependency.declaredVersion
            setDependencySection(targetSection, type: updatedDependency.type, in: &package)
        }

        try writePackageJSON(package, in: directoryURL)
    }

    public func removeDependency(name: String, type: DependencyType, from directoryURL: URL) throws {
        var package = try readPackageJSON(in: directoryURL)
        var section = dependencySection(type, in: package)

        guard section.removeValue(forKey: name) != nil else {
            throw PackageManifestEditError.missingDependency(name: name, type: type)
        }

        setDependencySection(section, type: type, in: &package)
        try writePackageJSON(package, in: directoryURL)
    }

    private func normalized(_ dependency: PackageDependency) throws -> PackageDependency {
        let name = dependency.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = dependency.declaredVersion.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty,
              name.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw PackageManifestEditError.invalidDependencyName
        }

        guard !version.isEmpty else {
            throw PackageManifestEditError.invalidDependencyVersion
        }

        return PackageDependency(name: name, declaredVersion: version, type: dependency.type)
    }

    private func readPackageJSON(in directoryURL: URL) throws -> [String: Any] {
        let packageURL = directoryURL.appendingPathComponent("package.json")
        guard fileManager.fileExists(atPath: packageURL.path) else {
            throw PackageManifestEditError.invalidPackageJSON("所选目录中没有 package.json。")
        }

        let data: Data
        do {
            data = try Data(contentsOf: packageURL)
        } catch {
            throw PackageManifestEditError.unreadablePackageJSON(error.localizedDescription)
        }

        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw PackageManifestEditError.invalidPackageJSON(error.localizedDescription)
        }

        guard let package = rawObject as? [String: Any] else {
            throw PackageManifestEditError.invalidPackageJSON("顶层结构必须是 JSON 对象。")
        }

        return package
    }

    private func writePackageJSON(_ package: [String: Any], in directoryURL: URL) throws {
        let packageURL = directoryURL.appendingPathComponent("package.json")

        do {
            let data = try JSONSerialization.data(
                withJSONObject: package,
                options: [.prettyPrinted, .withoutEscapingSlashes]
            )
            var output = String(decoding: data, as: UTF8.self)
            output.append("\n")
            try output.write(to: packageURL, atomically: true, encoding: .utf8)
        } catch {
            throw PackageManifestEditError.unwritablePackageJSON(error.localizedDescription)
        }
    }

    private func dependencySection(_ type: DependencyType, in package: [String: Any]) -> [String: String] {
        guard let section = package[type.rawValue] as? [String: Any] else {
            return [:]
        }

        return section.compactMapValues { $0 as? String }
    }

    private func setDependencySection(
        _ section: [String: String],
        type: DependencyType,
        in package: inout [String: Any]
    ) {
        if section.isEmpty {
            package.removeValue(forKey: type.rawValue)
        } else {
            package[type.rawValue] = section
        }
    }
}
