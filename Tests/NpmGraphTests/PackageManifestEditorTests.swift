import Foundation
import Testing
@testable import NpmGraphCore

@Test func addsDependencyToPackageJSON() throws {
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
    let dependencies = try #require(package["dependencies"] as? [String: String])
    #expect(dependencies["react"] == "^18.2.0")
    #expect(dependencies["lodash"] == "^4.17.21")
}

@Test func updatesDependencyVersionAndType() throws {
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
    #expect(package["dependencies"] == nil)
    let devDependencies = try #require(package["devDependencies"] as? [String: String])
    #expect(devDependencies["vite"] == "^5.0.0")
}

@Test func removesDependencyFromPackageJSON() throws {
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
    let dependencies = try #require(package["dependencies"] as? [String: String])
    #expect(dependencies["react"] == "^18.2.0")
    #expect(dependencies["lodash"] == nil)
}

@Test func rejectsDuplicateDependencyInSameSection() throws {
    let directory = try makeTemporaryDirectory()
    try writePackageJSON("""
    {
      "name": "demo",
      "dependencies": {
        "react": "^18.2.0"
      }
    }
    """, in: directory)

    do {
        try PackageManifestEditor().addDependency(
            PackageDependency(name: "react", declaredVersion: "^19.0.0", type: .production),
            to: directory
        )
        Issue.record("Expected duplicateDependency")
    } catch {
        #expect(error as? PackageManifestEditError == .duplicateDependency(name: "react", type: .production))
    }
}

private func readPackageObject(in directory: URL) throws -> [String: Any] {
    let data = try Data(contentsOf: directory.appendingPathComponent("package.json"))
    let rawObject = try JSONSerialization.jsonObject(with: data)
    return try #require(rawObject as? [String: Any])
}
