import Foundation

public enum LocalPackageSource: String, CaseIterable, Sendable {
    case globalInstall
    case projectInstall
    case manifestDeclaration

    public var displayName: String {
        switch self {
        case .globalInstall: "全局 npm"
        case .projectInstall: "项目安装"
        case .manifestDeclaration: "声明引用"
        }
    }
}

public struct LocalPackageUsage: Hashable, Sendable {
    public let projectName: String
    public let projectPath: String
    public let dependencyType: DependencyType?
    public let declaredVersion: String?

    public init(
        projectName: String,
        projectPath: String,
        dependencyType: DependencyType?,
        declaredVersion: String? = nil
    ) {
        self.projectName = projectName
        self.projectPath = projectPath
        self.dependencyType = dependencyType
        self.declaredVersion = declaredVersion
    }

    public var displayName: String {
        if let dependencyType {
            "\(projectName)（\(dependencyType.shortName)）"
        } else {
            projectName
        }
    }
}

public struct LocalPackageRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let packageID: String
    public let version: String
    public let source: LocalPackageSource
    public let sourcePath: String
    public let resolvedURL: String?
    public let usedBy: [LocalPackageUsage]

    public init(
        name: String,
        version: String,
        source: LocalPackageSource,
        sourcePath: String,
        resolvedURL: String?,
        usedBy: [LocalPackageUsage]
    ) {
        self.name = name
        self.packageID = "\(name)@\(version)"
        self.version = version
        self.source = source
        self.sourcePath = sourcePath
        self.resolvedURL = resolvedURL
        self.usedBy = usedBy
        self.id = "\(source.rawValue)|\(sourcePath)|\(name)|\(version)"
    }
}

public struct LocalInventorySnapshot: Equatable, Sendable {
    public let rootURL: URL
    public let globalRootURL: URL?
    public let scannedAt: Date
    public let projectCount: Int
    public let installedPackageCount: Int
    public let records: [LocalPackageRecord]
    public let warnings: [String]

    public init(
        rootURL: URL,
        globalRootURL: URL?,
        scannedAt: Date,
        projectCount: Int,
        installedPackageCount: Int,
        records: [LocalPackageRecord],
        warnings: [String]
    ) {
        self.rootURL = rootURL
        self.globalRootURL = globalRootURL
        self.scannedAt = scannedAt
        self.projectCount = projectCount
        self.installedPackageCount = installedPackageCount
        self.records = records
        self.warnings = warnings
    }
}

public struct LocalNpmInventoryScanner: Sendable {
    private let runner: CommandRunning
    private static let alwaysSkippedDirectoryNames = Set([
        "node_modules",
        ".git",
        ".build",
        ".swiftpm",
        ".cache",
        "DerivedData"
    ])
    private static let homeProtectedDirectoryNames = Set([
        "applications",
        "desktop",
        "documents",
        "downloads",
        "library",
        "movies",
        "music",
        "pictures",
        "public"
    ])
    private static let homeDeveloperDirectoryNames = Set([
        "code",
        "developer",
        "develop",
        "development",
        "frontend",
        "front-end",
        "ideaprojects",
        "node",
        "npm",
        "projects",
        "repos",
        "repositories",
        "sites",
        "source",
        "sources",
        "src",
        "workspace",
        "workspaces",
        "vue",
        "代码",
        "项目"
    ])

    public init(runner: CommandRunning = ProcessCommandRunner()) {
        self.runner = runner
    }

