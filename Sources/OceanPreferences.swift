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

    private static var cachedSettings: OceanSettings?
    private static var lastRead: TimeInterval = -.infinity

    private static let preferenceStore: ScreenSaverDefaults? = {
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
    }()

    static func load(force: Bool = false) -> OceanSettings {
        let now = ProcessInfo.processInfo.systemUptime
        if !force, let cachedSettings, now - lastRead < 1.5 { return cachedSettings }
        let settings = readSettings()
        cachedSettings = settings
        lastRead = now
        return settings
    }

    private static func readSettings() -> OceanSettings {
        let defaults = preferenceStore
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

        if let defaults = preferenceStore {
            defaults.set(data, forKey: recordKey)
            defaults.set(settings.speed, forKey: "waveSpeed")
            defaults.set(settings.glyphSize, forKey: "characterSize")
            defaults.set(settings.brightness, forKey: "brightness")
            defaults.set(settings.showClock, forKey: "showClock")
            defaults.set(settings.useTwelveHourClock, forKey: "useTwelveHourClock")
            defaults.set(settings.showBattery, forKey: "showBattery")
            defaults.synchronize()
            cachedSettings = nil
            return true
        }
        cachedSettings = nil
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
    private let syncSwitch = NSButton(checkboxWithTitle: "Synchronize wave motion across displays", target: nil, action: nil)
    private let energySwitch = NSButton(checkboxWithTitle: "Reduce frame rate on battery or in Low Power Mode", target: nil, action: nil)
    private let weatherSwitch = NSButton(checkboxWithTitle: "Dynamic Weather", target: nil, action: nil)
    private let cityField = NSTextField()
    private let searchButton = NSButton(title: "Search", target: nil, action: nil)
    private let locationPopup = NSPopUpButton()
    private let weatherStatus = NSTextField(labelWithString: "")
    private var locations: [WeatherLocation] = []
    private var locationTask: URLSessionDataTask?
    private var searchGeneration = 0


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
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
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
        setControls(OceanPreferences.load(force: true))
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
            batterySwitch,
            syncSwitch,
            energySwitch
        ])
        controls.orientation = .vertical
        controls.alignment = .leading
        for item in controls.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: controls.widthAnchor).isActive = true
        }
        controls.spacing = 13

        weatherSwitch.target = self
        weatherSwitch.action = #selector(weatherChanged)
        cityField.placeholderString = "Search for a city"
        cityField.setAccessibilityLabel("Weather city")
        cityField.target = self
        cityField.action = #selector(searchCities)
        searchButton.target = self
        searchButton.action = #selector(searchCities)
        locationPopup.setAccessibilityLabel("Weather location")
        locationPopup.target = self
        locationPopup.action = #selector(locationChanged)
        let cityRow = NSStackView(views: [cityField, searchButton])
        cityField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        cityRow.spacing = 10

        weatherStatus.font = .systemFont(ofSize: 11)
        weatherStatus.textColor = .secondaryLabelColor
        weatherStatus.lineBreakMode = .byTruncatingTail
        let attribution = NSButton(title: "Weather data by Open-Meteo ↗", target: self, action: #selector(openWeatherSource))
        attribution.bezelStyle = .inline
        attribution.font = .systemFont(ofSize: 11)
        attribution.setAccessibilityLabel("Open-Meteo weather data")
        let weatherControls = NSStackView(views: [
            weatherSwitch, cityRow, locationPopup, weatherStatus, attribution
        ])
        weatherControls.orientation = .vertical
        weatherControls.alignment = .leading
        weatherControls.spacing = 8
        for item in [cityRow, locationPopup, weatherStatus] as [NSView] {
            item.widthAnchor.constraint(equalTo: weatherControls.widthAnchor).isActive = true
        }

        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let done = NSButton(title: "Done", target: self, action: #selector(save))
        done.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, cancel, done])
        buttons.spacing = 10

        let separator = NSBox()
        separator.boxType = .separator
        let stack = NSStackView(views: [headings, controls, separator, weatherControls, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        for item in stack.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.spacing = 15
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
        syncSwitch.state = settings.syncMonitors ? .on : .off
        energySwitch.state = settings.energySaver ? .on : .off
        weatherSwitch.state = settings.dynamicWeather ? .on : .off
        locationTask?.cancel()
        searchGeneration += 1
        cityField.stringValue = ""
        setLocations(settings.weatherLocation.map { [$0] } ?? [])
        weatherStatus.stringValue = "Weather updates when the screen saver is active."
        weatherChanged()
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

    private func setLocations(_ results: [WeatherLocation]) {
        locations = results
        locationPopup.removeAllItems()
        if results.isEmpty {
            locationPopup.addItem(withTitle: "Choose a city after searching")
        } else {
            locationPopup.addItems(withTitles: results.map(\.name))
            locationPopup.selectItem(at: 0)
        }
    }

    @objc private func weatherChanged() {
        let enabled = weatherSwitch.state == .on
        cityField.isEnabled = enabled
        searchButton.isEnabled = enabled
        locationPopup.isEnabled = enabled && !locations.isEmpty
    }

    @objc private func searchCities() {
        guard weatherSwitch.state == .on else { return }
        let query = cityField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            weatherStatus.stringValue = "Enter at least two characters."
            return
        }
        locationTask?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        searchButton.isEnabled = false
        weatherStatus.stringValue = "Searching…"
        locationTask = WeatherAPI.search(query) { [weak self] result in
            guard let self, self.searchGeneration == generation else { return }
            self.locationTask = nil
            self.weatherChanged()
            switch result {
            case .success(let results) where !results.isEmpty:
                self.setLocations(results)
                self.weatherStatus.stringValue = "Choose the matching city."
                self.weatherChanged()
            case .success:
                self.weatherStatus.stringValue = "No matching cities. Try another name."
            case .failure:
                self.weatherStatus.stringValue = "Could not reach the weather service. Try again."
            }
        }
    }

    @objc private func locationChanged() {
        let index = locationPopup.indexOfSelectedItem
        if locations.indices.contains(index) {
            weatherStatus.stringValue = "Selected: \(locations[index].name)"
        }
    }

    @objc private func openWeatherSource() {
        NSWorkspace.shared.open(URL(string: "https://open-meteo.com/")!)
    }

    @objc private func resetDefaults() {
        setControls(.standard)
    }

    @objc private func cancel() {
        dismiss()
    }

    @objc private func save() {
        let index = locationPopup.indexOfSelectedItem
        let location = locations.indices.contains(index) ? locations[index] : nil
        if weatherSwitch.state == .on && location == nil {
            weatherStatus.stringValue = "Search for a city and choose it before saving."
            cityField.becomeFirstResponder()
            return
        }

        let settings = OceanSettings(
            speed: speedSlider.doubleValue,
            glyphSize: sizeSlider.doubleValue,
            brightness: brightnessSlider.doubleValue,
            showClock: clockSwitch.state == .on,
            useTwelveHourClock: clockFormat.indexOfSelectedItem == 1,
            showBattery: batterySwitch.state == .on,
            dynamicWeather: weatherSwitch.state == .on,
            weatherLocation: location,
            syncMonitors: syncSwitch.state == .on,
            energySaver: energySwitch.state == .on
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
        locationTask?.cancel()
        searchGeneration += 1
        if standalone {
            window.close()
        } else if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.orderOut(nil)
        }
    }
}
