import Foundation
import Testing
@testable import NpmGraphCore

@Test func scansLocalInstalledAndDeclaredPackages() async throws {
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

    #expect(snapshot.projectCount == 1)
    #expect(snapshot.records.contains { $0.name == "lodash" && $0.version == "4.17.21" && $0.source == .projectInstall })
    #expect(snapshot.records.contains { $0.name == "@scope/tool" && $0.version == "2.1.0" && $0.source == .projectInstall })
    #expect(snapshot.records.contains { $0.name == "left-pad" && $0.version == "^1.3.0" && $0.source == .manifestDeclaration })
    #expect(snapshot.records.first { $0.name == "lodash" }?.usedBy.first?.projectName == "demo")
}

@Test func scansGlobalNpmRootWhenRequested() async throws {
    let root = try makeTemporaryDirectory()
    let globalRoot = root.appendingPathComponent("global_node_modules")
    try writeInstalledPackage(name: "typescript", version: "5.9.0", resolvedURL: nil, in: globalRoot.appendingPathComponent("typescript"))

    let runner = MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "\(globalRoot.path)\n", standardError: ""))
    let scanner = LocalNpmInventoryScanner(runner: runner)

    let snapshot = await scanner.scan(rootURL: root, includeGlobal: true)

    #expect(snapshot.globalRootURL?.path == globalRoot.path)
    #expect(snapshot.records.contains { $0.name == "typescript" && $0.version == "5.9.0" && $0.source == .globalInstall })
}

@Test func scansRootNodeModulesWithoutPackageJSON() async throws {
    let root = try makeTemporaryDirectory()
    try writeInstalledPackage(name: "element-plus", version: "2.14.0", resolvedURL: nil, in: root.appendingPathComponent("node_modules/element-plus"))

    let scanner = LocalNpmInventoryScanner(runner: MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "", standardError: "")))
    let snapshot = await scanner.scan(rootURL: root, includeGlobal: false)

    #expect(snapshot.projectCount == 0)
    #expect(snapshot.installedPackageCount == 1)
    #expect(snapshot.records.contains {
        $0.name == "element-plus"
            && $0.version == "2.14.0"
            && $0.source == .projectInstall
            && $0.sourcePath == root.path
            && $0.usedBy.first?.projectPath == root.path
    })
}

@Test func homeScanOnlyEntersDeveloperDirectories() async throws {
    let home = try makeTemporaryDirectory()
    let codeProject = home.appendingPathComponent("Code/demo")
    let documentsProject = home.appendingPathComponent("Documents/private-demo")
    let picturesProject = home.appendingPathComponent("Pictures/photo-demo")
    let miscellaneousProject = home.appendingPathComponent("RandomFolder/missed-demo")

    for project in [codeProject, documentsProject, picturesProject, miscellaneousProject] {
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try writePackageJSON(#"{"name": "\#(project.lastPathComponent)", "dependencies": {}}"#, in: project)
    }

    let projects = LocalNpmInventoryScanner.findProjectDirectories(under: home, homeURL: home)
        .map(\.path)

    #expect(projects.contains(codeProject.path))
    #expect(!projects.contains(documentsProject.path))
    #expect(!projects.contains(picturesProject.path))
    #expect(!projects.contains(miscellaneousProject.path))
}

private func writeInstalledPackage(name: String, version: String, resolvedURL: String?, in directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let resolvedLine = resolvedURL.map { #","_resolved": "\#($0)""# } ?? ""
    let json = #"{"name": "\#(name)", "version": "\#(version)"\#(resolvedLine)}"#
    try json.write(to: directory.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
}

private struct MockCommandRunner: CommandRunning {
    let result: CommandResult

    func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult {
        result
    }
}
