import AppKit
import CoreText
import QuartzCore
import IOKit.ps

struct OceanSettings: Equatable, Codable {
    var speed: Double = 0.72
    var glyphSize: Double = 1.0
    var brightness: Double = 1.0
    var showClock: Bool = false
    var useTwelveHourClock: Bool = false
    var showBattery: Bool = true

    // Older settings records do not have the clock format or battery fields.
    private enum CodingKeys: String, CodingKey {
        case speed, glyphSize, brightness, showClock, useTwelveHourClock, showBattery
    }

    init(speed: Double = 0.72, glyphSize: Double = 1.0, brightness: Double = 1.0,
         showClock: Bool = false, useTwelveHourClock: Bool = false, showBattery: Bool = true) {
        self.speed = speed
        self.glyphSize = glyphSize
        self.brightness = brightness
        self.showClock = showClock
        self.useTwelveHourClock = useTwelveHourClock
        self.showBattery = showBattery
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speed: try container.decodeIfPresent(Double.self, forKey: .speed) ?? 0.72,
            glyphSize: try container.decodeIfPresent(Double.self, forKey: .glyphSize) ?? 1.0,
            brightness: try container.decodeIfPresent(Double.self, forKey: .brightness) ?? 1.0,
            showClock: try container.decodeIfPresent(Bool.self, forKey: .showClock) ?? false,
            useTwelveHourClock: try container.decodeIfPresent(Bool.self, forKey: .useTwelveHourClock) ?? false,
            showBattery: try container.decodeIfPresent(Bool.self, forKey: .showBattery) ?? true
        )
    }

    static let standard = OceanSettings()

    static let speedRange = 0.25...1.65
    static let glyphSizeRange = 0.68...1.65
    static let brightnessRange = 0.4...1.35

    func validated() -> OceanSettings {
        func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            guard value.isFinite else { return fallback }
            return min(max(value, range.lowerBound), range.upperBound)
        }
        return OceanSettings(
            speed: clamp(speed, Self.speedRange, Self.standard.speed),
            glyphSize: clamp(glyphSize, Self.glyphSizeRange, Self.standard.glyphSize),
            brightness: clamp(brightness, Self.brightnessRange, Self.standard.brightness),
            showClock: showClock,
            useTwelveHourClock: useTwelveHourClock,
            showBattery: showBattery
        )
    }
}

struct BatteryStatus: Equatable {
    enum State: Equatable {
        case charging
        case connectedNotCharging
        case onBattery

        var label: String {
            switch self {
            case .charging: return "Charging"
            case .connectedNotCharging: return "Not charging"
            case .onBattery: return "On battery"
            }
        }
    }

    let percentage: Int
    let state: State

    static func current() -> BatteryStatus? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  description[kIOPSIsPresentKey] as? Bool != false,
                  let current = description[kIOPSCurrentCapacityKey] as? NSNumber,
                  let maximum = description[kIOPSMaxCapacityKey] as? NSNumber,
                  maximum.doubleValue > 0,
                  let charging = description[kIOPSIsChargingKey] as? Bool else { continue }
            let percentage = Int((100 * current.doubleValue / maximum.doubleValue).rounded())
            let connected = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return BatteryStatus(
                percentage: min(100, max(0, percentage)),
                state: charging ? .charging : (connected ? .connectedNotCharging : .onBattery)
            )
        }
        return nil
    }
}

/// A perspective projection of a continuous height field. Each visible character
/// describes one sample of the water's surface, including its normal and lighting.
final class OceanRenderer {
    private struct Wave {
        let amplitude: Double
        let kx: Double
        let kz: Double
        let frequency: Double
        let phase: Double
    }

    private struct Surface {
        let height: Double
        let dx: Double
        let dz: Double
    }

    private struct Cell {
        var glyph: Int = 0
        var shade: Int = 0
        var y: Double = 0
    }

    private struct GlyphBatch {
        var glyphs: [CGGlyph] = []
        var positions: [CGPoint] = []
    }

    private let waves: [Wave] = [
        Wave(amplitude: 0.66, kx: 0.29, kz: 0.67, frequency: 0.62, phase: 0.4),
        Wave(amplitude: 0.36, kx: -0.50, kz: 0.94, frequency: 0.78, phase: 1.8),
        Wave(amplitude: 0.19, kx: 0.73, kz: 1.42, frequency: 1.07, phase: 2.9),
        Wave(amplitude: 0.085, kx: -1.83, kz: 2.35, frequency: 1.32, phase: 0.7),
        Wave(amplitude: 0.045, kx: 2.8, kz: 3.9, frequency: 1.63, phase: 4.0)
    ]

