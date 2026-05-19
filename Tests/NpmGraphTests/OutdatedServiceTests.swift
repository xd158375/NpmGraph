import Foundation
import Testing
@testable import NpmGraphCore

@Test func parsesNpmOutdatedJSON() throws {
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

    #expect(packages == [
        OutdatedPackage(name: "react", current: "18.2.0", wanted: "18.3.1", latest: "19.0.0"),
        OutdatedPackage(name: "vite", current: "5.0.0", wanted: "5.4.0", latest: "6.0.0")
    ])
}

@Test func invalidOutdatedJSONThrowsClearError() {
    do {
        _ = try OutdatedService.parseOutdatedPackages(from: "not json")
        Issue.record("Expected invalidJSON")
    } catch {
        if case .invalidJSON = error as? OutdatedParseError {
            return
        } else {
            Issue.record("Expected invalidJSON, got \(error)")
        }
    }
}

@Test func emptyCommandOutputMeansNoOutdatedPackages() async throws {
    let runner = MockCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "", standardError: ""))
    let service = OutdatedService(runner: runner)

    let packages = try await service.check(project: makeProject())

    #expect(packages.isEmpty)
}

@Test func failedCommandWithoutJSONIsRecoverable() async {
    let runner = MockCommandRunner(result: CommandResult(exitCode: 1, standardOutput: "", standardError: "network failed"))
    let service = OutdatedService(runner: runner)

    do {
        _ = try await service.check(project: makeProject())
        Issue.record("Expected commandFailed")
    } catch {
        #expect(error as? CommandError == .commandFailed(command: "npm", exitCode: 1, message: "network failed"))
    }
}

@Test func commandOutputCanBeAppliedToDependencies() throws {
    let dependencies = [
        PackageDependency(name: "react", declaredVersion: "^18.2.0", type: .production),
        PackageDependency(name: "vite", declaredVersion: "^5.0.0", type: .development)
    ]
    let outdated = [
        OutdatedPackage(name: "vite", current: "5.0.0", wanted: "5.4.0", latest: "6.0.0")
    ]

    let updated = OutdatedService.applying(outdated, to: dependencies)

    #expect(updated[0].status == .current)
    #expect(updated[1].status == .outdated(current: "5.0.0", wanted: "5.4.0", latest: "6.0.0"))
}

@Test func missingExecutableErrorIsRecoverable() async {
    let service = OutdatedService(runner: MockCommandRunner(error: CommandError.executableNotFound("npm")))

    do {
        _ = try await service.check(project: makeProject())
        Issue.record("Expected executableNotFound")
    } catch {
        #expect(error as? CommandError == .executableNotFound("npm"))
    }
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
