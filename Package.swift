// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NpmGraph",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NpmGraphCore", targets: ["NpmGraphCore"]),
        .executable(name: "NpmGraph", targets: ["NpmGraph"]),
        .executable(name: "NpmGraphChecks", targets: ["NpmGraphChecks"])
    ],
    targets: [
        .target(
            name: "NpmGraphCore"
        ),
        .executableTarget(
            name: "NpmGraph",
            dependencies: ["NpmGraphCore"]
        ),
        .executableTarget(
            name: "NpmGraphChecks",
            dependencies: ["NpmGraphCore"]
        ),
        .testTarget(
            name: "NpmGraphTests",
            dependencies: ["NpmGraphCore"],
            swiftSettings: [
                .unsafeFlags(["-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"])
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
                ])
            ]
        )
    ]
)
