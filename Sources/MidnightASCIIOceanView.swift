import AppKit
import ScreenSaver
import QuartzCore
import os

@objc(MidnightASCIIOceanView)
final class MidnightASCIIOceanView: ScreenSaverView {
    private let renderer = OceanRenderer()
    private var settings = OceanPreferences.load()
    private var weather: WeatherSnapshot?
    private var showStatus = true
    private var targetRate = 30.0
    private var rateStart = 30.0
    private var rateChangedAt = 0.0

    private func updateRate(at now: Double) {
        let progress = min(1, max(0, (now - rateChangedAt) / 5))
        let rate = rateStart + (targetRate - rateStart) * progress
        let interval = 1.0 / rate
        if interval != frameInterval {
            frameInterval = interval
            animationTimeInterval = interval
        }
    }

    private var frameInterval: CFTimeInterval = 1.0 / 30.0
    private var lastDrawTime: CFTimeInterval = 0
    private var wallTime = Date()
    private var phase = 7.2
    private var previousTick: CFTimeInterval = 0
    private var lastSettingsCheck: CFTimeInterval = 0
    private var optionsController: OceanOptionsController?
    private var lastGeometry = ""
    private var lastSettingsDescription = ""
    private let logger = Logger(subsystem: "com.bowornrat.midnight-ascii-ocean", category: "geometry")

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30.0
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        animationTimeInterval = 1.0 / 30.0
        autoresizingMask = [.width, .height]
    }

    override var isOpaque: Bool { true }

    override func startAnimation() {
        guard !isAnimating else { return }
        refreshSettings(force: true)
        wallTime = Date()
        previousTick = CACurrentMediaTime()
        if settings.syncMonitors { phase = previousTick * settings.speed + 7.2 }
        lastDrawTime = 0
        lastSettingsCheck = previousTick
        super.startAnimation()
        needsDisplay = true
    }

    override func stopAnimation() {
        super.stopAnimation()
        previousTick = 0
        lastDrawTime = 0
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        fitToHost()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fitToHost()
        if window == nil && isAnimating {
            stopAnimation()
        }
    }

    private func fitToHost() {
        guard let parent = superview,
              parent.bounds.width > 1, parent.bounds.height > 1 else { return }
        let target = parent.bounds
        // The legacy macOS remote host can initialize a view at another
        // monitor's resolution. The containing view owns the actual viewport.
        if frame != target {
            frame = target
        }
        let logicalBounds = CGRect(origin: .zero, size: target.size)
        if bounds != logicalBounds {
            bounds = logicalBounds
        }
        let description = "viewport=\(NSStringFromRect(bounds)) parent=\(NSStringFromRect(target)) scale=\(window?.backingScaleFactor ?? 1) preview=\(isPreview)"
        if description != lastGeometry {
            lastGeometry = description
            logger.info("\(description, privacy: .public)")
        }
    }

    override func animateOneFrame() {
        guard window != nil, !isHiddenOrHasHiddenAncestor else {
            previousTick = 0
            return
        }
        fitToHost()
        let now = CACurrentMediaTime()
        if now - lastSettingsCheck >= 2 {
            refreshSettings()
            lastSettingsCheck = now
        }
        // A shared monotonic clock keeps independently created view instances on the
        // same wave phase, including when a second display is connected later.
        if settings.syncMonitors {
            phase = now * settings.speed + 7.2
        } else if previousTick > 0 {
            phase += min(0.10, max(0, now - previousTick)) * settings.speed
        }
        previousTick = now

        if frameInterval != 1 / targetRate { updateRate(at: now) }
        if now - lastDrawTime >= frameInterval * 0.9 {
            wallTime = Date()
            lastDrawTime = now
            needsDisplay = true
        }
    }

    private func refreshSettings(force: Bool = false) {
        settings = OceanPreferences.load(force: force)
        if !isPreview, settings.statusDisplay != "all", let screen = window?.screen {
            showStatus = settings.showsStatus(on: screen.oceanID, connected: NSScreen.screens.map(\.oceanID))
        } else {
            showStatus = true
        }
        weather = WeatherService.shared.snapshot(enabled: settings.dynamicWeather, location: settings.weatherLocation)
        let batteryPower = BatteryStatus.current()?.state == .onBattery
        let reduce = settings.energySaver && (batteryPower || ProcessInfo.processInfo.isLowPowerModeEnabled)
        let rate = isPreview ? 15.0 : (reduce ? 20.0 : 30.0)
        if targetRate != rate {
            rateStart = isPreview ? rate : 1 / frameInterval
            targetRate = rate
            rateChangedAt = CACurrentMediaTime()
            updateRate(at: rateChangedAt)
        }
        let description = "speed=\(settings.speed) size=\(settings.glyphSize) brightness=\(settings.brightness) clock=\(settings.showClock) sync=\(settings.syncMonitors) fps=\(Int(rate)) weather=\(weather?.kind.rawValue ?? (settings.dynamicWeather ? "waiting" : "off"))"
        if description != lastSettingsDescription {
            lastSettingsDescription = description
            logger.info("Settings applied: \(description, privacy: .public)")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        renderer.draw(in: context, bounds: bounds, time: phase, settings: settings, weather: weather, date: wallTime, showStatus: showStatus)
    }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if optionsController == nil {
            let controller = OceanOptionsController()
            controller.didSave = { [weak self] settings in
                self?.refreshSettings(force: true)
                self?.needsDisplay = true
            }
            optionsController = controller
        }
        optionsController?.reload()
        return optionsController?.window
    }
}
