import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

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
        let start = CFAbsoluteTimeGetCurrent()
        for frame in 0..<60 {
            renderer.draw(in: context, bounds: bounds, time: 8 + Double(frame) / 30 * settings.speed, settings: settings)
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        print("Rendered 60 frames at \(width)x\(height): \(String(format: "%.1f", 60 / elapsed)) FPS (offscreen)")
        let image = context.makeImage()!
        let url = URL(fileURLWithPath: arguments[1])
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
    }
}
