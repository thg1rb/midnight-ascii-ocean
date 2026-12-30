import AppKit
import CryptoKit

struct OceanRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let digest: String?
        let size: Int
    }
    let tag_name: String
    let prerelease: Bool
    let draft: Bool
    let assets: [Asset]

    static let repository = "thg1rb/midnight-ascii-ocean"
    static let product = "Midnight ASCII Ocean"
    static let identifier = "com.bowornrat.midnight-ascii-ocean"
    static let saver = product + ".saver"
    static let app = product + " Settings.app"

    static func newer(_ version: String, than installed: String) throws -> Bool {
        func parts(_ value: String) throws -> [Int] {
            guard value.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
                throw UpdateError.invalid
            }
            let numbers = value.split(separator: ".").compactMap { Int($0) }
            guard numbers.count == 3 else { throw UpdateError.invalid }
            return numbers
        }
        return try parts(installed).lexicographicallyPrecedes(parts(version))
    }

    var version: String { String(tag_name.dropFirst()) }

    func package() throws -> Asset {
        guard !draft, !prerelease, tag_name.hasPrefix("v"),
              try Self.newer(version, than: "0.0.0"),
              let asset = assets.first(where: { $0.name == "midnight-ascii-ocean-\(tag_name)-macos-arm64.zip" }),
              (1...50_000_000).contains(asset.size), asset.digest != nil else { throw UpdateError.invalid }
        return asset
    }

    func verify(_ file: URL, asset: Asset) throws {
        let data = try Data(contentsOf: file)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == asset.size, asset.digest == "sha256:" + hash else { throw UpdateError.invalid }
    }
}

enum UpdateError: LocalizedError {
    case invalid, location, rollback
    var errorDescription: String? {
        switch self {
        case .invalid: return "Could not verify the release or its files. Try again later."
        case .location: return "Install the saver in ~/Library/Screen Savers and Settings in ~/Applications or /Applications with write access."
        case .rollback: return "Restore the previous screen saver from the backup folder shown in Finder."
        }
    }
}

