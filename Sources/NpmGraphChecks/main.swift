import Foundation
import NpmGraphCore

@main
struct NpmGraphChecks {
    static func main() async {
        var suite = CheckSuite()

        suite.run("解析包含所有依赖类型的 package.json") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("""
            {
              "name": "demo-app",
              "version": "1.2.3",
              "dependencies": {
                "react": "^18.2.0"
              },
              "devDependencies": {
                "vite": "^5.0.0"
              },
              "peerDependencies": {
                "typescript": ">=5"
              },
              "optionalDependencies": {
                "fsevents": "^2.3.3"
              }
            }
            """, in: directory)

            let project = try ProjectLoader().loadProject(at: directory)

            try expect(project.name == "demo-app")
            try expect(project.version == "1.2.3")
            try expect(project.packageManager == .npm)
            try expect(project.dependencies.count == 4)
            try expect(project.dependencies.contains(PackageDependency(name: "react", declaredVersion: "^18.2.0", type: .production)))
            try expect(project.dependencies.contains(PackageDependency(name: "vite", declaredVersion: "^5.0.0", type: .development)))
            try expect(project.dependencies.contains(PackageDependency(name: "typescript", declaredVersion: ">=5", type: .peer)))
            try expect(project.dependencies.contains(PackageDependency(name: "fsevents", declaredVersion: "^2.3.3", type: .optional)))
        }

        suite.run("解析空依赖 package.json") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("""
            {
              "name": "empty-app"
            }
            """, in: directory)

            let project = try ProjectLoader().loadProject(at: directory)