    public func scan(rootURL: URL, includeGlobal: Bool = true) async -> LocalInventorySnapshot {
        let projectURLs = Self.findProjectDirectories(under: rootURL)
        let projectPathSet = Set(projectURLs.map(\.path))
        var records: [LocalPackageRecord] = []
        var installedPackageCount = 0
        var warnings: [String] = []

        for projectURL in projectURLs {
            do {
                let projectInfo = try Self.readProjectInfo(at: projectURL)
                let installedPackages = Self.readInstalledPackages(in: projectURL.appendingPathComponent("node_modules"))
                installedPackageCount += installedPackages.count

                let declaredByName = Dictionary(grouping: projectInfo.dependencies, by: \.name)

                for installedPackage in installedPackages {
                    let usages = declaredByName[installedPackage.name]?.map {
                        LocalPackageUsage(
                            projectName: projectInfo.name,
                            projectPath: projectURL.path,
                            dependencyType: $0.type,
                            declaredVersion: $0.declaredVersion
                        )
                    } ?? [
                        LocalPackageUsage(projectName: projectInfo.name, projectPath: projectURL.path, dependencyType: nil)
                    ]

                    records.append(LocalPackageRecord(
                        name: installedPackage.name,
                        version: installedPackage.version,
                        source: .projectInstall,
                        sourcePath: projectURL.path,
                        resolvedURL: installedPackage.resolvedURL,
                        usedBy: usages
                    ))
                }

                let installedNames = Set(installedPackages.map(\.name))
                for dependency in projectInfo.dependencies where !installedNames.contains(dependency.name) {
                    records.append(LocalPackageRecord(
                        name: dependency.name,
                        version: dependency.declaredVersion,
                        source: .manifestDeclaration,
                        sourcePath: projectURL.appendingPathComponent("package.json").path,
                        resolvedURL: nil,
                        usedBy: [
                            LocalPackageUsage(
                                projectName: projectInfo.name,
                                projectPath: projectURL.path,
                                dependencyType: dependency.type,
                                declaredVersion: dependency.declaredVersion
                            )
                        ]
                    ))
                }
            } catch {
                warnings.append("跳过 \(projectURL.path)：\(Self.localizedMessage(for: error))")
            }
        }

        if !projectPathSet.contains(rootURL.path) {
            let rootInstalledPackages = Self.readInstalledPackages(in: rootURL.appendingPathComponent("node_modules"))
            installedPackageCount += rootInstalledPackages.count
            records.append(contentsOf: rootInstalledPackages.map {
                LocalPackageRecord(
                    name: $0.name,
                    version: $0.version,
                    source: .projectInstall,
                    sourcePath: rootURL.path,
                    resolvedURL: $0.resolvedURL,
                    usedBy: [
                        LocalPackageUsage(
                            projectName: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
                            projectPath: rootURL.path,
                            dependencyType: nil
                        )
                    ]
                )
            })
        }

        var globalRootURL: URL?
        if includeGlobal {
            do {
                let result = try await runner.run("npm", arguments: ["root", "-g"], workingDirectory: rootURL)
                let path = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if result.exitCode == 0, !path.isEmpty {
                    let root = URL(fileURLWithPath: path)
                    globalRootURL = root
                    let globalPackages = Self.readInstalledPackages(in: root)
                    installedPackageCount += globalPackages.count
                    records.append(contentsOf: globalPackages.map {
                        LocalPackageRecord(
                            name: $0.name,
                            version: $0.version,
                            source: .globalInstall,
                            sourcePath: root.path,
                            resolvedURL: $0.resolvedURL,
                            usedBy: []
                        )
                    })
                } else {
                    warnings.append("无法读取全局 npm 目录：\(result.standardError.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
            } catch {
                warnings.append(Self.localizedMessage(for: error))
            }
        }

        return LocalInventorySnapshot(
            rootURL: rootURL,
            globalRootURL: globalRootURL,
            scannedAt: Date(),
            projectCount: projectURLs.count,
            installedPackageCount: installedPackageCount,
            records: Self.merge(records),
            warnings: warnings
        )
    }

    private static func merge(_ records: [LocalPackageRecord]) -> [LocalPackageRecord] {
        let grouped = Dictionary(grouping: records, by: \.id)
        return grouped.values.map { group in
            let first = group[0]
            let usages = Array(Set(group.flatMap(\.usedBy)))
                .sorted { lhs, rhs in
                    if lhs.projectName == rhs.projectName {
                        return (lhs.dependencyType?.rawValue ?? "") < (rhs.dependencyType?.rawValue ?? "")
                    }
                    return lhs.projectName.localizedCaseInsensitiveCompare(rhs.projectName) == .orderedAscending
                }

            return LocalPackageRecord(
                name: first.name,
                version: first.version,
                source: first.source,
                sourcePath: first.sourcePath,
                resolvedURL: first.resolvedURL,
                usedBy: usages
            )
        }
        .sorted {
            if $0.name == $1.name {
                if $0.version == $1.version {
                    return $0.source.displayName < $1.source.displayName
                }
                return $0.version.localizedStandardCompare($1.version) == .orderedAscending
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func findProjectDirectories(
        under rootURL: URL,
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [URL] {
        let fileManager = FileManager.default
        let rootPackageURL = rootURL.appendingPathComponent("package.json")
        var projects: [URL] = fileManager.fileExists(atPath: rootPackageURL.path) ? [rootURL] : []

        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return projects
        }

        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey]) else {
                continue
            }

            if values.isDirectory == true {
                if shouldSkipDirectory(url, rootURL: rootURL, homeURL: homeURL) {
                    enumerator.skipDescendants()
                }
                continue
            }

            if values.isRegularFile == true,
               url.lastPathComponent == "package.json",
               !url.pathComponents.contains("node_modules") {
                let directory = url.deletingLastPathComponent()
                if directory != rootURL {
                    projects.append(directory)
                }
            }
        }

        return Array(Set(projects)).sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func shouldSkipDirectory(_ url: URL, rootURL: URL, homeURL: URL) -> Bool {
        if alwaysSkippedDirectoryNames.contains(url.lastPathComponent) {
            return true
        }

        if isSameDirectory(rootURL, homeURL),
           isDirectChild(url, of: rootURL) {
            let directoryName = url.lastPathComponent.localizedLowercase
            if homeProtectedDirectoryNames.contains(directoryName) {
                return true
            }

            return !homeDeveloperDirectoryNames.contains(directoryName)
        }

        let relativeDepth = max(0, url.pathComponents.count - rootURL.pathComponents.count)
        return relativeDepth > 8
    }

    private static func isDirectChild(_ url: URL, of parentURL: URL) -> Bool {
        isSameDirectory(url.deletingLastPathComponent(), parentURL)
    }

    private static func isSameDirectory(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
    }

    private static func readProjectInfo(at projectURL: URL) throws -> (name: String, dependencies: [PackageDependency]) {
        let project = try ProjectLoader().loadProject(at: projectURL)
        return (project.name, project.dependencies)
    }

    private static func readInstalledPackages(in nodeModulesURL: URL) -> [InstalledPackage] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: nodeModulesURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var packages: [InstalledPackage] = []
        for entry in entries {
            if entry.lastPathComponent.hasPrefix("@") {
                packages.append(contentsOf: readScopedPackages(in: entry))
            } else if let package = readInstalledPackage(at: entry) {
                packages.append(package)
            }
        }
        return packages
    }

    private static func readScopedPackages(in scopeURL: URL) -> [InstalledPackage] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: scopeURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries.compactMap(readInstalledPackage(at:))
    }

    private static func readInstalledPackage(at packageURL: URL) -> InstalledPackage? {
        let packageJSONURL = packageURL.appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: packageJSONURL),
              let rawObject = try? JSONSerialization.jsonObject(with: data),
              let package = rawObject as? [String: Any],
              let name = package["name"] as? String,
              let version = package["version"] as? String else {
            return nil
        }

        let resolvedURL = package["_resolved"] as? String
            ?? package["resolved"] as? String
            ?? package["_from"] as? String

        return InstalledPackage(name: name, version: version, resolvedURL: resolvedURL)
    }

    private static func localizedMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}

private struct InstalledPackage {
    let name: String
    let version: String
    let resolvedURL: String?
}
