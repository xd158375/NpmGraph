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

private struct RecordedCommand: Equatable {
    let command: String
    let arguments: [String]
    let workingDirectory: URL
}

private final class RecordingCommandRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedCommands: [RecordedCommand] = []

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
        return CommandResult(exitCode: 0, standardOutput: "", standardError: "")
    }
}
