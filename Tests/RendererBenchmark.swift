import AppKit
import QuartzCore

@main struct Bench {
  static func main() {
    let count = Int(CommandLine.arguments.dropFirst().first ?? "1") ?? 1
    precondition(count > 0 && count <= NSScreen.screens.count, "Choose an available display count")
    let desktop = NSScreen.screens.prefix(count)
    let views = desktop.map { screen -> (OceanRenderer, CGContext, CGRect) in
      let size = screen.frame.size
      let w = Int(size.width * screen.backingScaleFactor)
      let h = Int(size.height * screen.backingScaleFactor)
      print("Surface: \(w) × \(h) pixels")
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      ctx.scaleBy(x: screen.backingScaleFactor, y: screen.backingScaleFactor)
      return (OceanRenderer(batteryReader: { nil }), ctx, CGRect(origin: .zero, size: size))
    }
    var settings = OceanSettings.standard
    settings.sky = .night
    settings.showClock = true
    settings.clock.date = true
    let instant = Date(timeIntervalSince1970: 1_777_788_000)
    let transition = CommandLine.arguments.contains("--transition")
    let fixedScene: OceanAtmosphere? = CommandLine.arguments.contains("--storm") ? .storm :
      (CommandLine.arguments.contains("--rain") ? .rain : nil)
    let festival = CommandLine.arguments.contains("--fireworks") ? OceanEvent.newYear :
      (CommandLine.arguments.contains("--christmas") ? OceanEvent.christmas : nil)
    settings.events.automatic = false
    let frames = transition ? 320 : 180
    var times = [Double]()
    let start = CACurrentMediaTime()
    for frame in 0..<frames {
      let before = CACurrentMediaTime()
      autoreleasepool {
        for (renderer, ctx, bounds) in views {
          let scene: OceanAtmosphere = frame < 60 ? .cloudy : .rain
          renderer.draw(
            in: ctx, bounds: bounds, time: Double(frame) / 30, settings: settings,
            weather: transition ? scene.snapshot : fixedScene?.snapshot, date: instant, previewEvent: festival?.preview(at: Double(frame) / 30 + 4))
        }
      }
      if frame >= 30 { times.append((CACurrentMediaTime() - before) * 1000) }
      let delay = start + Double(frame + 1) / 30 - CACurrentMediaTime()
      if delay > 0 { Thread.sleep(forTimeInterval: delay) }
    }
    let mean = times.reduce(0, +) / Double(times.count)
    let p95 = times.sorted()[Int(ceil(Double(times.count) * 0.95)) - 1]
    print(String(format: "%d view(s): mean %.3f ms, p95 %.3f ms", views.count, mean, p95))
  }
}