@MainActor
final class OceanUpdater: NSObject {
    private let defaults = UserDefaults.standard
    private let automatic = NSButton(checkboxWithTitle: "Automatically install stable updates", target: nil, action: nil)
    private let check = NSButton(title: "Check for Updates…", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private var saver: URL { home.appendingPathComponent("Library/Screen Savers/" + OceanRelease.saver) }
    private let app = Bundle.main.bundleURL
    private var busy = false
    private var updated = false
    private var timer: Timer?
    private var installed: String? { Self.version(saver) }
    private var current: String { Self.version(app) ?? "Unknown" }

    static func version(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == OceanRelease.identifier + (url.pathExtension == "app" ? ".settings" : "") else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    func attach(to window: NSWindow) {
        window.subtitle = "Screen Saver \(installed ?? "not found in user folder")   ·   Settings \(current)"
        let button = NSButton(title: "Updates…", target: self, action: #selector(showUpdates))
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        button.sizeToFit()
        accessory.view = button
        window.addTitlebarAccessoryViewController(accessory)
        automatic.state = defaults.bool(forKey: "automaticUpdates") ? .on : .off
        automatic.target = self
        automatic.action = #selector(toggle)
        check.target = self
        check.action = #selector(manual)
        status.stringValue = defaults.object(forKey: "lastUpdateCheck") == nil ? "No checks yet" : "Last checked: " + lastCheck.formatted()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scheduled() }
        }
        scheduled()
    }

    private var lastCheck: Date { defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast }

    @objc private func showUpdates() {
        let panel = NSAlert()
        panel.messageText = "Software Updates"
        panel.informativeText = "Screen Saver  \(installed ?? "Not found in user folder")\nSettings  \(current)\n\nWhen enabled, Settings checks GitHub once a day while open and replaces both bundles. Reopen Settings after installation."
        let stack = NSStackView(views: [automatic, check, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.frame = NSRect(x: 0, y: 0, width: 340, height: 94)
        panel.accessoryView = stack
        panel.addButton(withTitle: "Done")
        panel.runModal()
    }

    @objc private func toggle() {
        defaults.set(automatic.state == .on, forKey: "automaticUpdates")
        scheduled()
    }

    private func scheduled() {
        if automatic.state == .on && Date().timeIntervalSince(lastCheck) >= 86400 { start(false) }
    }

    @objc private func manual() { start(true) }

    private func start(_ manual: Bool) {
        guard !busy, !updated else { return }
        busy = true
        check.isEnabled = false
        status.stringValue = "Checking GitHub…"
        Task {
            defer {
                busy = false
                check.isEnabled = !updated
                if manual || updated {
                    let alert = NSAlert()
                    alert.messageText = status.stringValue
                    alert.runModal()
                }
            }
            do {
                let url = URL(string: "https://api.github.com/repos/\(OceanRelease.repository)/releases/latest")!
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
                request.setValue("Midnight-ASCII-Ocean/\(current)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url else { throw UpdateError.invalid }
                let release = try JSONDecoder().decode(OceanRelease.self, from: data)
                try await apply(release, manual: manual)
                defaults.set(Date(), forKey: "lastUpdateCheck")
            } catch {
                status.stringValue = error.localizedDescription
            }
        }
    }

    private func apply(_ release: OceanRelease, manual: Bool) async throws {
        let asset = try release.package()
        guard let local = installed else { throw UpdateError.location }
        let versions = [local, current]
        guard try !versions.contains(where: { try OceanRelease.newer($0, than: release.version) }),
              versions.contains(where: { $0 != release.version }) else {
            status.stringValue = "Up to date · Latest stable release \(release.version)"
            return
        }
        if manual {
            let alert = NSAlert()
            alert.messageText = "Install version \(release.version)?"
            alert.informativeText = "Update both the screen saver and Settings from GitHub."
            alert.addButton(withTitle: "Install")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else {
                status.stringValue = "Version \(release.version) available"
                return
            }
        } else if automatic.state != .on { return }
        status.stringValue = "Downloading \(release.version)…"
        let url = URL(string: "https://github.com/\(OceanRelease.repository)/releases/download/\(release.tag_name)/\(asset.name)")!
        let (file, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.invalid }
        try release.verify(file, asset: asset)
        if !manual && automatic.state != .on { return }
        guard installed == local, Self.version(app) == current else { throw UpdateError.location }
        try Self.install(file, version: release.version, saver: saver, app: app)
        updated = true
        status.stringValue = "Installed \(release.version). Reopen Settings to finish."
        NSApp.mainWindow?.subtitle = status.stringValue
    }

    static func install(_ file: URL, version: String, saver: URL, app: URL) throws {
        let fm = FileManager.default
        let work = saver.deletingLastPathComponent().appendingPathComponent(".ocean-\(UUID().uuidString)")
        let staged = app.deletingLastPathComponent().appendingPathComponent(".ocean-\(UUID().uuidString).app")
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        var preserve = false
        defer {
            if !preserve { try? fm.removeItem(at: work) }
            try? fm.removeItem(at: staged)
        }
        func run(_ executable: String, _ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw UpdateError.invalid }
        }
        try run("/usr/bin/ditto", ["-x", "-k", file.path, work.path])
        let incoming = work.appendingPathComponent(OceanRelease.saver)
        try fm.moveItem(at: work.appendingPathComponent(OceanRelease.app), to: staged)
        for bundle in [incoming, staged] {
            guard Self.version(bundle) == version else { throw UpdateError.invalid }
            try run("/usr/bin/codesign", ["--verify", "--strict", bundle.path])
        }
        func swap(_ a: URL, _ b: URL) throws {
            guard renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateError.location }
        }
        try swap(incoming, saver)
        do { try swap(staged, app) }
        catch {
            do { try swap(incoming, saver) }
            catch {
                preserve = true
                NSWorkspace.shared.activateFileViewerSelecting([incoming])
                throw UpdateError.rollback
            }
            throw error
        }
    }
}