    private let characters = Array(" .,:;~-+=*#%@".utf16)
    private let colorCount = 48
    private let paletteStops: [(Double, Double, Double, Double)] = [
        (0.00, 0.008, 0.025, 0.061),
        (0.18, 0.025, 0.110, 0.290),
        (0.36, 0.045, 0.255, 0.520),
        (0.58, 0.075, 0.500, 0.680),
        (0.78, 0.250, 0.760, 0.820),
        (0.92, 0.570, 0.865, 0.880),
        (1.00, 0.875, 0.963, 0.990)
    ]

    private var lastFontSize: CGFloat = 0
    private var font: CTFont?
    private var glyphs: [CGGlyph] = []
    private var cellWidth: CGFloat = 0
    private var ascent: CGFloat = 0
    private var descent: CGFloat = 0
    private var batches: [GlyphBatch] = []
    private var cells: [Cell] = []
    private var colors: [CGColor] = []
    private var lastBrightness: Double = -1
    private let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
    private let batteryReader: () -> BatteryStatus?
    private var battery: BatteryStatus?
    private var lastBatteryRead: CFTimeInterval = -.infinity
    private var clockSecond: TimeInterval = -.infinity
    private var lastClockFormat = false
    private var cachedClock = ""

    init(batteryReader: @escaping () -> BatteryStatus? = BatteryStatus.current) {
        self.batteryReader = batteryReader
        batches = Array(repeating: GlyphBatch(), count: colorCount)
    }

    private func prepareFont(size: CGFloat) {
        guard font == nil || abs(size - lastFontSize) > 0.01 else { return }
        lastFontSize = size
        let mono = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        font = mono
        glyphs = Array(repeating: 0, count: characters.count)
        _ = CTFontGetGlyphsForCharacters(mono, characters, &glyphs, characters.count)
        var advance = CGSize.zero
        var testGlyph = glyphs[8]
        CTFontGetAdvancesForGlyphs(mono, .horizontal, &testGlyph, &advance, 1)
        cellWidth = max(1, advance.width)
        ascent = CTFontGetAscent(mono)
        descent = CTFontGetDescent(mono)
    }

    private func prepareColors(brightness: Double) {
        guard colors.isEmpty || abs(brightness - lastBrightness) > 0.001 else { return }
        lastBrightness = brightness
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        colors = (0..<colorCount).map { index in
            let t = Double(index) / Double(colorCount - 1)
            var a = paletteStops[0]
            var b = paletteStops[1]
            for i in 1..<paletteStops.count {
                a = paletteStops[i - 1]
                b = paletteStops[i]
                if t <= b.0 { break }
            }
            let mix = (t - a.0) / (b.0 - a.0)
            let red = min(1, (a.1 + (b.1 - a.1) * mix) * brightness)
            let green = min(1, (a.2 + (b.2 - a.2) * mix) * brightness)
            let blue = min(1, (a.3 + (b.3 - a.3) * mix) * brightness)
            return CGColor(colorSpace: space, components: [red, green, blue, 1])!
        }
    }

    @inline(__always)
    private func surface(x: Double, z: Double, phases: [Double]) -> Surface {
        var height = 0.0
        var dx = 0.0
        var dz = 0.0
        for i in waves.indices {
            let wave = waves[i]
            let angle = wave.kx * x + wave.kz * z + phases[i]
            height += wave.amplitude * sin(angle)
            let derivative = wave.amplitude * cos(angle)
            dx += derivative * wave.kx
            dz += derivative * wave.kz
        }
        return Surface(height: height, dx: dx, dz: dz)
    }

    @inline(__always)
    private func sampleCell(_ sample: Surface, x: Double, z: Double, cameraHeight: Double) -> Cell {
        let length = sqrt(1 + sample.dx * sample.dx + sample.dz * sample.dz)
        let nx = -sample.dx / length
        let ny = 1 / length
        let nz = -sample.dz / length

        // Light just above the horizon and to the right of the viewer.
        let diffuse = max(0, nx * 0.36 + ny * 0.37 + nz * -0.856)
        let viewLength = sqrt(x * x + z * z + (cameraHeight - sample.height) * (cameraHeight - sample.height))
        let vx = -x / viewLength
        let vy = (cameraHeight - sample.height) / viewLength
        let vz = -z / viewLength
        let hx = vx + 0.36
        let hy = vy + 0.37
        let hz = vz - 0.856
        let halfLength = sqrt(hx * hx + hy * hy + hz * hz)
        let specular = pow(max(0, (nx * hx + ny * hy + nz * hz) / halfLength), 15)
        let fresnel = pow(1 - max(0, nx * vx + ny * vy + nz * vz), 3)
        let crest = max(0, min(1, (sample.height + 0.15) * 1.13))
        let detail = 0.5 + 0.5 * sin(x * 9.17 + z * 5.73 + sin(z * 1.9) * 2)
        let reach = 1 / (1 + z * 0.014)
        let horizonFade = min(1, max(0.10, (108 - z) / 46))
        let light = 0.13 + diffuse * 0.42 + fresnel * 0.09 + crest * 0.36 + crest * crest * 0.20 + specular * 0.69
        let shade = min(1, max(0, pow(light, 0.78) * (0.79 + detail * 0.20) * (0.64 + 0.36 * reach) * horizonFade))
        let density = min(1, max(0, (shade * 1.03 + detail * 0.22) * (0.76 + reach * 0.24)))
        let glyph = min(characters.count - 1, Int(density * Double(characters.count - 1)))
        return Cell(glyph: glyph, shade: min(colorCount - 1, Int(shade * Double(colorCount - 1))))
    }

