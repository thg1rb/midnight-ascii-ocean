import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

private extension WeatherSnapshot {
    static func example(_ kind: WeatherKind) -> WeatherSnapshot {
        let code: Int
        let cloud: Double
        let wind: Double
        let precipitation: Double
        switch kind {
        case .clear: (code, cloud, wind, precipitation) = (0, 8, 7, 0)
        case .cloudy: (code, cloud, wind, precipitation) = (3, 82, 12, 0)
        case .fog: (code, cloud, wind, precipitation) = (45, 55, 5, 0)
        case .rain: (code, cloud, wind, precipitation) = (63, 90, 24, 1.8)
        case .snow: (code, cloud, wind, precipitation) = (73, 70, 12, 0.7)
        case .storm: (code, cloud, wind, precipitation) = (95, 100, 48, 4.7)
        }
        return WeatherSnapshot(temperature: kind == .snow ? -2 : 24, windSpeed: wind,
                               cloudCover: cloud, precipitation: precipitation,
                               code: code, isDay: false)
    }
}

@main
struct RenderPreview {
    static func main() {
        let arguments = CommandLine.arguments
        let width = arguments.count > 2 ? Int(arguments[2])! : 1512
        let height = arguments.count > 3 ? Int(arguments[3])! : 982
        let mode = arguments.count > 8 ? arguments[8] : "actual"
        let reader: () -> BatteryStatus? = {
            switch mode {
            case "charging": return BatteryStatus(percentage: 77, state: .charging)
            case "connected": return BatteryStatus(percentage: 77, state: .connectedNotCharging)
            case "none": return nil
            default: return BatteryStatus.current()
            }
        }
        let renderer = OceanRenderer(batteryReader: reader)
        print("Battery: \(String(describing: reader()))")
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        var settings = OceanSettings.standard
        if arguments.count > 4 { settings.glyphSize = Double(arguments[4])! }
        if arguments.count > 5 { settings.brightness = Double(arguments[5])! }
        if arguments.count > 6 { settings.showClock = arguments[6] == "clock" }
        if arguments.count > 7 { settings.useTwelveHourClock = arguments[7] == "12h" }
        let weather = arguments.count > 9 ? WeatherKind(rawValue: arguments[9]).map(WeatherSnapshot.example) : nil
        if arguments.count > 10, let theme = OceanTheme(rawValue: arguments[10]) {
            settings.theme = theme
        }
        if arguments.count > 11, let atmosphere = OceanAtmosphere(rawValue: arguments[11]) {
            settings.atmosphere = atmosphere
        }
        if arguments.count > 12, let sky = SkyMode(rawValue: arguments[12]) { settings.sky = sky }
        if arguments.count > 13, let position = ClockPosition(rawValue: arguments[13]) { settings.clock.position = position }
        if arguments.count > 14, let style = ClockStyle(rawValue: arguments[14]) { settings.clock.style = style }
        if arguments.count > 15 { settings.clock.date = arguments[15] == "date" }
        if arguments.count > 16 { settings.clock.seconds = arguments[16] != "minutes" }
        if arguments.count > 17, let size = Double(arguments[17]) { settings.clock.size = size }
        if arguments.count > 18, let color = ClockColor(rawValue: arguments[18]) { settings.clock.color = color }
        // Explicit offline fixtures keep all render checks independent of the host date.
        settings.events.automatic = false
        let scene = ProcessInfo.processInfo.environment["OCEAN_PREVIEW_EVENT"].flatMap { id in
            OceanEvent.catalog.first { $0.id == id }
        }
        let offset = Double(ProcessInfo.processInfo.environment["OCEAN_PREVIEW_SECOND"] ?? "9") ?? 9
        let frames = scene == nil ? 60 : 1
        let reference = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let simulated = reference.addingTimeInterval(scene?.art == .sleigh ? -21600 + offset : offset - 5)
        let start = CFAbsoluteTimeGetCurrent()
        for frame in 0..<frames {
            renderer.draw(in: context, bounds: bounds, time: 8 + Double(frame) / 30 * settings.speed, settings: settings,
                          weather: weather, date: scene == nil ? Date() : simulated, previewEvent: scene?.preview(at: offset))
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        print(String(format: "Rendered %d frames at %dx%d: %.1f FPS (offscreen)", frames, width, height, Double(frames) / elapsed))
        let image = context.makeImage()!
        let url = URL(fileURLWithPath: arguments[1])
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
    }
}
