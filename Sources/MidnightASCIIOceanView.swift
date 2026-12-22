import AppKit
import ScreenSaver
import QuartzCore
import os

@objc(MidnightASCIIOceanView)
final class MidnightASCIIOceanView: ScreenSaverView {
    private let renderer = OceanRenderer()
    private var settings = OceanPreferences.load()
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
        refreshSettings()
        previousTick = CACurrentMediaTime()
        lastSettingsCheck = previousTick
        super.startAnimation()
        needsDisplay = true
    }

    override func stopAnimation() {
        super.stopAnimation()
        previousTick = 0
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
        if previousTick > 0 {
            phase += min(0.10, max(0, now - previousTick)) * settings.speed
        }
        previousTick = now

        if now - lastSettingsCheck >= 1 {
            refreshSettings()
            lastSettingsCheck = now
        }
        needsDisplay = true
    }

    private func refreshSettings() {
        settings = OceanPreferences.load()
        let description = "speed=\(settings.speed) size=\(settings.glyphSize) brightness=\(settings.brightness) clock=\(settings.showClock)"
        if description != lastSettingsDescription {
            lastSettingsDescription = description
            logger.info("Settings applied: \(description, privacy: .public)")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        renderer.draw(in: context, bounds: bounds, time: phase, settings: settings)
    }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if optionsController == nil {
            let controller = OceanOptionsController()
            controller.didSave = { [weak self] settings in
                self?.settings = settings
                self?.needsDisplay = true
            }
            optionsController = controller
        }
        optionsController?.reload()
        return optionsController?.window
    }
}