            try expect(project.name == "empty-app")
            try expect(project.version == nil)
            try expect(project.dependencies.isEmpty)
        }

        suite.run("缺少 name 时使用目录名") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("{}", in: directory)

            let project = try ProjectLoader().loadProject(at: directory)

            try expect(project.name == directory.lastPathComponent)
        }

        suite.run("缺少 package.json 返回明确错误") {
            let directory = try makeTemporaryDirectory()

            do {
                _ = try ProjectLoader().loadProject(at: directory)
                throw CheckFailure("Expected missingPackageJSON")
            } catch {
                try expect(error as? ProjectLoadError == .missingPackageJSON(directory.appendingPathComponent("package.json")))
            }
        }

        suite.run("非法 package.json 返回明确错误") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("{ invalid json", in: directory)

            do {
                _ = try ProjectLoader().loadProject(at: directory)
                throw CheckFailure("Expected invalidPackageJSON")
            } catch {
                guard case .invalidPackageJSON = error as? ProjectLoadError else {
                    throw CheckFailure("Expected invalidPackageJSON, got \(error)")
                }
            }
        }

        suite.run("检测 pnpm lockfile") {
            let directory = try makeTemporaryDirectory()
            try "".write(to: directory.appendingPathComponent("pnpm-lock.yaml"), atomically: true, encoding: .utf8)

            try expect(PackageManager.detect(in: directory) == .pnpm)
        }

        suite.run("检测 yarn lockfile") {
            let directory = try makeTemporaryDirectory()
            try "".write(to: directory.appendingPathComponent("yarn.lock"), atomically: true, encoding: .utf8)

            try expect(PackageManager.detect(in: directory) == .yarn)
        }

        suite.run("检测 npm lockfile") {
            let directory = try makeTemporaryDirectory()
            try "".write(to: directory.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)

            try expect(PackageManager.detect(in: directory) == .npm)
        }

        suite.run("无 lockfile 时默认 npm") {
            let directory = try makeTemporaryDirectory()

            try expect(PackageManager.detect(in: directory) == .npm)
        }

        suite.run("解析 npm outdated JSON") {
            let packages = try OutdatedService.parseOutdatedPackages(from: """
            {
              "react": {
                "current": "18.2.0",
                "wanted": "18.3.1",
                "latest": "19.0.0"
              },
              "vite": {
                "current": "5.0.0",
                "wanted": "5.4.0",
                "latest": "6.0.0"
              }
            }
            """)

            try expect(packages == [
                OutdatedPackage(name: "react", current: "18.2.0", wanted: "18.3.1", latest: "19.0.0"),
                OutdatedPackage(name: "vite", current: "5.0.0", wanted: "5.4.0", latest: "6.0.0")
            ])
        }

        suite.run("非法 outdated JSON 返回明确错误") {
            do {
                _ = try OutdatedService.parseOutdatedPackages(from: "not json")
                throw CheckFailure("Expected invalidJSON")
            } catch {
                guard case .invalidJSON = error as? OutdatedParseError else {
                    throw CheckFailure("Expected invalidJSON, got \(error)")
                }
            }
        }

        await suite.runAsync("空命令输出表示没有过期依赖") {
            let runner = MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "", standardError: ""))
            let service = OutdatedService(runner: runner)

            let packages = try await service.check(project: makeProject())

            try expect(packages.isEmpty)
        }

        await suite.runAsync("非零退出且无 JSON 时返回可恢复错误") {
            let runner = MockCommandRunner(result: CommandResult(exitCode: 1, standardOutput: "", standardError: "network failed"))
            let service = OutdatedService(runner: runner)

            do {
                _ = try await service.check(project: makeProject())
                throw CheckFailure("Expected commandFailed")
            } catch {
                try expect(error as? CommandError == .commandFailed(command: "npm", exitCode: 1, message: "network failed"))
            }
        }

        suite.run("将 outdated 结果应用到依赖状态") {
            let dependencies = [
                PackageDependency(name: "react", declaredVersion: "^18.2.0", type: .production),
                PackageDependency(name: "vite", declaredVersion: "^5.0.0", type: .development)
            ]
            let outdated = [
                OutdatedPackage(name: "vite", current: "5.0.0", wanted: "5.4.0", latest: "6.0.0")
            ]

            let updated = OutdatedService.applying(outdated, to: dependencies)

            try expect(updated[0].status == .current)
            try expect(updated[1].status == .outdated(current: "5.0.0", wanted: "5.4.0", latest: "6.0.0"))
        }

        suite.run("新增 package.json 依赖声明") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("""
            {
              "name": "demo",
              "dependencies": {
                "react": "^18.2.0"
              }
            }
            """, in: directory)

            try PackageManifestEditor().addDependency(
                PackageDependency(name: "lodash", declaredVersion: "^4.17.21", type: .production),
                to: directory
            )

            let package = try readPackageObject(in: directory)
            let dependencies = try require(package["dependencies"] as? [String: String])
            try expect(dependencies["react"] == "^18.2.0")
            try expect(dependencies["lodash"] == "^4.17.21")
        }

        suite.run("编辑 package.json 依赖声明") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("""
            {
              "name": "demo",
              "dependencies": {
                "vite": "^4.0.0"
              }
            }
            """, in: directory)

            try PackageManifestEditor().updateDependency(
                originalName: "vite",
                originalType: .production,
                with: PackageDependency(name: "vite", declaredVersion: "^5.0.0", type: .development),
                in: directory
            )

            let package = try readPackageObject(in: directory)
            try expect(package["dependencies"] == nil)
            let devDependencies = try require(package["devDependencies"] as? [String: String])
            try expect(devDependencies["vite"] == "^5.0.0")
        }

        suite.run("删除 package.json 依赖声明") {
            let directory = try makeTemporaryDirectory()
            try writePackageJSON("""
            {
              "name": "demo",
              "dependencies": {
                "react": "^18.2.0",
                "lodash": "^4.17.21"
              }
            }
            """, in: directory)

            try PackageManifestEditor().removeDependency(name: "lodash", type: .production, from: directory)

            let package = try readPackageObject(in: directory)
            let dependencies = try require(package["dependencies"] as? [String: String])
            try expect(dependencies["react"] == "^18.2.0")
            try expect(dependencies["lodash"] == nil)
        }

        await suite.runAsync("未安装包管理器时返回可恢复错误") {
            let service = OutdatedService(runner: MockCommandRunner(error: CommandError.executableNotFound("npm")))

            do {
                _ = try await service.check(project: makeProject())
                throw CheckFailure("Expected executableNotFound")
            } catch {
                try expect(error as? CommandError == .executableNotFound("npm"))
            }
        }

        await suite.runAsync("扫描本地已安装和声明的 NPM 包") {
            let root = try makeTemporaryDirectory()
            let project = root.appendingPathComponent("demo")
            try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
            try writePackageJSON("""
            {
              "name": "demo",
              "dependencies": {
                "lodash": "^4.17.0",
                "left-pad": "^1.3.0"
              },
              "devDependencies": {
                "@scope/tool": "^2.0.0"
              }
            }
            """, in: project)

            try writeInstalledPackage(name: "lodash", version: "4.17.21", resolvedURL: "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz", in: project.appendingPathComponent("node_modules/lodash"))
            try writeInstalledPackage(name: "@scope/tool", version: "2.1.0", resolvedURL: nil, in: project.appendingPathComponent("node_modules/@scope/tool"))

            let scanner = LocalNpmInventoryScanner(runner: MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "", standardError: "")))
            let snapshot = await scanner.scan(rootURL: root, includeGlobal: false)

            try expect(snapshot.projectCount == 1)
            try expect(snapshot.records.contains { $0.name == "lodash" && $0.version == "4.17.21" && $0.source == .projectInstall })
            try expect(snapshot.records.contains { $0.name == "@scope/tool" && $0.version == "2.1.0" && $0.source == .projectInstall })
            try expect(snapshot.records.contains { $0.name == "left-pad" && $0.version == "^1.3.0" && $0.source == .manifestDeclaration })
            try expect(snapshot.records.first { $0.name == "lodash" }?.usedBy.first?.projectName == "demo")
        }

        await suite.runAsync("扫描全局 npm 安装目录") {
            let root = try makeTemporaryDirectory()
            let globalRoot = root.appendingPathComponent("global_node_modules")
            try writeInstalledPackage(name: "typescript", version: "5.9.0", resolvedURL: nil, in: globalRoot.appendingPathComponent("typescript"))

            let scanner = LocalNpmInventoryScanner(
                runner: MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "\(globalRoot.path)\n", standardError: ""))
            )
            let snapshot = await scanner.scan(rootURL: root, includeGlobal: true)

            try expect(snapshot.globalRootURL?.path == globalRoot.path)
            try expect(snapshot.records.contains { $0.name == "typescript" && $0.version == "5.9.0" && $0.source == .globalInstall })
        }

        await suite.runAsync("扫描没有 package.json 的根目录 node_modules") {
            let root = try makeTemporaryDirectory()
            try writeInstalledPackage(name: "element-plus", version: "2.14.0", resolvedURL: nil, in: root.appendingPathComponent("node_modules/element-plus"))

            let scanner = LocalNpmInventoryScanner(runner: MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "", standardError: "")))
            let snapshot = await scanner.scan(rootURL: root, includeGlobal: false)

            try expect(snapshot.projectCount == 0)
            try expect(snapshot.installedPackageCount == 1)
            try expect(snapshot.records.contains {
                $0.name == "element-plus"
                    && $0.version == "2.14.0"
                    && $0.source == .projectInstall
                    && $0.sourcePath == root.path
                    && $0.usedBy.first?.projectPath == root.path
            })
        }

        suite.finish()
    }
}

