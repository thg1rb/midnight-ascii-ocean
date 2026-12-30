import AppKit

@main
struct UpdateTest {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        let release = try JSONDecoder().decode(OceanRelease.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
        let zip = URL(fileURLWithPath: args[2])
        try release.verify(zip, asset: release.package())
        let newer = try OceanRelease.newer("2.10.0", than: "2.9.9")
        precondition(newer)
        precondition((try? OceanRelease.newer("2.1.0-rc", than: "2.0.1")) == nil)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let saver = dir.appendingPathComponent(OceanRelease.saver)
        let app = dir.appendingPathComponent(OceanRelease.app)
        try FileManager.default.createDirectory(at: saver, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        do {
            try OceanUpdater.install(zip, version: "99.0.0", saver: saver, app: app)
            fatalError("Wrong version accepted")
        } catch UpdateError.invalid {}
        try OceanUpdater.install(zip, version: release.version, saver: saver, app: app)
        precondition(OceanUpdater.version(saver) == release.version && OceanUpdater.version(app) == release.version)
        print("PASS: GitHub release, digest, version checks and both bundle swaps")
    }
}