    func draw(in context: CGContext, bounds: CGRect, time: Double, settings: OceanSettings) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let settings = settings.validated()
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(bounds)
        context.clip(to: bounds)
        context.translateBy(x: bounds.minX, y: bounds.minY)
        context.textMatrix = .identity
        context.setShouldAntialias(true)

        let width = Double(bounds.width)
        let height = Double(bounds.height)
        // Use the same typography in logical display points on every monitor.
        // Only scale down when the actual view is a small preview.
        let referenceScale = max(0.28, min(1.0, min(width / 1000, height / 650)))
        let fontSize = CGFloat(max(3.6, 11.7 * referenceScale * settings.glyphSize))
        prepareFont(size: fontSize)
        prepareColors(brightness: settings.brightness)
        guard let font else { return }

        let stepX = Double(cellWidth)
        let stepY = Double(fontSize) * 1.19
        let columns = max(1, Int(ceil(width / stepX)))
        let rows = max(1, Int(ceil(height / stepY)))
        let count = columns * rows
        if cells.count != count {
            cells = Array(repeating: Cell(), count: count)
        } else {
            cells.withUnsafeMutableBufferPointer { buffer in
                for i in buffer.indices { buffer[i] = Cell() }
            }
        }

        let horizon = height * 0.73
        let focalLength = height * 0.80
        let cameraHeight = 2.32
        let phases = waves.map { $0.phase - time * $0.frequency }

        // Project a series of rows of world-space water onto the screen.
        // They are evenly spaced for a flat plane, then displaced by the waves.
        // The actual sub-cell Y position preserves the curved shapes of crests.
        for column in 0..<columns {
            let screenX = (Double(column) + 0.5) * stepX
            let rayX = (screenX - width * 0.5) / focalLength
            let firstFlatY = -height * 0.20
            let lastFlatY = horizon - cameraHeight * focalLength / 108
            for flatY in stride(from: firstFlatY, through: lastFlatY, by: stepY * 0.78) {
                let z = cameraHeight * focalLength / (horizon - flatY)
                let x = rayX * z
                let sample = surface(x: x, z: z, phases: phases)
                let screenY = flatY + sample.height * focalLength / z
                let row = Int(floor(screenY / stepY))
                guard row >= 0, row < rows else { continue }
                let index = row * columns + column
                if cells[index].shade == 0 {
                    var cell = sampleCell(sample, x: x, z: z, cameraHeight: cameraHeight)
                    cell.shade = max(1, cell.shade)
                    cell.y = screenY
                    cells[index] = cell
                }
            }
        }

        for i in batches.indices {
            batches[i].glyphs.removeAll(keepingCapacity: true)
            batches[i].positions.removeAll(keepingCapacity: true)
        }

        let baseline = (CGFloat(stepY) - ascent - descent) / 2 + descent
        for row in 0..<rows {
            for column in 0..<columns {
                let cell = cells[row * columns + column]
                guard cell.glyph != 0 && cell.shade != 0 else { continue }
                batches[cell.shade].glyphs.append(glyphs[cell.glyph])
                batches[cell.shade].positions.append(CGPoint(
                    x: Double(column) * stepX,
                    y: cell.y + Double(baseline) - stepY * 0.5
                ))
            }
        }

        for i in batches.indices where !batches[i].glyphs.isEmpty {
            context.setFillColor(colors[i])
            CTFontDrawGlyphs(font, batches[i].glyphs, batches[i].positions, batches[i].glyphs.count, context)
        }

