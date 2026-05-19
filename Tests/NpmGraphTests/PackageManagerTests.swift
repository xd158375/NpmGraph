import Foundation
import Testing
@testable import NpmGraphCore

@Test func detectsPnpmLockfile() throws {
    let directory = try makeTemporaryDirectory()
    try "".write(to: directory.appendingPathComponent("pnpm-lock.yaml"), atomically: true, encoding: .utf8)

    #expect(PackageManager.detect(in: directory) == .pnpm)
}

@Test func detectsYarnLockfile() throws {
    let directory = try makeTemporaryDirectory()
    try "".write(to: directory.appendingPathComponent("yarn.lock"), atomically: true, encoding: .utf8)

    #expect(PackageManager.detect(in: directory) == .yarn)
}

@Test func detectsNpmLockfile() throws {
    let directory = try makeTemporaryDirectory()
    try "".write(to: directory.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)

    #expect(PackageManager.detect(in: directory) == .npm)
}

@Test func defaultsToNpmWithoutLockfile() throws {
    let directory = try makeTemporaryDirectory()

    #expect(PackageManager.detect(in: directory) == .npm)
}

