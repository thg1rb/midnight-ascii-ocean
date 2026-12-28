import AppKit

// Drive the same AppKit visibility events even in a background test session.
private final class PreviewWindow: NSWindow {
  var exposed = true {
    didSet {
      NotificationCenter.default.post(
        name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
  }
  override var occlusionState: NSWindow.OcclusionState { exposed ? [.visible] : [] }
}

@main
struct PreviewLifecycleTest {
  static func main() {
    _ = NSApplication.shared
    let window = PreviewWindow(
      contentRect: CGRect(x: 0, y: 0, width: 425, height: 290),
      styleMask: .borderless, backing: .buffered, defer: false)
    let preview = OceanPreviewView(frame: window.contentView!.bounds)
    window.contentView = preview
    var settings = OceanSettings.standard
    settings.sky = .night
    settings.showClock = true
    settings.showBattery = false
    preview.update(settings)
    preview.start()
    func sample() -> Data {
      RunLoop.main.run(until: Date().addingTimeInterval(0.22))
      let image = preview.bitmapImageRepForCachingDisplay(in: preview.bounds)!
      preview.cacheDisplay(in: preview.bounds, to: image)
      return image.representation(using: .png, properties: [:])!
    }
    let first = sample()
    precondition(first != sample(), "Visible preview should animate")
    window.exposed = false
    let covered = sample()
    RunLoop.main.run(until: Date().addingTimeInterval(1.1))
    precondition(covered == sample(), "Covered preview must stop")
    window.exposed = true
    precondition(covered != sample(), "Restoring the window should restart preview")
    preview.togglePause()
    let paused = sample()
    precondition(paused == sample())
    preview.rehearse(.christmas, at: 9)
    let flight = sample()
    precondition(flight != paused && flight == sample())
    preview.rehearse(.newYear, at: 6.2)
    let salute = sample()
    precondition(salute != flight && salute != paused && salute == sample())
    preview.rehearse(nil)
    precondition(sample() == paused)
    preview.setPreviewMinute(360)
    let sunrise = sample()
    precondition(
      sunrise != paused && sunrise == sample(), "Draft time updates a paused preview once")
    preview.setPreviewWeather(.storm)
    let storm = sample()
    precondition(storm != sunrise && storm == sample())
    preview.setPreviewWeather(nil)
    precondition(sample() == sunrise, "Returning to settings should preserve the simulated time")
    preview.setPreviewMinute(nil)
    precondition(sample() == paused)
    preview.togglePause()
    precondition(sample() != paused)
    preview.stop()
    let stopped = sample()
    precondition(stopped == sample())
    print("PASS: visible, covered, resumed, paused, scrubbed, reset and stopped preview")
  }
}
