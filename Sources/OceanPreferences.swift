import AppKit
import ScreenSaver

extension NSScreen {
    var oceanID: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else {
            return localizedName
        }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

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

        // Registered defaults also exist on a clean install. Only persisted
        // legacy keys or a previous settings record indicate an upgrade.
        guard let defaults else { return .standard }
        let domain = defaults.persistentDomain(forName: identifier) ?? [:]
        let oldKeys = ["waveSpeed", "characterSize", "brightness", "showClock", "showBattery", "useTwelveHourClock"]
        let upgrading = oldKeys.contains { domain[$0] != nil } || defaults.data(forKey: recordKey) != nil ||
            FileManager.default.fileExists(atPath: sharedURL.path)
        return OceanSettings(
            speed: defaults.double(forKey: "waveSpeed"),
            glyphSize: defaults.double(forKey: "characterSize"),
            brightness: defaults.double(forKey: "brightness"),
            events: upgrading ? .legacy : EventPreferences(),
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

/// Renders the live scene from draft preferences, independently of any active screen saver.
final class OceanPreviewView: NSView {
    private let renderer = OceanRenderer()
    private let weatherService = WeatherService(persistCache: false)
    private var settings = OceanSettings.standard
    private var weather: WeatherSnapshot?
    private var timer: Timer?
    private var active = false
    private var simulatedMinute: Int?
    private var frozenDate: Date?
    private var lastTick = 0.0
    private var lastWeatherCheck = 0.0
    private var phase = 7.2
    private var previewTimeline = EventTimeline()
    private var rehearsal: OceanEvent?
    private var rehearsalTime = 0.0
    var playbackChanged: ((Double?) -> Void)?

    func rehearse(_ scene: OceanEvent?, at seconds: Double = 0) {
        rehearsal = scene
        rehearsalTime = min(OceanEvent.previewLength, max(0, seconds))
        playbackChanged?(scene == nil ? nil : rehearsalTime)
        updateStatus()
        needsDisplay = true
    }
    private(set) var paused = false
    var statusChanged: ((String) -> Void)?
    private var lastStatus = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        setAccessibilityRole(.image)
        setAccessibilityLabel("Animated ocean live preview")
        identifier = NSUserInterfaceItemIdentifier("ocean-live-preview")
    }

    required init?(coder: NSCoder) { nil }

    func update(_ settings: OceanSettings) {
        let changed = self.settings.dynamicWeather != settings.dynamicWeather || self.settings.weatherLocation != settings.weatherLocation
        self.settings = settings
        if changed { weather = nil }
        if changed && timer != nil {
            refreshWeather()
        } else {
            updateStatus()
        }
        needsDisplay = true
    }

    func start() {
        active = true
        reconcileTimer()
    }

    @objc private func reconcileTimer() {
        let visible = window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
        guard active && visible && !paused else {
            // AppKit may still request a backing-store snapshot while covered.
            if frozenDate == nil { frozenDate = Date() }
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        frozenDate = nil
        lastTick = ProcessInfo.processInfo.systemUptime
        lastWeatherCheck = lastTick
        refreshWeather()
        let timer = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        needsDisplay = true
    }

    func stop() {
        active = false
        reconcileTimer()
        _ = weatherService.snapshot(enabled: false, location: nil)
        weather = nil
    }

    func togglePause() {
        paused.toggle()
        frozenDate = paused ? Date() : nil
        reconcileTimer()
        updateStatus()
    }

    private var simulatedWeather: OceanAtmosphere?

    func setPreviewWeather(_ scene: OceanAtmosphere?) {
        simulatedWeather = scene
        if timer != nil { refreshWeather() } else { updateStatus() }
        needsDisplay = true
    }

    func setPreviewMinute(_ minute: Int?) {
        simulatedMinute = minute
        updateStatus()
        needsDisplay = true
    }

    private var draftLight: SkyLighting? {
        simulatedMinute.map { SkyLighting.at(hour: Double($0) / 60) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        guard let window else { stop(); return }
        NotificationCenter.default.addObserver(self, selector: #selector(reconcileTimer),
            name: NSWindow.didChangeOcclusionStateNotification, object: window)
        reconcileTimer()
    }

    override func viewDidHide() {
        super.viewDidHide()
        reconcileTimer()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        reconcileTimer()
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = min(0.1, max(0, now - lastTick))
        phase += delta * settings.speed
        if rehearsal != nil {
            let previousSecond = Int(rehearsalTime)
            rehearsalTime += max(0, now - lastTick)
            if rehearsalTime >= OceanEvent.previewLength {
                rehearse(nil)
            } else {
                playbackChanged?(rehearsalTime)
                if Int(rehearsalTime) != previousSecond { updateStatus() }
            }
        }
        lastTick = now
        if now - lastWeatherCheck >= 1 {
            refreshWeather()
            lastWeatherCheck = now
        }
        needsDisplay = true
    }

    private func refreshWeather() {
        let next = weatherService.snapshot(enabled: simulatedWeather == nil && settings.dynamicWeather, location: settings.weatherLocation)
        if next != weather {
            weather = next
            needsDisplay = true
        }
        updateStatus()
    }

    private func updateStatus() {
        let status: String
        if let simulatedWeather {
            status = "Simulation · " + simulatedWeather.title
        } else if settings.dynamicWeather {
            if settings.weatherLocation == nil {
                status = "Choose a city to preview live weather."
            } else if let weather {
                status = "Live weather · \(weather.kind.title)"
            } else {
                status = "Waiting for live weather…"
            }
        } else {
            status = "\(settings.theme.title) · \(settings.atmosphere.title)"
        }
        let sky = (draftLight ?? settings.sky.lighting(at: frozenDate ?? Date())).map { " · \($0.title)" } ?? ""
        let text: String
        if let rehearsal {
            let local = (rehearsal.hour * 3600 + Int(floor(rehearsalTime + rehearsal.previewStart)) + 86400) % 86400
            let mock = String(format: "%02d:%02d:%02d", local / 3600, local / 60 % 60, local % 60)
            text = "Preview · " + rehearsal.name + " · " + mock + (paused ? " · Paused" : "")
        } else {
            text = paused ? "Paused — \(status)\(sky)" : status + sky
        }
        if text != lastStatus {
            lastStatus = text
            statusChanged?(text)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let now = frozenDate ?? Date()
        let date = simulatedMinute.flatMap {
            Calendar.autoupdatingCurrent.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: now)
        } ?? now
        var draft = settings
        if let simulatedWeather {
            draft.dynamicWeather = false
            draft.atmosphere = simulatedWeather
        }
        // Simulated dates never select a real holiday or enter the saved record.
        let scene = rehearsal?.preview(at: rehearsalTime)
        draft.events.automatic = false
        let actual = scene == nil ? previewTimeline.frame(at: now, preferences: settings.events) : nil
        var shownDate = date
        if let rehearsal {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .autoupdatingCurrent
            let year = calendar.component(.year, from: now)
            let parts = DateComponents(year: rehearsal.year ?? year, month: rehearsal.month,
                                       day: rehearsal.day, hour: rehearsal.hour)
            if let start = calendar.date(from: parts) { shownDate = start.addingTimeInterval(rehearsalTime + rehearsal.previewStart) }
        }
        renderer.draw(in: context, bounds: bounds, time: phase, settings: draft, weather: simulatedWeather == nil ? weather : nil,
                      transitionWeather: false, date: shownDate, previewLighting: draftLight, previewEvent: scene ?? actual)
    }

    deinit { timer?.invalidate() }
}

final class OceanOptionsController: NSObject, NSWindowDelegate {
    let window: NSWindow
    var didSave: ((OceanSettings) -> Void)?
    private let standalone: Bool
    private let preview = OceanPreviewView(frame: .zero)
    private let timeSlider = NSSlider(value: 0, minValue: 0, maxValue: 1439, target: nil, action: nil)
    private let weatherDraft = NSPopUpButton(frame: .zero, pullsDown: false)
    private let timeText = NSTextField(labelWithString: "00:00")
    private let nowButton = NSButton(title: "Now", target: nil, action: nil)
    private let displayPopup = NSPopUpButton()
    private let previewStatus = NSTextField(labelWithString: "")
    private let pauseButton = NSButton(title: "Pause", target: nil, action: nil)

    private let presetPopup = NSPopUpButton()
    private let themePopup = NSPopUpButton()
    private let atmospherePopup = NSPopUpButton()
    private let clockSwitch = NSButton(checkboxWithTitle: "Show clock", target: nil, action: nil)
    private let clockFormat = NSPopUpButton()
    private let clockSeconds = NSButton(checkboxWithTitle: "Show seconds", target: nil, action: nil)
    private let clockDate = NSButton(checkboxWithTitle: "Show date", target: nil, action: nil)
    private let clockPosition = NSPopUpButton()
    private let clockStyle = NSPopUpButton()
    private let clockColor = NSPopUpButton()
    private let clockSize = NSSlider(value: 1, minValue: ClockCustomization.sizeRange.lowerBound,
                                    maxValue: ClockCustomization.sizeRange.upperBound, target: nil, action: nil)
    private let clockSizeValue = NSTextField(labelWithString: "")
    private let skyPopup = NSPopUpButton()
    private let batterySwitch = NSButton(checkboxWithTitle: "Show battery status", target: nil, action: nil)
    private let syncSwitch = NSButton(checkboxWithTitle: "Synchronize wave motion across displays", target: nil, action: nil)
    private let energySwitch = NSButton(checkboxWithTitle: "Reduce frame rate on battery or in Low Power Mode", target: nil, action: nil)
    private let weatherSwitch = NSButton(checkboxWithTitle: "Dynamic Weather", target: nil, action: nil)
    private let cityField = NSTextField()
    private let searchButton = NSButton(title: "Search", target: nil, action: nil)
    private let locationPopup = NSPopUpButton()
    private let weatherStatus = NSTextField(labelWithString: "")
    private let eventMode = NSPopUpButton()
    private let eventPicker = NSPopUpButton()
    private var eventSwitches: [NSButton] = []
    private var disabledEvents = Set<String>()
    private let eventSlider = NSSlider(value: 0, minValue: 0, maxValue: OceanEvent.previewLength - 0.01, target: nil, action: nil)
    private let stopEvent = NSButton(title: "Stop", target: nil, action: nil)
    private let eventTime = NSTextField(labelWithString: "00:00")
    private let sectionSelector = NSSegmentedControl(labels: ["Appearance", "Sky", "Clock", "Displays", "Power", "Effects", "Events"],
                                                      trackingMode: .selectOne, target: nil, action: nil)
    private var sections: [NSView] = []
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
    private let rainSlider = NSSlider(value: 1, minValue: 0, maxValue: 1.5, target: nil, action: nil)
    private let foamSlider = NSSlider(value: 1, minValue: 0, maxValue: 1.5, target: nil, action: nil)
    private let reflectionSlider = NSSlider(value: 1, minValue: 0, maxValue: 1.5, target: nil, action: nil)
    private let rainValue = NSTextField(labelWithString: "")
    private let foamValue = NSTextField(labelWithString: "")
    private let reflectionValue = NSTextField(labelWithString: "")
    private let brightnessValue = NSTextField(labelWithString: "")

    init(standalone: Bool = false) {
        self.standalone = standalone
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 570),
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
        preview.rehearse(nil)
        if preview.paused { togglePreview() }
        weatherDraft.selectItem(at: 0)
        preview.setPreviewWeather(nil)
        resetPreviewTime()
        setControls(OceanPreferences.load(force: true))
        preview.start()
    }

    private func vertical(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        for item in views {
            item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    private func detail(_ string: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: string)
        field.font = .systemFont(ofSize: 12)
        field.textColor = .secondaryLabelColor
        return field
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func labeledRow(_ title: String, _ control: NSView, value: NSView? = nil) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.widthAnchor.constraint(equalToConstant: 108).isActive = true
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views = [label, control] as [NSView]
        if let value { views.append(value) }
        let row = NSStackView(views: views)
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func sliderRow(_ title: String, _ slider: NSSlider, _ value: NSTextField) -> NSStackView {
        slider.target = self
        slider.action = #selector(controlChanged)
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 45).isActive = true
        return labeledRow(title, slider, value: value)
    }

    private func themeSwatch(_ theme: OceanTheme) -> NSImage {
        NSImage(size: NSSize(width: 36, height: 12), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
            context.addPath(path)
            context.clip()
            for index in 0..<6 {
                context.setFillColor(theme.shade(Double(index + 1) / 6))
                context.fill(CGRect(x: CGFloat(index) * 6, y: 0, width: 6, height: 12))
            }
            return true
        }
    }

    private func buildContent() {
        let container = NSView()
        window.contentView = container

        let title = NSTextField(labelWithString: "Midnight ASCII Ocean")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        let subtitle = detail("Customize your ocean and see the result in real time.")
        let headings = vertical([title, subtitle], spacing: 4)

        let previewHeading = NSTextField(labelWithString: "Live Preview")
        previewHeading.font = .systemFont(ofSize: 15, weight: .semibold)
        let headerSpacer = NSView()
        headerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pauseButton.target = self
        pauseButton.action = #selector(togglePreview)
        pauseButton.bezelStyle = .rounded
        pauseButton.setAccessibilityLabel("Pause or resume live preview")
        let previewHeader = NSStackView(views: [previewHeading, headerSpacer, pauseButton])
        previewHeader.alignment = .centerY
        preview.heightAnchor.constraint(equalToConstant: 290).isActive = true
        previewStatus.font = .systemFont(ofSize: 12, weight: .medium)
        previewStatus.textColor = .secondaryLabelColor
        previewStatus.lineBreakMode = .byTruncatingTail
        preview.statusChanged = { [weak self] in self?.previewStatus.stringValue = $0 }
        timeSlider.identifier = NSUserInterfaceItemIdentifier("sky-preview-time")
        timeSlider.setAccessibilityLabel("Preview time")
        timeSlider.toolTip = "Preview a local time without changing your saved sky or weather."
        timeSlider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timeSlider.isContinuous = true
        timeSlider.target = self
        timeSlider.action = #selector(scrubTime)
        timeText.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timeText.widthAnchor.constraint(equalToConstant: 126).isActive = true
        nowButton.target = self
        nowButton.action = #selector(resetPreviewTime)
        let timeline = NSStackView(views: [NSTextField(labelWithString: "Sky time"), timeSlider, timeText, nowButton])
        timeline.alignment = .centerY
        timeSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        weatherDraft.addItems(withTitles: ["Use settings"] + OceanAtmosphere.allCases.map(\.title))
        weatherDraft.setAccessibilityLabel("Preview weather")
        weatherDraft.target = self
        weatherDraft.action = #selector(simulateWeather)
        let conditions = NSStackView(views: [NSTextField(labelWithString: "Preview weather"), weatherDraft])
        let previewColumn = vertical([
            previewHeader, preview, timeline, previewStatus,
            conditions
        ], spacing: 11)
        previewColumn.widthAnchor.constraint(equalToConstant: 425).isActive = true

        presetPopup.addItems(withTitles: ["Custom"] + OceanPreset.allCases.map(\.title))
        presetPopup.setAccessibilityLabel("Preset")
        presetPopup.target = self
        presetPopup.action = #selector(presetChanged)
        themePopup.addItems(withTitles: OceanTheme.allCases.map(\.title))
        for (index, theme) in OceanTheme.allCases.enumerated() {
            themePopup.item(at: index)?.image = themeSwatch(theme)
        }
        themePopup.setAccessibilityLabel("Color theme")
        atmospherePopup.addItems(withTitles: OceanAtmosphere.allCases.map(\.title))
        atmospherePopup.setAccessibilityLabel("Atmosphere")
        skyPopup.addItems(withTitles: SkyMode.allCases.map(\.title))
        skyPopup.setAccessibilityLabel("Dynamic Sky")
        clockFormat.addItems(withTitles: ["24-hour", "12-hour (AM/PM)"])
        clockPosition.addItems(withTitles: ClockPosition.allCases.map(\.title))
        clockPosition.setAccessibilityLabel("Clock position")
        clockStyle.addItems(withTitles: ClockStyle.allCases.map(\.title))
        clockStyle.setAccessibilityLabel("Clock style")
        clockColor.addItems(withTitles: ClockColor.allCases.map(\.title))
        clockColor.setAccessibilityLabel("Clock color")
        clockFormat.setAccessibilityLabel("Clock format")

        for control in [themePopup, atmospherePopup, skyPopup, clockFormat, clockSwitch, clockSeconds,
                        clockDate, clockPosition, clockStyle, clockColor, batterySwitch, syncSwitch, energySwitch, weatherSwitch] as [NSControl] {
            control.target = self
            control.action = #selector(controlChanged)
        }

        let appearance = vertical([
            labeledRow("Preset", presetPopup),
            labeledRow("Color theme", themePopup),
            detail("Presets set a theme, motion, and offline atmosphere. Your city and clock preferences are preserved."),
            separator(),
            sliderRow("Wave speed", speedSlider, speedValue),
            sliderRow("Character size", sizeSlider, sizeValue),
            sliderRow("Brightness", brightnessSlider, brightnessValue)
        ], spacing: 11)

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
        cityRow.spacing = 8
        weatherStatus.font = .systemFont(ofSize: 11)
        weatherStatus.textColor = .secondaryLabelColor
        weatherStatus.lineBreakMode = .byTruncatingTail
        let attribution = NSButton(title: "Weather data by Open-Meteo ↗", target: self, action: #selector(openWeatherSource))
        attribution.bezelStyle = .inline
        attribution.font = .systemFont(ofSize: 11)
        attribution.setAccessibilityLabel("Open-Meteo weather data")
        attribution.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let weather = vertical([
            labeledRow("Dynamic Sky", skyPopup),
            detail("Follow local time or choose a fixed sunrise, day, sunset, or starry night."),
            separator(), labeledRow("Atmosphere", atmospherePopup),
            detail("Choose an offline scene, or let live weather determine the atmosphere."),
            separator(), weatherSwitch, cityRow, locationPopup, weatherStatus, attribution
        ], spacing: 11)

        let dateRow = NSStackView(views: [clockSeconds, clockDate])
        dateRow.distribution = .fillEqually
        let clock = vertical([
            clockSwitch,
            labeledRow("Time format", clockFormat),
            dateRow,
            labeledRow("Position", clockPosition),
            labeledRow("Style", clockStyle),
            labeledRow("Color", clockColor),
            sliderRow("Clock size", clockSize, clockSizeValue),
            separator(), batterySwitch,
            detail("The date, battery, and weather details share the clock's alignment.")
        ], spacing: 10)

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        displayPopup.setAccessibilityLabel("Status display")
        displayPopup.target = self
        displayPopup.action = #selector(controlChanged)
        let displays = vertical([
            labeledRow("Show status", displayPopup),
            detail("Choose where the clock, date, battery and weather appear. Other displays show only the scene. If the chosen display is disconnected, status moves to the main display."),
            separator(), syncSwitch,
            detail("Use a shared animation phase so waves move together on connected displays, while each display keeps its own size.")
        ], spacing: 10)

        let performance = vertical([
            energySwitch,
            detail("Ease from 30 to 20 FPS over five seconds on battery or in Low Power Mode. Preview runs at 15 FPS.")
        ], spacing: 10)
        let resetEffects = NSButton(title: "Reset Effects", target: self, action: #selector(restoreEffects))
        let effects = vertical([
            sliderRow("Rain density", rainSlider, rainValue),
            sliderRow("Crest foam", foamSlider, foamValue),
            sliderRow("Reflections", reflectionSlider, reflectionValue),
            separator(),
            detail("Try Rain or Thunderstorm in Preview weather. Stronger winds create more foam. Reflections follow the sun and moon in Dynamic Sky."),
            resetEffects
        ], spacing: 14)
        sections = [appearance, weather, clock, displays, performance, effects, eventSection()]

        sectionSelector.target = self
        sectionSelector.action = #selector(sectionChanged)
        sectionSelector.segmentStyle = .rounded
        sectionSelector.segmentDistribution = .fillProportionally
        sectionSelector.font = .systemFont(ofSize: 12)
        sectionSelector.setAccessibilityLabel("Settings section")
        sectionSelector.selectedSegment = 0
        let sectionHost = NSView()
        sectionHost.heightAnchor.constraint(equalToConstant: 365).isActive = true
        for section in sections {
            section.translatesAutoresizingMaskIntoConstraints = false
            sectionHost.addSubview(section)
            NSLayoutConstraint.activate([
                section.leadingAnchor.constraint(equalTo: sectionHost.leadingAnchor),
                section.trailingAnchor.constraint(equalTo: sectionHost.trailingAnchor),
                section.topAnchor.constraint(equalTo: sectionHost.topAnchor),
                section.bottomAnchor.constraint(lessThanOrEqualTo: sectionHost.bottomAnchor)
            ])
        }
        let controls = vertical([sectionSelector, sectionHost], spacing: 14)

        let body = NSStackView(views: [previewColumn, controls])
        body.alignment = .top
        body.distribution = .fill
        body.spacing = 24

        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(resetDefaults))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let done = NSButton(title: "Done", target: self, action: #selector(save))
        done.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, cancel, done])
        buttons.spacing = 10

        let stack = vertical([headings, body, separator(), buttons], spacing: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -18)
        ])
        window.defaultButtonCell = done.cell as? NSButtonCell
        sectionChanged()
    }

    private var selectedLocation: WeatherLocation? {
        let index = locationPopup.indexOfSelectedItem
        return locations.indices.contains(index) ? locations[index] : nil
    }

    private func readControls() -> OceanSettings {
        OceanSettings(
            speed: speedSlider.doubleValue,
            glyphSize: sizeSlider.doubleValue,
            brightness: brightnessSlider.doubleValue,
            events: EventPreferences(automatic: eventMode.indexOfSelectedItem == 0, disabled: disabledEvents),
            rainAmount: rainSlider.doubleValue,
            foamAmount: foamSlider.doubleValue,
            reflectionAmount: reflectionSlider.doubleValue,
            showClock: clockSwitch.state == .on,
            useTwelveHourClock: clockFormat.indexOfSelectedItem == 1,
            showBattery: batterySwitch.state == .on,
            dynamicWeather: weatherSwitch.state == .on,
            weatherLocation: selectedLocation,
            statusDisplay: displayPopup.selectedItem?.representedObject as? String ?? "all",
            syncMonitors: syncSwitch.state == .on,
            energySaver: energySwitch.state == .on,
            theme: OceanTheme.allCases[themePopup.indexOfSelectedItem],
            atmosphere: OceanAtmosphere.allCases[atmospherePopup.indexOfSelectedItem],
            sky: SkyMode.allCases[skyPopup.indexOfSelectedItem],
            clock: ClockCustomization(seconds: clockSeconds.state == .on, date: clockDate.state == .on,
                                      size: clockSize.doubleValue, position: ClockPosition.allCases[clockPosition.indexOfSelectedItem],
                                      style: ClockStyle.allCases[clockStyle.indexOfSelectedItem], color: ClockColor.allCases[clockColor.indexOfSelectedItem])
        )
    }

    @objc private func screensChanged() {
        populateDisplays(selection: displayPopup.selectedItem?.representedObject as? String ?? "all")
    }

    private func populateDisplays(selection: String) {
        displayPopup.removeAllItems()
        func addDisplay(_ name: String, _ id: String) {
            displayPopup.menu?.addItem(withTitle: name, action: nil, keyEquivalent: "").representedObject = id
        }
        addDisplay("All displays", "all")
        addDisplay("Main display only", "primary")
        for (index, screen) in NSScreen.screens.enumerated() {
            addDisplay("\(index + 1) · \(screen.localizedName)", screen.oceanID)
        }
        if let item = displayPopup.itemArray.first(where: { $0.representedObject as? String == selection }) {
            displayPopup.select(item)
        } else {
            addDisplay("Disconnected display", selection)
            displayPopup.selectItem(at: displayPopup.numberOfItems - 1)
        }
    }

    private func setControls(_ settings: OceanSettings) {
        speedSlider.doubleValue = settings.speed
        sizeSlider.doubleValue = settings.glyphSize
        eventMode.selectItem(at: settings.events.automatic ? 0 : 1)
        disabledEvents = settings.events.disabled
        for (rule, button) in zip(OceanEvent.catalog, eventSwitches) {
            button.state = disabledEvents.contains(rule.id) ? .off : .on
        }
        rainSlider.doubleValue = settings.rainAmount
        foamSlider.doubleValue = settings.foamAmount
        reflectionSlider.doubleValue = settings.reflectionAmount
        brightnessSlider.doubleValue = settings.brightness
        themePopup.selectItem(at: OceanTheme.allCases.firstIndex(of: settings.theme)!)
        atmospherePopup.selectItem(at: OceanAtmosphere.allCases.firstIndex(of: settings.atmosphere)!)
        skyPopup.selectItem(at: SkyMode.allCases.firstIndex(of: settings.sky)!)
        clockSeconds.state = settings.clock.seconds ? .on : .off
        clockDate.state = settings.clock.date ? .on : .off
        clockSize.doubleValue = settings.clock.size
        clockPosition.selectItem(at: ClockPosition.allCases.firstIndex(of: settings.clock.position)!)
        clockStyle.selectItem(at: ClockStyle.allCases.firstIndex(of: settings.clock.style)!)
        clockColor.selectItem(at: ClockColor.allCases.firstIndex(of: settings.clock.color)!)
        clockSwitch.state = settings.showClock ? .on : .off
        clockFormat.selectItem(at: settings.useTwelveHourClock ? 1 : 0)
        batterySwitch.state = settings.showBattery ? .on : .off
        populateDisplays(selection: settings.statusDisplay)
        syncSwitch.state = settings.syncMonitors ? .on : .off
        energySwitch.state = settings.energySaver ? .on : .off
        weatherSwitch.state = settings.dynamicWeather ? .on : .off
        locationTask?.cancel()
        locationTask = nil
        searchGeneration += 1
        cityField.stringValue = ""
        setLocations(settings.weatherLocation.map { [$0] } ?? [])
        weatherStatus.stringValue = "Weather updates when the screen saver is active."
        controlChanged()
    }

    private func eventSection() -> NSStackView {
        eventMode.addItems(withTitles: ["Automatic", "Off"])
        eventMode.setAccessibilityLabel("Event schedule")
        eventMode.toolTip = "Automatic follows local time. Off keeps only the ocean and sky."
        eventMode.target = self
        eventMode.action = #selector(controlChanged)
        var rows: [NSView] = [labeledRow("Schedule", eventMode),
                              detail("Local time on this Mac · Sky time affects only the preview.")]
        for rule in OceanEvent.catalog {
            let toggle = NSButton(checkboxWithTitle: rule.name, target: self, action: #selector(controlChanged))
            toggle.identifier = .init("event-" + rule.id)
            eventSwitches.append(toggle)
            let hours = NSTextField(labelWithString: rule.schedule)
            hours.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            hours.textColor = .secondaryLabelColor
            let row = NSStackView(views: [toggle, NSView(), hours])
            row.alignment = .centerY
            rows.append(row)
            rows.append(detail(rule.description))
        }
        eventPicker.addItems(withTitles: OceanEvent.catalog.map(\.name))
        eventPicker.setAccessibilityLabel("Event preview")
        eventPicker.target = self
        eventPicker.action = #selector(endEvent)
        let play = NSButton(title: "Play Event", target: self, action: #selector(playEvent))
        play.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        play.imagePosition = .imageLeading
        play.contentTintColor = .controlAccentColor
        eventPicker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        eventSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stopEvent.target = self
        stopEvent.action = #selector(endEvent)
        stopEvent.isEnabled = false
        eventSlider.identifier = .init("event-timeline")
        eventSlider.setAccessibilityLabel("Event timeline")
        eventSlider.isContinuous = true
        eventSlider.target = self
        eventSlider.action = #selector(scrubEvent)
        eventTime.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        eventTime.widthAnchor.constraint(equalToConstant: 48).isActive = true
        preview.playbackChanged = { [weak self] seconds in
            guard let self else { return }
            self.stopEvent.isEnabled = seconds != nil
            self.eventSlider.doubleValue = seconds ?? 0
            self.eventTime.stringValue = String(format: "00:%02d", Int(seconds ?? 0))
            self.eventSlider.setAccessibilityValueDescription(self.eventTime.stringValue)
        }
        rows += [separator(), NSStackView(views: [eventPicker, play, stopEvent]),
                 NSStackView(views: [eventSlider, eventTime]),
                 detail("Try a 20-second preview even when events are off. New Year reaches midnight at 00:05. Pause to inspect a frame.")]
        return vertical(rows, spacing: 10)
    }

    @objc private func playEvent() {
        if preview.paused { togglePreview() }
        preview.rehearse(OceanEvent.catalog[eventPicker.indexOfSelectedItem])
    }

    @objc private func scrubEvent() {
        preview.rehearse(OceanEvent.catalog[eventPicker.indexOfSelectedItem], at: eventSlider.doubleValue)
    }

    @objc private func endEvent() { preview.rehearse(nil) }

    @objc private func sectionChanged() {
        if sectionSelector.selectedSegment != sections.count - 1 { preview.rehearse(nil) }
        for (index, section) in sections.enumerated() {
            section.isHidden = index != sectionSelector.selectedSegment
        }
    }

    @objc private func restoreEffects() {
        rainSlider.doubleValue = OceanSettings.standard.rainAmount
        foamSlider.doubleValue = OceanSettings.standard.foamAmount
        reflectionSlider.doubleValue = OceanSettings.standard.reflectionAmount
        controlChanged()
    }

    @objc private func controlChanged() {
        for (rule, button) in zip(OceanEvent.catalog, eventSwitches) {
            button.isEnabled = eventMode.indexOfSelectedItem == 0
            if button.state == .on { disabledEvents.remove(rule.id) } else { disabledEvents.insert(rule.id) }
        }
        rainValue.stringValue = String(format: "%.0f%%", rainSlider.doubleValue * 100)
        foamValue.stringValue = String(format: "%.0f%%", foamSlider.doubleValue * 100)
        reflectionValue.stringValue = String(format: "%.0f%%", reflectionSlider.doubleValue * 100)
        speedValue.stringValue = String(format: "%.2f×", speedSlider.doubleValue)
        sizeValue.stringValue = String(format: "%.0f%%", sizeSlider.doubleValue * 100)
        brightnessValue.stringValue = String(format: "%.0f%%", brightnessSlider.doubleValue * 100)
        clockSizeValue.stringValue = String(format: "%.0f%%", clockSize.doubleValue * 100)
        for control in [clockFormat, clockSeconds, clockDate, clockPosition, clockStyle, clockColor, clockSize] as [NSControl] {
            control.isEnabled = clockSwitch.state == .on
        }
        let enabled = weatherSwitch.state == .on
        cityField.isEnabled = enabled
        searchButton.isEnabled = enabled && locationTask == nil
        locationPopup.isEnabled = enabled && !locations.isEmpty
        atmospherePopup.isEnabled = !enabled
        let settings = readControls()
        let match = OceanPreset.matching(settings)
        presetPopup.selectItem(at: match.flatMap { OceanPreset.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        preview.update(settings)
    }

    @objc private func presetChanged() {
        let index = presetPopup.indexOfSelectedItem - 1
        guard OceanPreset.allCases.indices.contains(index) else { return }
        let settings = OceanPreset.allCases[index].applying(to: readControls())
        setControls(settings)
    }

    @objc private func scrubTime() {
        let minute = Int(timeSlider.doubleValue.rounded())
        let hour = minute / 60
        let period = hour < 5 || hour >= 20 ? "Night" : hour < 12 ? "Morning" : hour < 17 ? "Day" : "Evening"
        timeText.textColor = .systemOrange
        timeText.stringValue = String(format: "Sim %02d:%02d · %@", hour, minute % 60, period)
        timeSlider.setAccessibilityValueDescription(timeText.stringValue)
        nowButton.isEnabled = true
        preview.setPreviewMinute(minute)
    }

    @objc private func resetPreviewTime() {
        let now = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: Date())
        timeSlider.doubleValue = Double((now.hour ?? 0) * 60 + (now.minute ?? 0))
        timeText.textColor = .labelColor
        timeText.stringValue = "Live"
        timeSlider.setAccessibilityValueDescription("Live")
        nowButton.isEnabled = false
        preview.setPreviewMinute(nil)
    }

    @objc private func togglePreview() {
        preview.togglePause()
        pauseButton.title = preview.paused ? "Resume" : "Pause"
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
            switch result {
            case .success(let results) where !results.isEmpty:
                self.setLocations(results)
                self.weatherStatus.stringValue = "Choose the matching city."
            case .success:
                self.weatherStatus.stringValue = "No matching cities. Try another name."
            case .failure:
                self.weatherStatus.stringValue = "Could not reach the weather service. Try again."
            }
            self.controlChanged()
        }
    }

    @objc private func locationChanged() {
        if let selectedLocation {
            weatherStatus.stringValue = "Selected: \(selectedLocation.name)"
        }
        controlChanged()
    }

    @objc private func openWeatherSource() {
        NSWorkspace.shared.open(URL(string: "https://open-meteo.com/")!)
    }

    @objc private func simulateWeather() {
        let index = weatherDraft.indexOfSelectedItem
        preview.setPreviewWeather(index > 0 ? OceanAtmosphere.allCases[index - 1] : nil)
    }

    @objc private func resetDefaults() {
        preview.rehearse(nil)
        weatherDraft.selectItem(at: 0)
        simulateWeather()
        resetPreviewTime()
        setControls(.standard)
    }

    @objc private func cancel() {
        dismiss()
    }

    @objc private func save() {
        let draft = readControls()
        if draft.dynamicWeather && draft.weatherLocation == nil {
            sectionSelector.selectedSegment = 1
            sectionChanged()
            weatherStatus.stringValue = "Search for a city and choose it before saving."
            window.makeFirstResponder(cityField)
            return
        }

        let settings = draft.validated()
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
        preview.stop()
        locationTask?.cancel()
        searchGeneration += 1
        if standalone { NSApp.terminate(nil) }
    }

    private func dismiss() {
        preview.stop()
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
