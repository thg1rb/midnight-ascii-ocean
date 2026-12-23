import AppKit
import CoreText

/// Sparse, deterministic ASCII layers. Every display samples the same normalized scene.
final class WeatherArtwork {
    private let alphabet = Array(" .,:~-=+*/\\|".utf16)
    private var font: CTFont?
    private var fontSize = 0.0
    private var glyphs: [CGGlyph] = []
    private var positions: [[CGPoint]] = Array(repeating: [], count: 5)
    private var marks: [[CGGlyph]] = Array(repeating: [], count: 5)

    private func noise(_ seed: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: seed) &+ 0x9e3779b97f4a7c15
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return Double((value ^ (value >> 31)) & 0xffff) / 65535
    }

    private func wrap(_ value: Double) -> Double { value - floor(value) }

    private func prepare(size: Double) {
        if font == nil || abs(size - fontSize) > 0.01 {
            fontSize = size
            let font = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
            self.font = font
            glyphs = Array(repeating: 0, count: alphabet.count)
            _ = CTFontGetGlyphsForCharacters(font, alphabet, &glyphs, alphabet.count)
        }
        for index in positions.indices {
            positions[index].removeAll(keepingCapacity: true)
            marks[index].removeAll(keepingCapacity: true)
        }
    }

    private func add(_ glyph: Int, _ x: Double, _ y: Double, tone: Int) {
        positions[tone].append(CGPoint(x: x, y: y))
        marks[tone].append(glyphs[glyph])
    }

    private func statusFade(x: Double, y: Double) -> Double {
        if y < 0.76 || y > 0.98 { return 1 }
        return min(1, max(0, (abs(x - 0.5) - 0.13) / 0.15))
    }

    func draw(in context: CGContext, width: Double, height: Double, time: Double,
              weather: WeatherSnapshot, brightness: Double, theme: OceanTheme) {
        let scale = min(1, max(0.32, min(width / 1000, height / 650)))
        prepare(size: 10.8 * scale)

        switch weather.kind {
        case .clear:
            drawClear(width: width, height: height, time: time, isDay: weather.isDay)
        case .cloudy:
            drawClouds(width: width, height: height, time: time, density: 0.75)
        case .fog:
            drawMist(width: width, height: height, time: time)
        case .rain, .storm:
            let storm = weather.kind == .storm
            drawClouds(width: width, height: height, time: time, density: storm ? 1 : 0.85)
            drawPrecipitation(width: width, height: height, time: time, snow: false,
                              density: min(1, 0.42 + weather.precipitation * 0.11),
                              wind: weather.windSpeed)
        case .snow:
            drawClouds(width: width, height: height, time: time, density: 0.62)
            drawPrecipitation(width: width, height: height, time: time, snow: true,
                              density: 0.68, wind: weather.windSpeed)
        }

        guard let font else { return }
        let palette: [(Double, Double, Double)] = [
            (0.045, 0.13, 0.20), (0.075, 0.25, 0.37), (0.14, 0.40, 0.49),
            (0.29, 0.60, 0.67), (0.54, 0.79, 0.85)
        ]
        context.saveGState()
        defer { context.restoreGState() }
        for i in marks.indices where !marks[i].isEmpty {
            let color = palette[i]
            let tint = theme == .midnight
                ? CGColor(srgbRed: min(1, color.0 * brightness), green: min(1, color.1 * brightness),
                          blue: min(1, color.2 * brightness), alpha: 1)
                : theme.shade([0.20, 0.32, 0.46, 0.62, 0.80][i], brightness: brightness)
            context.setFillColor(tint)
            CTFontDrawGlyphs(font, marks[i], positions[i], marks[i].count, context)
        }
    }

    private func drawClear(width: Double, height: Double, time: Double, isDay: Bool) {
        // A quiet upper sky, with a small crescent and sparse points outside the clock.
        if !isDay {
            for i in 0..<130 {
                let x = noise(i * 13 + 71)
                let y = 0.78 + noise(i * 17 + 12) * 0.20
                guard noise(i * 29 + 17) < statusFade(x: x, y: y) else { continue }
                let twinkle = 0.5 + 0.5 * sin(time * 0.17 + Double(i))
                add(noise(i * 11) > 0.94 ? 8 : 1, x * width, y * height,
                    tone: twinkle > 0.85 ? 3 : 1 + Int(noise(i * 39) * 1.99))
            }
        }
        let radius = min(height * 0.044, width * 0.040)
        let spacing = max(3, fontSize * 0.65)
        let centerX = width * 0.84
        let centerY = height * 0.90
        for y in stride(from: -radius, through: radius, by: spacing) {
            for x in stride(from: -radius, through: radius, by: spacing) {
                let distance = hypot(x, y)
                guard distance <= radius else { continue }
                if isDay {
                    guard distance >= radius * 0.77 else { continue }
                } else {
                    let shadow = hypot(x - radius * 0.48, y)
                    guard shadow > radius * 0.91 else { continue }
                }
                add(distance > radius * 0.82 ? 2 : 7, centerX + x, centerY + y,
                    tone: distance > radius * 0.82 ? 2 : 3)
            }
        }
    }

    private func drawClouds(width: Double, height: Double, time: Double, density: Double) {
        let columns = max(32, min(235, Int(width / (fontSize * 0.64))))
        let rows = max(14, Int(height * 0.24 / (fontSize * 0.74)))
        let drift = 0.021 * sin(time * 0.045)
        let lobes: [(Double, Double, Double, Double)] = [
            (0.07, 0.912, 0.13, 0.033), (0.15, 0.947, 0.085, 0.035),
            (0.23, 0.928, 0.12, 0.041), (0.32, 0.891, 0.10, 0.025),
            (0.76, 0.909, 0.10, 0.026), (0.84, 0.944, 0.10, 0.037),
            (0.94, 0.915, 0.15, 0.038), (1.02, 0.878, 0.09, 0.024)
        ]
        for row in 0..<rows {
            let y = 0.758 + 0.24 * Double(row) / Double(rows)
            for column in 0..<columns {
                let x = Double(column) / Double(columns)
                var mass = 0.0
                for (cx, cy, sx, sy) in lobes {
                    let dx = (x - cx - drift) / sx
                    let dy = (y - cy) / sy
                    mass += exp(-1.6 * (dx * dx + dy * dy))
                }
                let seed = column * 313 + row * 127 + 81
                let texture = 0.84 + 0.14 * sin(x * 91 + y * 73)
                    + 0.16 * sin(x * 48 - y * 164) + 0.16 * noise(seed)
                let altitude = max(0, min(1, (0.97 - y) / 0.035))
                let value = min(1, mass * texture * density * altitude * statusFade(x: x, y: y))
                guard value > 0.15, noise(seed + 18) < min(1, value * 1.6) else { continue }
                let mark = value > 0.82 ? 7 : (value > 0.62 ? 6 : (value > 0.39 ? 4 : (value > 0.25 ? 3 : 1)))
                let tone = value > 0.86 ? 3 : (value > 0.51 ? 2 : (value > 0.27 ? 1 : 0))
                add(mark, x * width, y * height, tone: tone)
            }
        }
    }

    private func drawMist(width: Double, height: Double, time: Double) {
        let columns = max(32, min(230, Int(width / (fontSize * 0.65))))
        let rows = max(10, Int(height * 0.13 / (fontSize * 0.67)))
        for row in 0..<rows {
            let y = 0.67 + 0.13 * Double(row) / Double(rows)
            for column in 0..<columns {
                let x = Double(column) / Double(columns)
                let wave = sin(x * 11 + time * 0.12 + Double(row) * 0.27)
                let center = 0.739 + 0.015 * wave
                let secondary = 0.699 + 0.012 * sin(x * 17 - time * 0.09)
                let veil = 0.77 * exp(-pow((y - center) / 0.025, 2))
                    + 0.39 * exp(-pow((y - secondary) / 0.019, 2))
                let seed = row * 239 + column * 97
                let value = min(1, veil * (0.62 + 0.38 * noise(seed)) * statusFade(x: x, y: y))
                guard value > 0.17, noise(seed + 7) < value * 1.17 else { continue }
                let mark = value > 0.62 ? 4 : (value > 0.43 ? 5 : (value > 0.26 ? 2 : 1))
                add(mark, x * width, y * height, tone: value > 0.62 ? 2 : 1)
            }
        }
    }

    private func drawPrecipitation(width: Double, height: Double, time: Double,
                                   snow: Bool, density: Double, wind: Double) {
        let count = Int(min(650, max(95, width / 2.6)) * density)
        let fallRate = snow ? 0.027 : 0.18
        let drift = min(0.17, 0.02 + wind * 0.0016)
        for i in 0..<count {
            let depth = noise(i * 17 + 18)
            let rate = fallRate * (0.65 + depth * 0.9)
            let y = wrap(noise(i * 31 + 27) - time * rate)
            let x = wrap(noise(i * 47 + 9) + time * drift * rate / fallRate * 0.35)
            guard noise(i * 19 + 8) < statusFade(x: x, y: y) else { continue }
            let mark = snow ? (depth > 0.73 ? 8 : (depth > 0.35 ? 2 : 1)) : (depth > 0.35 ? 10 : 1)
            add(mark, x * width, y * height, tone: depth > 0.9 ? 3 : (depth > 0.5 ? 2 : 1))
            if !snow && depth > 0.78 {
                add(10, x * width - fontSize * 0.4, y * height + fontSize * 0.8, tone: 1)
            }
        }
    }
}