        drawStatus(in: context, width: width, height: height, settings: settings)
    }

    private func drawStatus(in context: CGContext, width: Double, height: Double, settings: OceanSettings) {
        if settings.showBattery {
            let now = CACurrentMediaTime()
            if now - lastBatteryRead >= 2 {
                battery = batteryReader()
                lastBatteryRead = now
            }
        } else {
            battery = nil
            lastBatteryRead = -.infinity
        }

        let size = max(10, min(48, min(width * 0.041, height * 0.065)))
        let hasBattery = battery != nil && settings.showBattery

        if settings.showClock {
            let now = Date()
            let second = floor(now.timeIntervalSince1970)
            if second != clockSecond || lastClockFormat != settings.useTwelveHourClock {
                clockFormatter.dateFormat = settings.useTwelveHourClock ? "hh:mm:ss a" : "HH:mm:ss"
                cachedClock = clockFormatter.string(from: now)
                clockSecond = second
                lastClockFormat = settings.useTwelveHourClock
            }
            let color = statusColor(0.48, 0.79, 0.87, brightness: settings.brightness)
            let line = makeLine(cachedClock, size: size, color: color)
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            drawLine(line, in: context, x: (width - lineWidth) / 2,
                     centerY: height * (hasBattery ? 0.894 : 0.865))
        }

        if let battery, hasBattery {
            drawBattery(battery, in: context, width: width,
                        centerY: height * (settings.showClock ? 0.827 : 0.865),
                        size: max(4.5, min(15, size * 0.32)), brightness: settings.brightness)
        }
    }

    private func statusColor(_ red: Double, _ green: Double, _ blue: Double, brightness: Double) -> CGColor {
        CGColor(red: min(1, red * brightness), green: min(1, green * brightness),
                blue: min(1, blue * brightness), alpha: 1)
    }

    private func makeLine(_ text: String, size: Double, color: CGColor) -> CTLine {
        let font = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        return CTLineCreateWithAttributedString(attributed)
    }

    private func drawLine(_ line: CTLine, in context: CGContext, x: Double, centerY: Double) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        context.textPosition = CGPoint(x: x, y: centerY - (ascent - descent) / 2)
        CTLineDraw(line, context)
    }

    private func drawBattery(_ battery: BatteryStatus, in context: CGContext, width: Double,
                             centerY: Double, size: Double, brightness: Double) {
        let charging = battery.state == .charging
        let color = charging
            ? statusColor(0.41, 0.88, 0.77, brightness: brightness)
            : statusColor(0.38, 0.67, 0.76, brightness: brightness)
        let text = makeLine("\(battery.percentage)%  ·  \(battery.state.label)", size: size, color: color)
        let textWidth = CTLineGetTypographicBounds(text, nil, nil, nil)
        let bodyWidth = size * 2.7
        let bodyHeight = size * 0.94
        let terminalWidth = size * 0.19
        let gap = size * 0.68
        let totalWidth = bodyWidth + terminalWidth + gap + textWidth
        let start = (width - totalWidth) / 2
        let body = CGRect(x: start, y: centerY - bodyHeight / 2, width: bodyWidth, height: bodyHeight)
        let radius = size * 0.15
        let border = max(0.6, size * 0.085)

        context.saveGState()
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(border)
        context.addPath(CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.strokePath()

        let terminal = CGRect(x: body.maxX + border * 0.5, y: centerY - bodyHeight * 0.23,
                              width: terminalWidth - border * 0.5, height: bodyHeight * 0.46)
        context.addPath(CGPath(roundedRect: terminal, cornerWidth: radius * 0.4, cornerHeight: radius * 0.4, transform: nil))
        context.fillPath()

        let inset = max(1, size * 0.145)
        let inner = body.insetBy(dx: inset, dy: inset)
        let fillWidth = inner.width * Double(battery.percentage) / 100
        if fillWidth > 0 {
            let filled = CGRect(x: inner.minX, y: inner.minY, width: fillWidth, height: inner.height)
            context.setFillColor(color.copy(alpha: charging ? 0.55 : 0.78) ?? color)
            context.addPath(CGPath(roundedRect: filled, cornerWidth: min(1, fillWidth / 2), cornerHeight: 1, transform: nil))
            context.fillPath()
        }

        if charging {
            // A lightning bolt remains visible against any fill level.
            let x = body.midX
            let h = bodyHeight * 0.72
            let bolt = CGMutablePath()
            bolt.move(to: CGPoint(x: x + h * 0.1, y: centerY + h / 2))
            bolt.addLine(to: CGPoint(x: x - h * 0.28, y: centerY - h * 0.04))
            bolt.addLine(to: CGPoint(x: x - h * 0.01, y: centerY - h * 0.04))
            bolt.addLine(to: CGPoint(x: x - h * 0.1, y: centerY - h / 2))
            bolt.addLine(to: CGPoint(x: x + h * 0.28, y: centerY + h * 0.04))
            bolt.addLine(to: CGPoint(x: x + h * 0.01, y: centerY + h * 0.04))
            bolt.closeSubpath()
            context.setFillColor(statusColor(0.88, 1, 0.96, brightness: brightness))
            context.addPath(bolt)
            context.fillPath()
        }
        context.restoreGState()

        drawLine(text, in: context, x: start + bodyWidth + terminalWidth + gap, centerY: centerY)
    }
}
