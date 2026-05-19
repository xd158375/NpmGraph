import Foundation
import Testing
@testable import NpmGraphCore

@Test func executableSearchPathsIncludeUserNpmGlobalAndCurrentPath() {
    let home = URL(fileURLWithPath: "/Users/example")
    let paths = ProcessCommandRunner.executableSearchPaths(
        environment: ["PATH": "/custom/bin:/usr/bin"],
        homeDirectory: home
    )

    #expect(paths.first == "/custom/bin")
    #expect(paths.contains("/Users/example/.npm-global/bin"))
    #expect(paths.contains("/usr/local/bin"))
    #expect(paths.filter { $0 == "/usr/bin" }.count == 1)
}

@Test func launchEnvironmentExportsExpandedSearchPath() {
    let home = URL(fileURLWithPath: "/Users/example")
    let environment = ProcessCommandRunner.launchEnvironment(
        environment: [
            "PATH": "~/bin",
            "NPM_CONFIG_USERCONFIG": "/Users/example/.npmrc"
        ],
        homeDirectory: home
    )

    #expect(environment["NPM_CONFIG_USERCONFIG"] == "/Users/example/.npmrc")
    #expect(environment["PATH"]?.hasPrefix("/Users/example/bin") == true)
    #expect(environment["PATH"]?.contains("/Users/example/.npm-global/bin") == true)
    #expect(environment["PATH"]?.contains("/usr/local/bin") == true)
}
