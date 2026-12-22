import AppKit
import ScreenSaver

enum OceanPreferences {
    static let identifier = "com.bowornrat.midnight-ascii-ocean"
    static let settingsAppIdentifier = "com.bowornrat.midnight-ascii-ocean.settings"
    private static let recordKey = "settingsRecordV2"

    private struct Record: Codable {
        let settings: OceanSettings
        let updatedAt: Double
    }

    // The legacy host runs in a container. Use the user's actual home so
    // a separate settings application and the renderer can share one file.
    private static var sharedURL: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }
            ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/Midnight ASCII Ocean", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private static func defaults() -> ScreenSaverDefaults? {
        let defaults = ScreenSaverDefaults(forModuleWithName: identifier)
        defaults?.register(defaults: [
            "waveSpeed": OceanSettings.standard.speed,
            "characterSize": OceanSettings.standard.glyphSize,
            "brightness": OceanSettings.standard.brightness,
            "showClock": false,
            "useTwelveHourClock": false,
            "showBattery": true
        ])
        return defaults
    }

    static func load() -> OceanSettings {
        let defaults = defaults()
        defaults?.synchronize()
        let native = defaults?.data(forKey: recordKey).flatMap {
            try? JSONDecoder().decode(Record.self, from: $0)
        }
        let shared = (try? Data(contentsOf: sharedURL)).flatMap {
            try? JSONDecoder().decode(Record.self, from: $0)
        }
        if let latest = [native, shared].compactMap({ $0 }).max(by: { $0.updatedAt < $1.updatedAt }) {
            return latest.settings.validated()
        }

        guard let defaults else { return .standard }
        return OceanSettings(
            speed: defaults.double(forKey: "waveSpeed"),
            glyphSize: defaults.double(forKey: "characterSize"),
            brightness: defaults.double(forKey: "brightness"),
            showClock: defaults.bool(forKey: "showClock"),
            useTwelveHourClock: defaults.bool(forKey: "useTwelveHourClock"),
            showBattery: defaults.bool(forKey: "showBattery")
        ).validated()
    }

    @discardableResult
    static func save(_ settings: OceanSettings) -> Bool {
        let settings = settings.validated()
        let record = Record(settings: settings, updatedAt: Date().timeIntervalSince1970)
        guard let data = try? JSONEncoder().encode(record) else { return false }
        let standalone = Bundle.main.bundleIdentifier == settingsAppIdentifier

        if standalone {
            do {
                try FileManager.default.createDirectory(
                    at: sharedURL.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try data.write(to: sharedURL, options: .atomic)
            } catch {
                return false
            }
        }

        if let defaults = defaults() {
            defaults.set(data, forKey: recordKey)
            defaults.set(settings.speed, forKey: "waveSpeed")
            defaults.set(settings.glyphSize, forKey: "characterSize")
            defaults.set(settings.brightness, forKey: "brightness")
            defaults.set(settings.showClock, forKey: "showClock")
            defaults.set(settings.useTwelveHourClock, forKey: "useTwelveHourClock")
            defaults.set(settings.showBattery, forKey: "showBattery")
            defaults.synchronize()
            return true
        }
        return standalone
    }
}

final class OceanOptionsController: NSObject, NSWindowDelegate {
    let window: NSWindow
    var didSave: ((OceanSettings) -> Void)?
    private let standalone: Bool
    private let clockSwitch = NSButton(checkboxWithTitle: "Show clock", target: nil, action: nil)
    private let clockFormat = NSPopUpButton()
    private let batterySwitch = NSButton(checkboxWithTitle: "Show battery status", target: nil, action: nil)

    private let speedSlider = NSSlider(
        value: OceanSettings.standard.speed,
        minValue: OceanSettings.speedRange.lowerBound,
        maxValue: OceanSettings.speedRange.upperBound, target: nil, action: nil
    )
    private let sizeSlider = NSSlider(
        value: OceanSettings.standard.glyphSize,
        minValue: OceanSettings.glyphSizeRange.lowerBound,
        maxValue: OceanSettings.glyphSizeRange.upperBound, target: nil, action: nil
    )
    private let brightnessSlider = NSSlider(
        value: OceanSettings.standard.brightness,
        minValue: OceanSettings.brightnessRange.lowerBound,
        maxValue: OceanSettings.brightnessRange.upperBound, target: nil, action: nil
    )
    private let speedValue = NSTextField(labelWithString: "")
    private let sizeValue = NSTextField(labelWithString: "")
    private let brightnessValue = NSTextField(labelWithString: "")

