import Testing
@testable import NpmGraphCore

@Test func loadsPackageJSONWithAllDependencyTypes() throws {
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

    #expect(project.name == "demo-app")
    #expect(project.version == "1.2.3")
    #expect(project.packageManager == .npm)
    #expect(project.dependencies.count == 4)
    #expect(project.dependencies.contains(PackageDependency(name: "react", declaredVersion: "^18.2.0", type: .production)))
    #expect(project.dependencies.contains(PackageDependency(name: "vite", declaredVersion: "^5.0.0", type: .development)))
    #expect(project.dependencies.contains(PackageDependency(name: "typescript", declaredVersion: ">=5", type: .peer)))
    #expect(project.dependencies.contains(PackageDependency(name: "fsevents", declaredVersion: "^2.3.3", type: .optional)))
}

@Test func loadsPackageJSONWithoutDependencies() throws {
    let directory = try makeTemporaryDirectory()
    try writePackageJSON("""
    {
      "name": "empty-app"
    }
    """, in: directory)

    let project = try ProjectLoader().loadProject(at: directory)

    #expect(project.name == "empty-app")
    #expect(project.version == nil)
    #expect(project.dependencies.isEmpty)
}

@Test func usesDirectoryNameWhenNameIsMissing() throws {
    let directory = try makeTemporaryDirectory()
    try writePackageJSON("{}", in: directory)

    let project = try ProjectLoader().loadProject(at: directory)

    #expect(project.name == directory.lastPathComponent)
}

@Test func missingPackageJSONThrowsClearError() throws {
    let directory = try makeTemporaryDirectory()

    do {
        _ = try ProjectLoader().loadProject(at: directory)
        Issue.record("Expected missingPackageJSON")
    } catch {
        #expect(error as? ProjectLoadError == .missingPackageJSON(directory.appendingPathComponent("package.json")))
    }
}

@Test func invalidPackageJSONThrowsClearError() throws {
    let directory = try makeTemporaryDirectory()
    try writePackageJSON("{ invalid json", in: directory)

    do {
        _ = try ProjectLoader().loadProject(at: directory)
        Issue.record("Expected invalidPackageJSON")
    } catch {
        if case .invalidPackageJSON = error as? ProjectLoadError {
            return
        } else {
            Issue.record("Expected invalidPackageJSON, got \(error)")
        }
    }
}
