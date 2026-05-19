import Foundation

func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("NpmGraphTests")
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func writePackageJSON(_ contents: String, in directory: URL) throws {
    try contents.write(
        to: directory.appendingPathComponent("package.json"),
        atomically: true,
        encoding: .utf8
    )
}
