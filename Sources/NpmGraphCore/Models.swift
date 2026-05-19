import Foundation

public enum DependencyType: String, CaseIterable, Codable, Sendable {
    case production = "dependencies"
    case development = "devDependencies"
    case peer = "peerDependencies"
    case optional = "optionalDependencies"

    public var displayName: String {
        switch self {
        case .production: "生产依赖"
        case .development: "开发依赖"
        case .peer: "对等依赖"
        case .optional: "可选依赖"
        }
    }

    public var shortName: String {
        switch self {
        case .production: "生产"
        case .development: "开发"
        case .peer: "对等"
        case .optional: "可选"
        }
    }
}

public enum DependencyStatus: Equatable, Sendable {
    case unknown
    case current
    case outdated(current: String?, wanted: String?, latest: String?)
    case missing
    case error(String)

    public var displayName: String {
        switch self {
        case .unknown: "未检查"
        case .current: "最新"
        case .outdated: "可更新"
        case .missing: "未安装"
        case .error: "检查失败"
        }
    }
}

public struct PackageDependency: Identifiable, Equatable, Sendable {
    public var id: String { "\(type.rawValue):\(name)" }
    public let name: String
    public let declaredVersion: String
    public let type: DependencyType
    public var status: DependencyStatus

    public init(
        name: String,
        declaredVersion: String,
        type: DependencyType,
        status: DependencyStatus = .unknown
    ) {
        self.name = name
        self.declaredVersion = declaredVersion
        self.type = type
        self.status = status
    }
}

public struct NpmProject: Equatable, Sendable {
    public let directoryURL: URL
    public let name: String
    public let version: String?
    public let packageManager: PackageManager
    public var dependencies: [PackageDependency]

    public init(
        directoryURL: URL,
        name: String,
        version: String?,
        packageManager: PackageManager,
        dependencies: [PackageDependency]
    ) {
        self.directoryURL = directoryURL
        self.name = name
        self.version = version
        self.packageManager = packageManager
        self.dependencies = dependencies
    }
}

public enum PackageManager: String, CaseIterable, Sendable {
    case npm
    case pnpm
    case yarn

    public var displayName: String {
        switch self {
        case .npm: "npm"
        case .pnpm: "pnpm"
        case .yarn: "Yarn"
        }
    }

    public var executableName: String { rawValue }

    public var versionArguments: [String] {
        switch self {
        case .npm, .pnpm, .yarn:
            ["--version"]
        }
    }

    public var outdatedArguments: [String] {
        switch self {
        case .npm:
            ["outdated", "--json"]
        case .pnpm:
            ["outdated", "--json"]
        case .yarn:
            ["outdated", "--json"]
        }
    }

    public static func detect(in directoryURL: URL, fileManager: FileManager = .default) -> PackageManager {
        let candidates: [(String, PackageManager)] = [
            ("pnpm-lock.yaml", .pnpm),
            ("yarn.lock", .yarn),
            ("package-lock.json", .npm),
            ("npm-shrinkwrap.json", .npm)
        ]

        for (filename, manager) in candidates {
            let path = directoryURL.appendingPathComponent(filename).path
            if fileManager.fileExists(atPath: path) {
                return manager
            }
        }

        return .npm
    }
}