    init(standalone: Bool = false) {
        self.standalone = standalone
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 352),
            styleMask: standalone ? [.titled, .closable] : [.titled], backing: .buffered, defer: false
        )
        super.init()
        window.title = "Midnight ASCII Ocean"
        window.isReleasedWhenClosed = false
        if standalone { window.delegate = self }
        buildContent()
        reload()
    }

    func reload() {
        setControls(OceanPreferences.load())
    }

    private func buildContent() {
        let container = NSView()
        window.contentView = container
        let title = NSTextField(labelWithString: "Midnight ASCII Ocean")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = .labelColor
        let subtitle = NSTextField(labelWithString: "Adjust the motion and appearance of your ocean.")
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor

        let headings = NSStackView(views: [title, subtitle])
        headings.orientation = .vertical
        headings.alignment = .leading
        headings.spacing = 5

        func row(_ title: String, _ slider: NSSlider, _ value: NSTextField) -> NSStackView {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.widthAnchor.constraint(equalToConstant: 115).isActive = true
            slider.target = self
            slider.action = #selector(sliderChanged)
            slider.isContinuous = true
            slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
            slider.setAccessibilityLabel(title)
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            value.textColor = .secondaryLabelColor
            value.alignment = .right
            value.widthAnchor.constraint(equalToConstant: 50).isActive = true
            let row = NSStackView(views: [label, slider, value])
            row.alignment = .centerY
            row.spacing = 10
            return row
        }

        clockFormat.addItems(withTitles: ["24-hour (HH:mm:ss)", "12-hour (AM/PM)"])
        clockFormat.setAccessibilityLabel("Clock format")
        clockSwitch.target = self
        clockSwitch.action = #selector(clockChanged)
        let clockRow = NSStackView(views: [clockSwitch, clockFormat])
        clockRow.alignment = .centerY
        clockRow.spacing = 10
        clockSwitch.widthAnchor.constraint(equalToConstant: 115).isActive = true

        let controls = NSStackView(views: [
            row("Wave speed", speedSlider, speedValue),
            row("Character size", sizeSlider, sizeValue),
            row("Brightness", brightnessSlider, brightnessValue),
            clockRow,
            batterySwitch
        ])
        controls.orientation = .vertical
        controls.alignment = .leading
        for item in controls.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: controls.widthAnchor).isActive = true
        }
        controls.spacing = 13

        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let done = NSButton(title: "Done", target: self, action: #selector(save))
        done.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, cancel, done])
        buttons.spacing = 10

        let stack = NSStackView(views: [headings, controls, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        for item in stack.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -20)
        ])
        window.defaultButtonCell = done.cell as? NSButtonCell
    }

    private func setControls(_ settings: OceanSettings) {
        speedSlider.doubleValue = settings.speed
        sizeSlider.doubleValue = settings.glyphSize
        brightnessSlider.doubleValue = settings.brightness
        clockSwitch.state = settings.showClock ? .on : .off
        clockFormat.selectItem(at: settings.useTwelveHourClock ? 1 : 0)
        batterySwitch.state = settings.showBattery ? .on : .off
        clockChanged()
        sliderChanged()
    }

    @objc private func sliderChanged() {
        speedValue.stringValue = String(format: "%.2f×", speedSlider.doubleValue)
        sizeValue.stringValue = String(format: "%.0f%%", sizeSlider.doubleValue * 100)
        brightnessValue.stringValue = String(format: "%.0f%%", brightnessSlider.doubleValue * 100)
    }

    @objc private func clockChanged() {
        clockFormat.isEnabled = clockSwitch.state == .on
    }

    @objc private func resetDefaults() {
        setControls(.standard)
    }

    @objc private func cancel() {
        dismiss()
    }

    @objc private func save() {
        let settings = OceanSettings(
            speed: speedSlider.doubleValue,
            glyphSize: sizeSlider.doubleValue,
            brightness: brightnessSlider.doubleValue,
            showClock: clockSwitch.state == .on,
            useTwelveHourClock: clockFormat.indexOfSelectedItem == 1,
            showBattery: batterySwitch.state == .on
        ).validated()
        guard OceanPreferences.save(settings) else {
            let alert = NSAlert()
            alert.messageText = "Could not save Screen Saver settings."
            alert.informativeText = "Please try opening Midnight ASCII Ocean Settings from Applications."
            alert.beginSheetModal(for: window)
            return
        }
        didSave?(settings)
        dismiss()
    }

    func windowWillClose(_ notification: Notification) {
        if standalone { NSApp.terminate(nil) }
    }

    private func dismiss() {
        if standalone {
            window.close()
        } else if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.orderOut(nil)
        }
    }
}