private struct CheckSuite {
    private var failures: [String] = []

    mutating func run(_ name: String, body: () throws -> Void) {
        do {
            try body()
            print("[PASS] \(name)")
        } catch {
            failures.append("\(name): \(error)")
            print("[FAIL] \(name): \(error)")
        }
    }

    mutating func runAsync(_ name: String, body: @Sendable () async throws -> Void) async {
        do {
            try await body()
            print("[PASS] \(name)")
        } catch {
            failures.append("\(name): \(error)")
            print("[FAIL] \(name): \(error)")
        }
    }

    func finish() -> Never {
        if failures.isEmpty {
            print("All checks passed.")
            exit(0)
        } else {
            print("\(failures.count) checks failed.")
            exit(1)
        }
    }
}

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

private func expect(_ condition: @autoclosure () -> Bool) throws {
    guard condition() else {
        throw CheckFailure("Expectation failed")
    }
}

private func require<T>(_ value: T?) throws -> T {
    guard let value else {
        throw CheckFailure("Required value was nil")
    }
    return value
}

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("NpmGraphChecks")
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writePackageJSON(_ contents: String, in directory: URL) throws {
    try contents.write(
        to: directory.appendingPathComponent("package.json"),
        atomically: true,
        encoding: .utf8
    )
}

private func readPackageObject(in directory: URL) throws -> [String: Any] {
    let data = try Data(contentsOf: directory.appendingPathComponent("package.json"))
    let rawObject = try JSONSerialization.jsonObject(with: data)
    return try require(rawObject as? [String: Any])
}

private func writeInstalledPackage(name: String, version: String, resolvedURL: String?, in directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let resolvedLine = resolvedURL.map { #","_resolved": "\#($0)""# } ?? ""
    let json = #"{"name": "\#(name)", "version": "\#(version)"\#(resolvedLine)}"#
    try json.write(to: directory.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
}

private func makeProject() -> NpmProject {
    NpmProject(
        directoryURL: URL(fileURLWithPath: NSTemporaryDirectory()),
        name: "demo",
        version: nil,
        packageManager: .npm,
        dependencies: []
    )
}

private struct MockCommandRunner: CommandRunning {
    let result: CommandResult?
    let error: Error?

    init(result: CommandResult) {
        self.result = result
        self.error = nil
    }

    init(error: Error) {
        self.result = nil
        self.error = error
    }

    func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult {
        if let error {
            throw error
        }
        return result ?? CommandResult(exitCode: 0, standardOutput: "", standardError: "")
    }
}
