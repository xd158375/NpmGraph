import Foundation
import Testing
@testable import NpmGraphCore

@Test func installCommandRunsNpmInstallWithoutPackageSpecifier() async throws {
    let directory = try makeTemporaryDirectory()
    let runner = RecordingCommandRunner()
    let manager = PackageInventoryManager(runner: runner)

    try await manager.install(
        commandLine: "npm install",
        target: .project(directoryURL: directory, packageManager: .npm)
    )

    #expect(runner.commands == [
        RecordedCommand(command: "npm", arguments: ["install"], workingDirectory: directory)
    ])
}

@Test func installCommandKeepsTypedInstallFlagsAndPackages() async throws {
    let directory = try makeTemporaryDirectory()
    let runner = RecordingCommandRunner()
    let manager = PackageInventoryManager(runner: runner)

    try await manager.install(
        commandLine: "npm install -D \"@types/node\"",
        target: .project(directoryURL: directory, packageManager: .npm)
    )

    #expect(runner.commands == [
        RecordedCommand(command: "npm", arguments: ["install", "-D", "@types/node"], workingDirectory: directory)
    ])
}

@Test func installCommandRejectsNonInstallCommands() async throws {
    let directory = try makeTemporaryDirectory()
    let runner = RecordingCommandRunner()
    let manager = PackageInventoryManager(runner: runner)

    await #expect(throws: PackageInventoryError.invalidInstallCommand) {
        try await manager.install(
            commandLine: "npm uninstall react",
            target: .project(directoryURL: directory, packageManager: .npm)
        )
    }

    #expect(runner.commands.isEmpty)
}

@Test func latestVersionRunsNpmViewVersion() async throws {
    let directory = try makeTemporaryDirectory()
    let runner = RecordingCommandRunner(result: CommandResult(exitCode: 0, standardOutput: "10.9.3\n", standardError: ""))
    let manager = PackageInventoryManager(runner: runner)

    let latest = try await manager.latestVersion(for: "npm", workingDirectory: directory)

    #expect(latest == "10.9.3")
    #expect(runner.commands == [
        RecordedCommand(command: "npm", arguments: ["view", "npm", "version"], workingDirectory: directory)
    ])
}

@Test func updateGlobalPackageInstallsLatestWithNpm() async throws {
    let runner = RecordingCommandRunner()
    let manager = PackageInventoryManager(runner: runner)
    let homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    try await manager.updateToLatest(
        name: "npm",
        dependencyType: nil,
        target: .global(nodeModulesURL: nil)
    )

    #expect(runner.commands == [
        RecordedCommand(command: "npm", arguments: ["install", "-g", "npm@latest"], workingDirectory: homeDirectory)
    ])
}

@Test func updateProjectDependencyInstallsLatestSpecifier() async throws {
    let directory = try makeTemporaryDirectory()
    let runner = RecordingCommandRunner()
    let manager = PackageInventoryManager(runner: runner)

    try await manager.updateToLatest(
        name: "react",
        dependencyType: .production,
        target: .project(directoryURL: directory, packageManager: .npm)
    )

    #expect(runner.commands == [
        RecordedCommand(command: "npm", arguments: ["install", "react@latest", "--save-prod"], workingDirectory: directory)
    ])
}

private struct RecordedCommand: Equatable {
    let command: String
    let arguments: [String]
    let workingDirectory: URL
}

private final class RecordingCommandRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private let result: CommandResult
    private var recordedCommands: [RecordedCommand] = []

    init(result: CommandResult = CommandResult(exitCode: 0, standardOutput: "", standardError: "")) {
        self.result = result
    }

    var commands: [RecordedCommand] {
        lock.withLock {
            recordedCommands
        }
    }

    func run(_ command: String, arguments: [String], workingDirectory: URL) async throws -> CommandResult {
        lock.withLock {
            recordedCommands.append(RecordedCommand(
                command: command,
                arguments: arguments,
                workingDirectory: workingDirectory
            ))
        }
        return result
    }
}
