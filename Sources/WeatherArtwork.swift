import AppKit
import CoreText

struct RainSurface {
    let y: Double
    let tilt: Double
    let crest: Double
    var visible: Bool { y >= crest }
}

typealias WaterProbe = (_ x: Double, _ flatY: Double, _ time: Double, _ atImpact: Bool) -> RainSurface

extension WeatherKind {
    var cloudDensity: Double {
        switch self {
        case .cloudy: return 0.75
        case .storm: return 1
        case .rain: return 0.85
        case .snow: return 0.62
        default: return 0
        }
    }
}

/// Sparse, deterministic ASCII layers. Every display samples the same normalized scene.
final class WeatherArtwork {
    private let alphabet = Array(" .,:~-=+*/\\|".utf16)
    private var font: CTFont?
    private var fontSize = 0.0
    private var glyphs: [CGGlyph] = []
    private var positions: [[CGPoint]] = Array(repeating: [], count: 5)
    private var marks: [[CGGlyph]] = Array(repeating: [], count: 5)
    private var statusCenter = 0.5
    private var statusHalfWidth = 0.13

    private struct Star {
        let x, y, threshold, luminosity, phase: Double
    }
    private lazy var stars: [Star] = (0..<180).map { i in
        Star(x: 0.025 + noise(i * 13 + 71) * 0.95, y: 0.765 + noise(i * 17 + 12) * 0.215,
             threshold: noise(i * 29 + 17), luminosity: noise(i * 39), phase: Double(i) * 1.61)
    }
    private lazy var clearStars: [Star] = (0..<130).map { i in
        Star(x: noise(i * 13 + 71), y: 0.78 + noise(i * 17 + 12) * 0.20,
             threshold: noise(i * 29 + 17), luminosity: noise(i * 39), phase: Double(i))
    }
    private struct CelestialMark {
        let dx, dy: Double
        let glyph, tone: Int
    }
    private var discs: [Bool: (radius: Double, spacing: Double, cells: [CelestialMark])] = [:]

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
        if statusHalfWidth < 0 || y < 0.76 || y > 0.98 { return 1 }
        return min(1, max(0, (abs(x - statusCenter) - statusHalfWidth) / 0.12))
    }

    func draw(in context: CGContext, width: Double, height: Double, time: Double,
              weather: WeatherSnapshot, brightness: Double, theme: OceanTheme,
              cloudDensity: Double? = nil, rainAmount: Double = 1, cloudOffset: Double = 0,
              statusCenter: Double = 0.5, statusHalfWidth: Double = 0.13,
              dynamicSky: Bool = false, water: WaterProbe) {
        self.statusCenter = statusCenter
        self.statusHalfWidth = statusHalfWidth
        let scale = min(1, max(0.32, min(width / 1000, height / 650)))
        prepare(size: 10.8 * scale)

        if let cloudDensity {
            drawClouds(width: width, height: height, density: cloudDensity, offset: cloudOffset)
        } else {
            switch weather.kind {
            case .clear:
                if !dynamicSky { drawClear(width: width, height: height, time: time, isDay: weather.isDay) }
            case .cloudy: break
            case .fog:
                drawMist(width: width, height: height, time: time)
            case .rain, .storm:
                drawPrecipitation(width: width, height: height, time: time, snow: false,
                                  density: rainAmount * min(1, 0.42 + weather.precipitation * 0.11),
                                  wind: weather.crosswind, water: water)
            case .snow:
                drawPrecipitation(width: width, height: height, time: time, snow: true,
                                  density: 0.68, wind: weather.windSpeed, water: water)
            }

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

    /// ASCII celestial light is independent of the weather overlay and retains a black sky.
    func drawSky(in context: CGContext, width: Double, height: Double, time: Double,
                 lighting: SkyLighting, cloudCover: Double, brightness: Double, theme: OceanTheme,
                 statusCenter: Double, statusHalfWidth: Double, solarX: Double, cloudOffset: Double) {
        self.statusCenter = statusCenter
        self.statusHalfWidth = statusHalfWidth
        let scale = min(1, max(0.32, min(width / 1000, height / 650)))
        prepare(size: 10.8 * scale)
        let visibility = lighting.visibility(cloudCover: cloudCover)
        let night = lighting.moonOpacity * visibility
        let warm = lighting.twilight * visibility

        if night > 0.04 {
            for star in stars {
                let x = star.x, y = star.y
                guard star.threshold < night * statusFade(x: x, y: y) * 0.78 else { continue }
                let bright = star.luminosity * (0.66 + 0.34 * sin(time * 0.17 + star.phase))
                add(bright > 0.83 ? 8 : 1, x * width, y * height, tone: bright > 0.70 ? 3 : (bright > 0.35 ? 2 : 1))
            }
        }
        flushSky(in: context, theme: theme, brightness: brightness * max(0.15, night))

        let moonOpacity = lighting.moonlight * visibility * Self.moonTransmission(x: lighting.moonX, y: lighting.moonY, time: time, cover: cloudCover, offset: cloudOffset)
        if moonOpacity > 0.04 {
            prepare(size: 10.8 * scale)
            drawCelestial(width: width, height: height, x: lighting.moonX, y: lighting.moonY,
                          sun: false, radiusScale: 0.043)
            flushSky(in: context, theme: theme, brightness: brightness * moonOpacity, source: SkyLighting.silver)
        }
        prepare(size: 10.8 * scale)
        let solarOpacity = lighting.sunOpacity * visibility
        if solarOpacity > 0.04 {
            drawCelestial(width: width, height: height, x: solarX, y: lighting.sunY,
                          sun: true, radiusScale: 0.047)
        }
        // A low, broken veil of light links the solar disc with the far waves.
        if warm > 0.04 {
            let columns = max(30, min(240, Int(width / (fontSize * 0.64))))
            for row in 0..<9 {
                let y = SkyLighting.horizon + 0.010 + Double(row) * 0.010
                for column in 0..<columns {
                    let x = (Double(column) + 0.5) / Double(columns)
                    let distance = (x - solarX) * width / (height * 0.36)
                    let glow = exp(-distance * distance) * (1 - Double(row) / 9)
                    let strand = 0.5 + 0.5 * sin(x * 45 + Double(row) * 1.2 + time * 0.035)
                    let intensity = glow * (0.36 + 0.64 * strand) * warm * statusFade(x: x, y: y)
                    let seed = column * 319 + row * 59
                    if noise(seed) < intensity * 0.88 {
                        add(intensity > 0.54 ? 5 : (intensity > 0.25 ? 2 : 1), x * width, y * height,
                            tone: intensity > 0.60 ? 2 : (intensity > 0.35 ? 1 : 0))
                    }
                }
            }
        }
        flushSky(in: context, theme: theme, brightness: brightness * max(solarOpacity, warm), source: lighting.sunlight)
    }

    private func drawCelestial(width: Double, height: Double, x: Double, y: Double,
                               sun: Bool, radiusScale: Double) {
        let radius = min(height * radiusScale, width * radiusScale)
        let spacing = max(2.3, fontSize * 0.65)
        let cx = x * width - fontSize * 0.30
        let cy = y * height - fontSize * 0.32
        if discs[sun]?.radius != radius || discs[sun]?.spacing != spacing {
            var cells: [CelestialMark] = []
            let extent = spacing * ceil(radius * (sun ? 3.3 : 2.2) / spacing)
            for dy in stride(from: -extent, through: extent, by: spacing) {
                for dx in stride(from: -extent, through: extent, by: spacing) {
                    let distance = hypot(dx, dy) / max(1, radius)
                    if distance > 1 {
                        let halo = exp(-(distance - 1) * (sun ? 1.8 : 3.2))
                        let seed = Int((dx + extent) / spacing) * 31 + Int((dy + extent) / spacing) * 151
                        if noise(seed) < halo * 0.74 {
                            cells.append(CelestialMark(dx: dx, dy: dy, glyph: halo > 0.75 ? 2 : 1,
                                                       tone: halo > 0.60 ? 1 : 0))
                        }
                    } else if sun {
                        let edge = distance > 0.84
                        let band = sin(dy / spacing * 1.15 + dx / spacing * 0.19) > 0
                        cells.append(CelestialMark(dx: dx, dy: dy, glyph: edge ? 2 : (band ? 7 : 6),
                                                   tone: edge ? 2 : (distance > 0.70 ? 3 : 4)))
                    } else if hypot(dx - radius * 0.48, dy) > radius * 0.91 {
                        let edge = distance > 0.82
                        cells.append(CelestialMark(dx: dx, dy: dy, glyph: edge ? 2 : 7, tone: edge ? 2 : 4))
                    }
                }
            }
            discs[sun] = (radius, spacing, cells)
        }
        guard let disc = discs[sun] else { return }
        for cell in disc.cells {
            let px = cx + cell.dx, py = cy + cell.dy
            let fade = sun ? statusFade(x: px / width, y: py / height) : 1
            guard fade > 0.05 else { continue }
            add(cell.glyph, px, py, tone: Int((Double(cell.tone) * fade).rounded()))
        }
    }

    private func flushSky(in context: CGContext, theme: OceanTheme, brightness: Double, source: OceanRGB? = nil) {
        guard let font else { return }
        for i in marks.indices where !marks[i].isEmpty {
            let color: CGColor
            if let source, theme != .monochrome {
                let level = [0.15, 0.33, 0.59, 0.84, 1.0][i]
                let tint = source + (OceanRGB(repeating: 1) - source) * (i == 4 ? 0.45 : 0)
                let rgb = tint * (level * brightness)
                color = CGColor(srgbRed: min(1, rgb.x), green: min(1, rgb.y), blue: min(1, rgb.z), alpha: 1)
            } else {
                color = theme.shade([0.18, 0.37, 0.55, 0.76, 0.96][i], brightness: brightness)
            }
            context.setFillColor(color)
            CTFontDrawGlyphs(font, marks[i], positions[i], marks[i].count, context)
        }
    }

    private func drawClear(width: Double, height: Double, time: Double, isDay: Bool) {
        // A quiet upper sky, with a small crescent and sparse points outside the clock.
        if !isDay {
            for star in clearStars {
                guard star.threshold < statusFade(x: star.x, y: star.y) else { continue }
                let twinkle = 0.5 + 0.5 * sin(time * 0.17 + star.phase)
                add(noise(Int(star.phase) * 11) > 0.94 ? 8 : 1, star.x * width, star.y * height,
                    tone: twinkle > 0.85 ? 3 : 1 + Int(star.luminosity * 1.99))
            }
        }
        let radius = min(height * 0.044, width * 0.040)
        let spacing = max(3, fontSize * 0.65)
        let centerX = width * (statusCenter > 0.65 ? 0.16 : 0.84)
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

    private static let lobes: [(Double, Double, Double, Double)] = [
            (0.07, 0.912, 0.13, 0.033), (0.15, 0.947, 0.085, 0.035),
            (0.23, 0.928, 0.12, 0.041), (0.32, 0.891, 0.10, 0.025),
            (0.76, 0.909, 0.10, 0.026), (0.84, 0.944, 0.10, 0.037),
            (0.94, 0.915, 0.15, 0.038), (1.02, 0.878, 0.09, 0.024)
        ]

    private static func profile(x: Double, offset: Double) -> SIMD8<Double> {
        var result = SIMD8<Double>.zero
        for (i, lobe) in lobes.enumerated() {
            let distance = x - lobe.0 - offset
            let dx = (distance - distance.rounded()) / lobe.2
            result[i] = exp(-1.6 * dx * dx)
        }
        return result
    }

    private static func verticalProfile(y: Double) -> SIMD8<Double> {
        var result = SIMD8<Double>.zero
        for (i, lobe) in lobes.enumerated() {
            let dy = (y - lobe.1) / lobe.3
            result[i] = exp(-1.6 * dy * dy)
        }
        return result
    }

    static func moonTransmission(x: Double, y: Double, time: Double, cover: Double, offset: Double? = nil) -> Double {
        let mass = (profile(x: x, offset: offset ?? (0.072 * sin(time * 0.12))) * verticalProfile(y: y)).sum()
        return 1 - min(1, cover / 80) * min(0.88, mass * 0.82)
    }

    private func drawClouds(width: Double, height: Double, density: Double, offset: Double) {
        let columns = max(32, min(235, Int(width / (fontSize * 0.64))))
        let rows = max(14, Int(height * 0.24 / (fontSize * 0.74)))
        // The Gaussian is separable. Reuse each horizontal profile across all rows.
        let profiles = (0..<columns).map { column in
            Self.profile(x: Double(column) / Double(columns), offset: offset)
        }
        // Factor the two travelling texture waves into per-column and per-row terms.
        let texturePhases = (0..<columns).map { column in
            let x = Double(column) / Double(columns) - offset
            return SIMD4<Double>(sin(x * 91), cos(x * 91), sin(x * 48), cos(x * 48))
        }
        for row in 0..<rows {
            let y = 0.758 + 0.24 * Double(row) / Double(rows)
            let vertical = Self.verticalProfile(y: y)
            let verticalTexture = SIMD4<Double>(0.14 * cos(y * 73), 0.14 * sin(y * 73),
                                                0.16 * cos(y * 164), -0.16 * sin(y * 164))
            let altitude = max(0, min(1, (0.97 - y) / 0.035))
            if altitude == 0 { continue }
            for column in 0..<columns {
                let x = Double(column) / Double(columns)
                let mass = (profiles[column] * vertical).sum()
                // Even the brightest possible texture cannot show through below this bound.
                guard mass * 1.30 * density * altitude > 0.15 else { continue }
                let seed = column * 313 + row * 127 + 81
                let texture = 0.84 + (texturePhases[column] * verticalTexture).sum() + 0.16 * noise(seed)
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
                                   snow: Bool, density: Double, wind: Double, water: WaterProbe) {
        let count = Int(min(650, max(95, width / 2.6)) * density)
        let drift = min(0.17, 0.02 + wind * 0.0016)
        for i in 0..<count {
            let depth = noise(i * 17 + 18)
            if !snow {
                let flatY = (0.06 + noise(i * 53 + 37) * 0.60) * height
                let rate = 0.26 + depth * 0.34
                let slope = Self.rainSlope(wind: wind, depth: depth)
                let cycle = time * rate + noise(i * 31 + 27)
                let travel = wrap(cycle) * height
                let seed = i * 47 &+ Int(floor(cycle)) &* 7919
                let target = noise(seed &+ 9) * width
                let y = height - travel
                let x = target - (y - flatY) * slope
                // The maximum displacement is bounded by the sum of the wave amplitudes.
                let excursion = (height * SkyLighting.horizon - flatY) * 0.98
                if y <= flatY + excursion {
                    let lifetime = 0.27 + 0.34 * depth
                    let speed = rate * height
                    guard y > flatY - excursion - lifetime * speed else { continue }
                    let surface = water(x, flatY, time, false)
                    if y <= surface.y {
                        // Recover the crossing from the trajectory, independently of frame rate.
                        var low = 0.0
                        var high = min(travel, flatY + excursion - y)
                        for _ in 0..<10 {
                            let back = (low + high) * 0.5
                            let past = water(x - slope * back, flatY, time - back / speed, false)
                            if y + back > past.y { high = back } else { low = back }
                        }
                        let age = high / speed
                        guard age < lifetime else { continue }
                        let hitX = x - slope * high
                        let hit = water(hitX, flatY, time - age, true)
                        guard hit.visible, hit.y >= 0, hit.y < height,
                              hitX >= 0, hitX < width else { continue }
                        drawImpact(x: hitX, flatY: flatY, age: age, lifetime: lifetime, time: time,
                                   slope: slope, tilt: hit.tilt, depth: depth, seed: seed,
                                   width: width, height: height, water: water)
                        continue
                    }
                    guard y >= surface.crest else { continue }
                }
                guard x >= 0, x < width, noise(i * 19 + 8) < statusFade(x: x / width, y: y / height) else { continue }
                let mark = abs(slope) < 0.2 ? 11 : (slope > 0 ? 10 : 9)
                add(depth > 0.35 ? mark : 1, x, y, tone: depth > 0.9 ? 3 : (depth > 0.5 ? 2 : 1))
                if depth > 0.78 {
                    let trail = fontSize * 0.85
                    add(mark, x - trail * slope, y + trail, tone: 1)
                }
                continue
            }
            let rate = 0.027 * (0.65 + depth * 0.9)
            let y = wrap(noise(i * 31 + 27) - time * rate)
            let x = wrap(noise(i * 47 + 9) + time * drift * rate / 0.027 * 0.35)
            guard noise(i * 19 + 8) < statusFade(x: x, y: y) else { continue }
            let mark = depth > 0.73 ? 8 : (depth > 0.35 ? 2 : 1)
            add(mark, x * width, y * height, tone: depth > 0.9 ? 3 : (depth > 0.5 ? 2 : 1))
        }
    }

    private func drawImpact(x: Double, flatY: Double, age: Double, lifetime: Double, time: Double,
                            slope: Double, tilt: Double, depth: Double, seed: Int,
                            width: Double, height: Double, water: WaterProbe) {
        let center = water(x, flatY, time, false)
        guard center.visible, center.y >= 0, center.y < height else { return }
        let progress = age / lifetime
        let perspective = 1 - flatY / (height * SkyLighting.horizon)
        let impulse = min(1, max(-1, slope - tilt))
        let size = (0.45 + depth) * (0.26 + perspective) * (0.8 + 0.4 * noise(seed))
        let radius = fontSize * size * (0.24 + 1.65 * sqrt(progress))
        let tone = progress < 0.24 && size > 0.65 ? 2 : (progress < 0.55 ? 1 : 0)
        // A brief downwind splash followed by a foreshortened ring on the moving surface.
        if progress < 0.32 && size > 0.6 {
            let lift = fontSize * size * sin(.pi * progress / 0.32)
            let splashX = x + impulse * lift
            let splash = water(splashX, flatY, time, false)
            if splash.visible && center.y + lift > splash.y {
                add(3, splashX, center.y + lift, tone: tone)
            }
        }
        let count = min(12, max(2, Int(size * 7)))
        for k in 0..<count {
            guard noise(seed &+ k &+ 81) > progress * progress else { continue }
            let angle = Double(k) * 2 * .pi / Double(count) + noise(seed &+ 23) * .pi
            let dx = radius * (cos(angle) + impulse * 0.38 * (1 - progress))
            let row = flatY + radius * (0.09 + perspective * 0.27) * sin(angle)
            let point = water(x + dx, row, time, false)
            guard point.visible, point.y >= 0, point.y < height else { continue }
            add(abs(cos(angle)) > 0.78 ? 2 : 4, x + dx, point.y, tone: tone)
        }
    }

    static func rainSlope(wind: Double, depth: Double) -> Double {
        // Horizontal points travelled per point fallen, independent of aspect ratio.
        min(0.88, max(-0.88, wind / (39 + 18 * depth)))
    }
}
