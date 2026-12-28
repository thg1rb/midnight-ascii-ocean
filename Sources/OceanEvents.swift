import AppKit
import CoreText

struct EventPreferences: Codable, Equatable {
    var automatic = true
    // Stable rule IDs let several festivals reuse one animation.
    var disabled: Set<String> = []
    static let legacy = EventPreferences(automatic: false)
}

enum FestivalArt: String {
    case sleigh, fireworks
}

struct FestivalFrame: Equatable {
    let art: FestivalArt
    // Seconds from the scheduled cue. Zero is the first burst at midnight.
    let seconds: Double
    var variation: Int = 0
}

struct OceanEvent {
    let id: String
    let name: String
    let schedule: String
    let description: String
    let month: Int
    let day: Int
    let hour: Int
    let year: Int?
    let duration: Double
    let priority: Int
    let art: FestivalArt
    let cues: [Cue]
    let previewStart: Double

    struct Cue {
        let start: Double
        let end: Double
        let interval: Double
        let length: Double
        let offset: Double

        init(start: Double, end: Double, interval: Double, length: Double, offset: Double = 0) {
            self.start = start
            self.end = end
            self.interval = interval
            self.length = length
            self.offset = offset
        }
    }

    static let christmas = OceanEvent(
        id: "christmas", name: "Christmas", schedule: "Dec 24 & 25 · 18:00–06:00",
        description: "An 18-second sleigh ride every four minutes.",
        month: 12, day: 24, hour: 18, year: nil, duration: 36 * 3600, priority: 10, art: .sleigh,
        cues: [0.0, 86400].map { Cue(start: $0, end: $0 + 43200, interval: 240, length: 18) },
        previewStart: 0)
    static let newYear = OceanEvent(
        id: "new-year", name: "New Year", schedule: "Dec 31, 23:55 – Jan 1, 00:15",
        description: "Fireworks peak at midnight, then gradually subside.",
        month: 1, day: 1, hour: 0, year: nil, duration: 900, priority: 20, art: .fireworks,
        cues: [Cue(start: -300, end: -2, interval: 50, length: 6, offset: -1.45),
               Cue(start: -2, end: 28, interval: 30, length: 30, offset: -2),
               Cue(start: 28, end: 300, interval: 16, length: 7, offset: -1.45),
               Cue(start: 300, end: 900, interval: 40, length: 6, offset: -1.45)],
        previewStart: -5)

    static let catalog = [christmas, newYear]
    static let previewLength = 20.0

    func preview(at elapsed: Double) -> FestivalFrame {
        FestivalFrame(art: art, seconds: previewStart + elapsed)
    }

    func frame(at date: Date, calendar: Calendar) -> FestivalFrame? {
        let localYear = calendar.component(.year, from: date)
        // A cue can start in the preceding year or continue into the following one.
        for anchor in [localYear, localYear + 1, localYear - 1] {
            guard year == nil || year == anchor,
                  let start = calendar.date(from: DateComponents(year: anchor, month: month, day: day, hour: hour)),
                  calendar.component(.month, from: start) == month,
                  calendar.component(.day, from: start) == day else { continue }
            let elapsed = date.timeIntervalSince(start)
            guard elapsed < duration else { continue }
            for cue in cues where elapsed >= cue.start && elapsed < cue.end {
                let phase = (elapsed - cue.start).truncatingRemainder(dividingBy: cue.interval)
                guard phase < cue.length else { continue }
                let cycle = Int((elapsed - cue.start) / cue.interval)
                return FestivalFrame(art: art, seconds: phase + cue.offset, variation: cycle)
            }
        }
        return nil
    }

    static func scheduled(at date: Date, preferences: EventPreferences, timeZone: TimeZone = .autoupdatingCurrent,
                          rules: [OceanEvent] = catalog) -> FestivalFrame? {
        guard preferences.automatic else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var winner: FestivalFrame?
        var priority = Int.min
        for rule in rules where rule.priority > priority && !preferences.disabled.contains(rule.id) {
            if let frame = rule.frame(at: date, calendar: calendar) {
                winner = frame
                priority = rule.priority
            }
        }
        return winner
    }
}

/// Resolve calendar rules once per wall-clock second. Keep only the anchor,
/// so rendering on a second monitor or resuming mid-flight needs no timer or RNG.
struct EventTimeline {
    private var second = -Double.infinity
    private var localZone = ""
    private var options: EventPreferences?
    private var cached: FestivalFrame?

    mutating func frame(at date: Date, preferences: EventPreferences, zone: TimeZone = .current) -> FestivalFrame? {
        guard preferences.automatic else { return nil }
        let stamp = date.timeIntervalSinceReferenceDate
        let whole = floor(stamp)
        if second != whole || localZone != zone.identifier || options != preferences {
            second = whole
            localZone = zone.identifier
            options = preferences
            cached = OceanEvent.scheduled(at: Date(timeIntervalSinceReferenceDate: whole),
                                           preferences: preferences, timeZone: zone)
        }
        guard let cached else { return nil }
        return FestivalFrame(art: cached.art, seconds: cached.seconds + (stamp - whole), variation: cached.variation)
    }
}

/// All event artwork is made of monospaced ASCII glyphs in the ocean's bottom-up space.
final class EventArtwork {
    fileprivate enum Ink: Int, CaseIterable {
        case snow, brass, scarlet, fir, copper, amber, coral, mint, violet, ice, mist, rim, wine, pewter, silver, ember
        var rgb: SIMD3<Double> {
            switch self {
            case .mist: return .init(0.24, 0.51, 0.76)
            case .rim: return .init(0.52, 0.78, 0.96)
            case .wine: return .init(0.61, 0.065, 0.13)
            case .pewter: return .init(0.29, 0.55, 0.68)
            case .silver: return .init(0.70, 0.87, 0.91)
            case .ember: return .init(0.88, 0.29, 0.22)
            case .snow: return .init(0.86, 0.96, 1)
            case .brass: return .init(1, 0.70, 0.28)
            case .scarlet: return .init(1, 0.19, 0.22)
            case .fir: return .init(0.26, 0.91, 0.66)
            case .copper: return .init(0.88, 0.46, 0.22)
            case .amber: return .init(1, 0.73, 0.34)
            case .coral: return .init(1, 0.35, 0.48)
            case .mint: return .init(0.22, 1, 0.83)
            case .violet: return .init(0.76, 0.53, 1)
            case .ice: return .init(0.45, 0.81, 1)
            }
        }
    }

    private struct Batch {
        var glyphs: [CGGlyph] = []
        var points: [CGPoint] = []
    }
    private struct Burst {
        let x, y, age, radius, power: Double
        let ink: Ink
        let seed: Int
    }
    private var bursts: [Burst] = []
    private var sky: [Batch] = []
    private var water: [Batch] = []
    private var palette: [CGColor] = []
    private var font: CGFont?
    private var glyphs = [CGGlyph](repeating: 0, count: 128)
    private var size = 0.0
    private var exposure = -1.0
    private var w = 0.0, h = 0.0
    private let levels = 8
    private var backdrop: [Batch] = []
    private var foreground: [Batch] = []
    private var flightScene = false
    private var statusArea = CGRect.null
    private var reserved = CGRect.zero
    private var flightScale = 1.0

    // Feather only the glyphs behind the HUD. Keep its background and characters
    // identical to a normal night in the area occupied by the original rows.
    private func clearance(_ x: Double, _ y: Double) -> Double {
        guard !statusArea.isNull else { return 1 }
        let edge = max(abs(x - statusArea.midX) - statusArea.width * 0.5,
                       abs(y - statusArea.midY) - statusArea.height * 0.5)
        return ramp((edge - size * 0.85) / max(1, size * 1.25))
    }
    private var moon: CGPoint?
    private var wind = 0.0

    private func random(_ n: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: n) &* 0x9e3779b97f4a7c15
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return Double((x ^ (x >> 31)) & 65535) / 65535
    }

    func prepare(_ scene: FestivalFrame, width: Double, height: Double, brightness: Double,
                 statusCenter: Double, statusHalfWidth: Double, lighting: SkyLighting?, crosswind: Double, statusArea: CGRect = .null) {
        w = width
        h = height
        wind = crosswind
        flightScene = scene.art == .sleigh
        self.statusArea = statusArea
        let scale = min(width / 1000, height / 650)
        let pointSize = max(3.3, min(18, scale * (scene.art == .sleigh ? 6.1 : 8.8)))
        if size != pointSize {
            size = pointSize
            let mono = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
            font = CTFontCopyGraphicsFont(mono, nil)
            let ascii = (0..<128).map { UniChar($0) }
            _ = CTFontGetGlyphsForCharacters(mono, ascii, &glyphs, ascii.count)
        }
        if exposure != brightness {
            exposure = brightness
            palette = Ink.allCases.flatMap { ink in
                (1...levels).map { level in
                    let rgb = ink.rgb * (brightness * Double(level) / Double(levels))
                    return CGColor(srgbRed: min(1, rgb.x), green: min(1, rgb.y), blue: min(1, rgb.z), alpha: 1)
                }
            }
            sky = Array(repeating: Batch(), count: palette.count)
            water = Array(repeating: Batch(), count: palette.count)
            backdrop = Array(repeating: Batch(), count: palette.count)
            foreground = Array(repeating: Batch(), count: palette.count)
        }
        for i in sky.indices {
            sky[i].glyphs.removeAll(keepingCapacity: true)
            sky[i].points.removeAll(keepingCapacity: true)
            water[i].glyphs.removeAll(keepingCapacity: true)
            water[i].points.removeAll(keepingCapacity: true)
            backdrop[i].glyphs.removeAll(keepingCapacity: true)
            backdrop[i].points.removeAll(keepingCapacity: true)
            foreground[i].glyphs.removeAll(keepingCapacity: true)
            foreground[i].points.removeAll(keepingCapacity: true)
        }
        reserved = statusHalfWidth < 0 ? .null :
            CGRect(x: (statusCenter - statusHalfWidth) * w, y: 0.756 * h,
                   width: 2 * statusHalfWidth * w, height: h * 0.23)
        moon = lighting.flatMap { $0.moonlight > 0.04 ? CGPoint(x: $0.moonX * w, y: $0.moonY * h) : nil }
        bursts.removeAll(keepingCapacity: true)
        switch scene.art {
        case .sleigh: sleigh(scene.seconds)
        case .fireworks: fireworks(scene.seconds, variation: scene.variation)
        }
    }

    private func tone(_ ink: Ink, _ light: Double) -> Int {
        ink.rawValue * levels + min(levels - 1, max(0, Int(light * Double(levels) - 0.5)))
    }

    private func mark(_ ascii: UInt8, _ x: Double, _ y: Double, _ ink: Ink, _ light: Double) {
        guard ascii > 32, ascii < 127, light > 0.07, x >= 0, x < w, y >= h * SkyLighting.horizon, y < h else { return }
        let energy = flightScene ? light * clearance(x, y) : light
        guard energy > 0.07 else { return }
        let i = tone(ink, energy)
        sky[i].glyphs.append(glyphs[Int(ascii)])
        let em = flightScene ? size * flightScale : size
        sky[i].points.append(CGPoint(x: x - em * 0.30, y: y - em * 0.32))
    }

    func draw(in context: CGContext, reflections: Bool) {
        guard let font else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFont(font)
        context.setFontSize(size)
        func paint(_ groups: [Batch]) {
            for i in groups.indices where !groups[i].glyphs.isEmpty {
                context.setFillColor(palette[i])
                context.showGlyphs(groups[i].glyphs, at: groups[i].points)
            }
        }
        if reflections {
            paint(water)
        } else {
            if flightScene {
                paint(backdrop)
                context.setFontSize(size * flightScale)
                paint(sky)
                context.setFontSize(size)
                paint(foreground)
            } else {
                paint(sky)
            }
        }
    }

    private func fireworks(_ seconds: Double, variation: Int) {
        let inks: [Ink] = [.amber, .mint, .coral, .ice, .violet]
        let slots = [0.19, 0.79, 0.34, 0.675, 0.11, 0.87, 0.43, 0.58]
        let horizon = h * SkyLighting.horizon
        // The countdown launches early enough to open exactly at 00:00.
        let cues = [0.0, 0.26, 1.04, 1.55, 3.8, 4.5, 6.8, 8.1, 10.9, 12.0, 15.3, 17.0, 20.2, 23.5, 25.0]
        var sites: [(x: Double, radius: Double)] = []
        for (i, cue) in cues.enumerated() {
            let age = seconds - cue
            if age < -1.45 { break }
            // Do not let an older burst expiring move a rocket already in flight.
            let seed = i * 271 + 19 + variation * 101
            let ink = inks[(i + variation) % inks.count]
            let radius = min(w * 0.14, h * (i < 2 ? 0.116 : 0.07 + random(seed) * 0.043))
            let y = h * (i < 2 ? 0.872 : 0.837 + random(seed + 1) * 0.065)
            // Choose a launch site in open sky. Alternate positions preserve timing
            // on displays that reserve different parts of the sky for status text.
            let candidates = slots.indices.map { slots[($0 + i + variation) % slots.count] * w }
            let x = candidates.max { a, b in
                func score(_ px: Double) -> Double {
                    let gap = reserved.isNull ? w : abs(px - reserved.midX) - reserved.width / 2
                    let lunar = moon.map { hypot(px - $0.x, y - $0.y) - h * 0.05 } ?? w
                    let other = sites.map { abs($0.x - px) - 0.72 * $0.radius }.min() ?? w
                    return min(px, w - px, gap, lunar, other, radius) - abs(px - candidates[0]) * 0.08
                }
                return score(a) < score(b)
            } ?? candidates[0]
            sites.append((x, radius))
            guard age < 3 else { continue }
            let power = min(1, max(0, 1 - age / 2.85))
            let burst = Burst(x: x, y: y, age: age, radius: radius, power: power, ink: ink, seed: seed)
            bursts.append(burst)
            if age < 0 {
                for j in 0..<18 {
                    let t = 1 + age / 1.45 - Double(j) * 0.013
                    guard t > 0 else { continue }
                    let px = x + (1 - t) * (sin(Double(i) * 2 + 0.5) * radius * 0.6 + h * 0.012 * sin(t * 14))
                    let py = horizon + (y - horizon) * (1.65 * t - 0.65 * t * t)
                    spark(j == 0 ? 42 : (j < 5 ? 124 : 46), px, py, j < 2 ? .snow : ink, 1 - Double(j) / 18)
                }
            } else {
                blossom(burst)
            }
        }
    }

    private func spark(_ glyph: UInt8, _ x: Double, _ y: Double, _ ink: Ink, _ light: Double) {
        guard !reserved.contains(CGPoint(x: x, y: y)) else { return }
        if let moon, hypot(x - moon.x, y - moon.y) < h * 0.049 { return }
        mark(glyph, x, y, ink, light)
    }

    private func blossom(_ b: Burst) {
        let rays = min(62, max(30, Int(b.radius / size * 4.8)))
        let phase = random(b.seed + 8) * 6.28
        let ring = b.seed % 3 == 0
        for j in 0..<rays {
            let seed = b.seed + j * 43
            let angle = 2 * .pi * Double(j) / Double(rays) + phase
            let inner = j % 4 == 0
            let ink: Ink = inner ? .brass : b.ink
            let speed = (inner ? 0.56 : 1) * (ring ? 1 : 0.68 + random(seed) * 0.38)
            let life = 1.94 + random(seed + 1) * 0.99
            guard b.age < life else { continue }
            let petal = b.seed % 4 == 2 ? 0.84 + 0.16 * cos(5 * angle) : 1
            let dx = cos(angle) * b.radius * speed * petal
            let dy = sin(angle) * b.radius * speed * petal
            let twinkle = 0.81 + 0.19 * sin(b.age * 14 + Double(j))
            let trail = min(14, max(6, Int(b.radius / size * 1.08)))
            for k in 0..<trail {
                let fraction = Double(k) / Double(trail)
                let t = b.age - fraction * (0.16 + b.age * 0.60)
                guard t >= 0 else { break }
                let distance = 1 - exp(-2.1 * t)
                let x = b.x + dx * distance + wind * h * 0.013 * t * t
                let y = b.y + dy * distance - b.radius * 0.153 * t * t
                let light = pow(1 - fraction, 0.70) * min(1, (life - b.age) * 1.28) * twinkle * 1.27
                // Hot white tips cool to coloured punctuation along the arc.
                let head: UInt8 = j % 5 == 0 ? 42 : 43
                spark(k == 0 ? head : (k < 4 ? 58 : 46), x, y, k == 0 && j % 5 == 0 ? .snow : ink, light)
            }
        }
        if b.age < 0.52 {
            for i in 0..<22 {
                let direction = Double(i) * 2.4
                let radius = b.radius * 0.23 * random(i + b.seed) * (0.5 + b.age)
                spark(i % 2 == 0 ? 42 : 43, b.x + radius * cos(direction), b.y + radius * sin(direction),
                      i % 3 == 0 ? .snow : b.ink, 1 - b.age / 0.52)
            }
        }
    }

    // Reuse the ocean's visible glyph and wave normal. Never paint on hidden samples.
    func reflect(glyph: CGGlyph, x: Double, y: Double, baseline: Double, dx: Double, dz: Double,
                 strength: Double) {
        guard strength > 0, y < h * SkyLighting.horizon else { return }
        let near = 1 - y / (h * SkyLighting.horizon)
        let projectedX = x + dx * h * (0.022 + near * 0.075)
        let shimmer = min(1, max(0, 0.52 + dz * 0.57 + 0.20 * sin(y * 0.58 + dx * 7)))
        var peak = 0.0
        var ink = Ink.amber
        for b in bursts {
            let offset = projectedX - b.x
            let spread = b.radius * (0.40 + near * 0.69)
            guard abs(offset) < spread * 2.4 else { continue }
            let pulse = b.age < 0 ? 0.20 * (1 + b.age / 1.45) :
                min(1.12, b.power * 1.38) * min(1, (2.85 - b.age) * 1.8)
            let gain = 1.65 * pulse * shimmer * (1 - near * 0.52) / (1 + offset * offset / (spread * spread))
            if gain > peak { peak = gain; ink = b.ink }
        }
        guard peak * strength > 0.17 else { return }
        let i = tone(ink, peak * strength)
        water[i].glyphs.append(glyph)
        water[i].points.append(CGPoint(x: x, y: y + baseline))
    }
}

// MARK: - Christmas night

private extension EventArtwork {
    /// A shared camera path, independent of the clock, display routing and FPS.
    /// Equal intervals in the scene project to unequal widths in the image.
    struct Flight {
        let time, x, y, scale, pitch: Double

        init(time: Double, width: Double, height: Double) {
            self.time = time
            let u = min(1, max(0, time / 18))
            let angle = (u - 0.35) * 1.75
            let bearing = atan(angle)
            let entry = atan(-0.35 * 1.75)
            let exit = atan(0.65 * 1.75)
            let along = (bearing - entry) / (exit - entry)
            scale = 0.32 + 0.68 / (1 + pow((u - 0.29) * 5.7, 2))
            x = width * (-0.14 + 1.09 * along)
            // A shallow dive to the horizon, then a turn out into the cloud bank.
            let sweep = exp(-pow((u - 0.26) / 0.16, 2))
            let ascent = exp(-pow((u - 0.79) / 0.14, 2))
            let altitude = 0.841 + 0.010 * sweep + 0.008 * ascent
            y = height * altitude
            pitch = 0.10 * cos(along * 13 - 0.6) + 0.032 * sin(time * 1.13)
        }
    }

    // Project rounded lobes at three depths. A slowly changing cross-section
    // carries the crest of each lobe forward, like projected wave samples.
    struct CloudBank {
        let x, y, radius, height, depth, phase: Double

        func ridge(_ u: Double, _ t: Double) -> Double {
            let p = t * (0.12 + depth * 0.20) + phase
            let center = x + 0.012 * depth * sin(p)
            let d = (u - center) / radius
            guard abs(d) < 1 else { return y }
            let undulation = 0.049 * sin(7 * d - p) + 0.024 * cos(13 * d - p * 1.4)
            return y + height * sqrt(1 - d * d) * (0.98 + undulation)
        }
    }

    // Values in normalized sky space, ordered back to front. The right-hand
    // banks surround the vanishing point before the sleigh reaches the edge.
    static let banks = [
        CloudBank(x: 0.10, y: 0.745, radius: 0.205, height: 0.054, depth: 0.12, phase: 3.1),
        CloudBank(x: 0.20, y: 0.756, radius: 0.128, height: 0.055, depth: 0.18, phase: 0.2),
        CloudBank(x: 0.04, y: 0.756, radius: 0.090, height: 0.092, depth: 0.30, phase: 2.6),
        CloudBank(x: 0.72, y: 0.736, radius: 0.132, height: 0.069, depth: 0.14, phase: 2.0),
        CloudBank(x: 0.84, y: 0.764, radius: 0.137, height: 0.092, depth: 0.21, phase: 0.8),
        CloudBank(x: 0.90, y: 0.775, radius: 0.082, height: 0.118, depth: 0.34, phase: 1.9),
        CloudBank(x: 0.965, y: 0.771, radius: 0.091, height: 0.084, depth: 0.43, phase: 4.5),
        CloudBank(x: 0.025, y: 0.733, radius: 0.14, height: 0.067, depth: 0.60, phase: 3.3),
        CloudBank(x: 0.142, y: 0.728, radius: 0.101, height: 0.033, depth: 0.69, phase: 2.8),
        CloudBank(x: 0.787, y: 0.744, radius: 0.078, height: 0.064, depth: 0.57, phase: 1.5),
        CloudBank(x: 0.89, y: 0.744, radius: 0.115, height: 0.134, depth: 0.76, phase: 2.5),
        CloudBank(x: 1.00, y: 0.730, radius: 0.135, height: 0.171, depth: 0.89, phase: 0.9)
    ]

    func ramp(_ value: Double) -> Double {
        let f = min(1, max(0, value))
        return f * f * (3 - 2 * f)
    }

    func cover(_ px: Double, _ py: Double, at time: Double) -> Double {
        var amount = 0.0
        for layer in Self.banks where layer.depth > 0.5 && abs(px - layer.x) <= layer.radius {
            let crest = layer.ridge(px, time)
            let edge = ramp((layer.radius - abs(px - layer.x)) / (layer.radius * 0.52))
            amount = max(amount, ramp((crest - py) / 0.028 + 0.40) * edge)
        }
        return amount
    }

    func mist(_ path: Flight, opacity: Double) {
        let spacing = max(2.6, size * 0.82)
        // The ocean's rows get closer together at the horizon. Use the same
        // perspective on the clouds, with near banks travelling at a faster rate.
        for (n, layer) in Self.banks.enumerated() {
            let front = layer.depth > 0.5
            let shift = (0.0008 + layer.depth * 0.0026) * path.time
            let left = max(0, layer.x - layer.radius)
            let right = min(1, layer.x + layer.radius)
            let from = Int(floor((left - shift) * w / spacing))
            let through = Int(ceil((right - shift) * w / spacing))
            for column in from...through {
                let u = Double(column) * spacing / w + shift
                let summit = layer.ridge(u, path.time)
                let side = (u - layer.x) / layer.radius
                let span = summit - SkyLighting.horizon
                guard span > 0, abs(side) < 1 else { continue }
                let light = 0.62 + 0.36 * max(0, 1 - abs(side + 0.4))
                let feather = ramp((1 - abs(side)) * 5)
                let rows = max(1, Int(span * h / spacing))
                for j in 0..<rows {
                    let k = Double(j) / Double(rows)
                    let seed = n * 9929 + (column + j / 2) * 79 + j * 31
                    let curl = sin(11 * side + k * 4 + layer.phase - path.time * 0.42)
                    let phase = k * (0.90 + k * 0.10) + k * curl * 0.135
                    let v = summit - phase * span
                    let rim = exp(-k * 5.7)
                    let glint = pow(0.5 + 0.5 * cos(phase * 27 + side * 4 + layer.phase), 3)
                    let grain = random(seed)
                    let alpha = opacity * ramp((v - SkyLighting.horizon) / 0.032) * feather
                    guard grain < 0.47 + 0.25 * rim + 0.22 * glint else { continue }
                    var power = (0.38 + 0.33 * rim + 0.39 * glint + 0.09 * curl) * light * alpha
                    let x = u * w, y = v * h
                    power *= clearance(x, y)
                    if !front { power *= 0.80 * (1 - cover(u, v, at: path.time)) }
                    if let moon { power *= ramp((hypot(x - moon.x, y - moon.y) / h - 0.043) / 0.043) }
                    guard power > 0.080, x >= 0, x < w else { continue }
                    let ascii: Int = j == 0 ? 126 : (glint > 0.76 ? 45 : (rim > 0.41 ? 58 : 46))
                    let ink: Ink = j == 0 ? .ice : (j < 3 || glint > 0.84 ? .rim : .mist)
                    let i = tone(ink, power)
                    let point = CGPoint(x: x - size * 0.30, y: y - size * 0.32)
                    if front {
                        foreground[i].glyphs.append(glyphs[ascii])
                        foreground[i].points.append(point)
                    } else {
                        backdrop[i].glyphs.append(glyphs[ascii])
                        backdrop[i].points.append(point)
                    }
                }
            }
        }
    }

    /// A local character grid, in sleigh space. Surface and line samples share
    /// the same projection, so the runners, reins and hooves bank together.
    struct Carving {
        typealias P = SIMD2<Double>

        struct Sample {
            let x, y: Double
            let char: UInt8
            let ink: Ink
            let energy: Double
        }

        var cells: [Int: Sample] = [:]

        mutating func put(_ x: Double, _ y: Double, _ char: UInt8, _ ink: Ink, _ gain: Double = 1) {
            let key = (Int(y.rounded()) + 24) * 160 + Int(x.rounded()) + 36
            cells[key] = Sample(x: x, y: y, char: char, ink: ink, energy: gain)
        }

        // Shade one side of an ellipsoid. As on the sea, a change in surface
        // direction changes the ASCII density as well as the reflected light.
        mutating func volume(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double,
                             _ ink: Ink, light: Double = 1) {
            let letters: [UInt8] = [46, 58, 45, 61, 43, 42, 35, 64]
            let left = Int(floor(cx - rx)), right = Int(ceil(cx + rx))
            let bottom = Int(floor(cy - ry)), top = Int(ceil(cy + ry))
            for row in bottom...top {
                let b = (Double(row) - cy) / ry
                for col in left...right {
                    let a = (Double(col) - cx) / rx
                    let z2 = 1 - a * a - b * b
                    guard z2 >= 0 else { continue }
                    let lambert = max(0, -a * 0.40 + b * 0.69 + sqrt(z2) * 0.60)
                    let energy = min(1, 0.31 + 0.65 * lambert + 0.18 * pow(1 - z2, 3))
                    let i = min(letters.count - 1, Int(energy * Double(letters.count)))
                    put(Double(col), Double(row), letters[i], ink, energy * light)
                }
            }
        }

        mutating func wire(_ a: P, _ b: P, _ ink: Ink, _ power: Double = 1, glyph: UInt8? = nil) {
            let d = b - a
            let length = max(1, Int(ceil(max(abs(d.x), abs(d.y)))))
            let ascii: UInt8 = glyph ?? (abs(d.y) * 2 < abs(d.x) ? 45 : (d.x * d.y < 0 ? 92 : 47))
            for i in 0...length {
                let p = a + d * (Double(i) / Double(length))
                put(p.x, p.y, ascii, ink, power)
            }
        }
    }

    func sleigh(_ time: Double) {
        let path = Flight(time: time, width: w, height: h)
        let presence = ramp(time / 1.8) * ramp((18 - time) / 1.8)
        guard presence > 0 else { return }
        mist(path, opacity: presence)
        // One world-space route for every display. The HUD is foreground scenery.
        let aspect = min(1.0, w / (h * 1.36))
        let pixel = min(h * 0.0078, size * 0.92) * path.scale * aspect
        let step = pixel * 0.66
        flightScale = max(0.39, min(1.35, pixel / size))
        let phase = time * 4.6
        let light = (0.51 + path.scale * 0.54) * presence
        var carving = Carving()
        carving.cells.reserveCapacity(860)
        let bodies = (0..<3).map { n -> SIMD2<Double> in
            let k = Double(n)
            let motion = phase - k * 0.80
            let sway = 0.35 * cos(motion)
            let lift = 1.6 + 0.54 * sin(motion) + k * 0.60
            return SIMD2(23 + k * 19.2 + sway, lift)
        }
        // The straps remain attached to the harness even as the animals rise.
        var start = SIMD2<Double>(9, 1.7)
        for joint in bodies {
            let end = joint + SIMD2(2, 0)
            for n in 0...18 {
                let f = Double(n) / 18
                let p = start + (end - start) * f
                let sag = f * (1 - f) * (3.7 + 0.62 * sin(phase + p.x / 12))
                carving.put(p.x, p.y - sag, n % 3 == 0 ? 45 : 46, .brass, 0.69)
            }
            start = end
        }
        santa(&carving, time: time)
        for (k, body) in bodies.enumerated() {
            reindeer(&carving, at: body, gait: phase - Double(k) * 0.80, lead: k == 2)
        }

        // A gentle foreshortening towards the lead deer. Body coordinates stay
        // stable as the camera distance changes, instead of snapping to the HUD.
        let center = path.x - 22 * step
        // Keep overlapping glyphs in the same order across frames and displays.
        for key in carving.cells.keys.sorted() {
            guard let sample = carving.cells[key] else { continue }
            let u = sample.x
            let v = sample.y
            let depth = 1.0 / (1 + u * path.pitch * 0.011)
            let px = center + u * step * depth
            let py = path.y + (v + path.pitch * u * 0.42) * pixel * depth
            let fog = cover(px / w, py / h, at: time)
            let shade = sample.energy * light * (1 - fog)
            mark(sample.char, px, py, sample.ink, shade)
        }
        stardust(path, light: light, step: step)
    }

    func santa(_ c: inout Carving, time: Double) {
        typealias P = Carving.P
        // Two upturned runners in perspective, with the near rail catching the light.
        for side in 0...1 {
            let shift = Double(side) * 1.5
            let y = -7.2 + shift
            let strength = side == 0 ? 0.94 : 0.54
            c.wire(P(-14 + shift, y), P(10 + shift, y), .brass, strength, glyph: 61)
            c.wire(P(10 + shift, y), P(14 + shift, y + 2), .brass, strength)
            c.wire(P(-14 + shift, y), P(-17 + shift, y + 2), .brass, strength)
            for post in [-10.0, 6.0] {
                c.wire(P(post, y), P(post + 1, -2), .copper, strength)
            }
        }
        // Banked sled hull and its swept-up front lip.
        c.volume(-1, -1.8, 14.0, 3.8, .wine)
        c.volume(-1, -0.4, 13.8, 2.55, .scarlet, light: 0.91)
        c.wire(P(-15, 2), P(-11, -2), .brass)
        c.wire(P(-11, -2), P(8, -2), .brass, 0.86, glyph: 61)
        c.wire(P(8, -2), P(14, 2), .brass)
        c.put(14, 2, 64, .brass)
        c.put(15, 3, 42, .snow)
        c.put(12, -1, 43, .scarlet)
        // Parcels and a softly domed sack.
        c.volume(-8, 2.2, 7, 4.1, .copper, light: 0.66)
        c.wire(P(-12, 7), P(-7, 6), .brass, 0.67)
        c.volume(-12, 2.1, 3.8, 2.5, .fir, light: 0.80)
        c.wire(P(-12, 0), P(-12, 5), .brass, 0.96, glyph: 124)
        c.put(-13, 5, 60, .mint)
        c.put(-11, 5, 62, .mint)
        // Santa leans into the wind. His head, torso and hat move with the runners.
        let bob = sin(time * 2.3) * 0.4
        let lean = 0.72 * sin(time * 1.65)
        c.volume(0, 2 + bob, 6, 4.2, .scarlet)
        c.wire(P(-5, 1), P(4, 1), .wine, 0.76, glyph: 61)
        c.put(1, 1, 42, .brass)
        c.volume(1 + lean, 7 + bob, 3.8, 2.9, .snow)
        c.volume(2 + lean, 7.4 + bob, 2.7, 1.55, .brass)
        c.put(3 + lean, 8 + bob, 111, .ice)
        c.put(5 + lean, 7 + bob, 62, .amber)
        c.volume(3 + lean, 5 + bob, 3.2, 2.1, .snow)
        c.volume(2 + lean, 4 + bob, 2.2, 1.6, .snow)
        c.volume(lean, 10 + bob, 4, 2.1, .scarlet)
        c.volume(-2 + lean, 11 + bob, 3, 1.9, .scarlet)
        c.wire(P(-4 + lean, 11 + bob), P(-7 + lean, 9 + bob), .scarlet)
        c.wire(P(-3 + lean, 9 + bob), P(4 + lean, 9 + bob), .snow, glyph: 61)
        c.put(-8 + lean, 9 + bob, 42, .snow)
        c.volume(1, 3 + bob, 3, 1.4, .scarlet)
        c.wire(P(4, 3 + bob), P(8, 2), .brass, 0.88)
        c.put(8, 2, 42, .snow)
    }

    func reindeer(_ c: inout Carving, at body: SIMD2<Double>, gait: Double, lead: Bool) {
        typealias P = Carving.P
        // Opposite legs alternate their reach. The knees fold as each hoof rises.
        for leg in 0..<4 {
            let fore = leg >= 2
            let far = leg.isMultiple(of: 2)
            let a = gait + (far ? .pi : 0) + (fore ? 0.0 : 2.25)
            let hip = body + P(fore ? 3.0 : -3.5, -1)
            let joint = hip + P((fore ? 1.4 : -1.6) + 1.7 * sin(a), -2.4 + cos(a))
            let hoof = joint + P(2.6 * sin(a + 0.55) + (fore ? 0.30 : -0.90), -1.9 + 0.95 * sin(a))
            let color: Ink = far ? .mist : .rim
            c.wire(hip, joint, color, far ? 0.56 : 0.92)
            c.wire(joint, hoof, color, far ? 0.62 : 0.82)
            c.put(hoof.x, hoof.y, 39, .snow, far ? 0.46 : 0.89)
        }
        c.volume(body.x, body.y, 5.4, 2.35, .pewter)
        c.volume(body.x - 3, body.y, 2.9, 2.3, .pewter)
        c.volume(body.x + 3.5, body.y, 2.4, 2.5, .silver)
        let neck = body + P(4.4, 2.1 + 0.3 * sin(gait))
        c.volume(neck.x, neck.y, 1.8, 2.4, .pewter)
        let head = neck + P(1.4, 2.2 + 0.6 * cos(gait))
        for side in [-1.0, 1.0] {
            let root = head + P(0, 1)
            let fork = root + P(side * 1.6, 1.6)
            c.wire(root, fork, .brass, 0.84)
            c.wire(fork, fork + P(side * 2.6, 1.2), .brass, 0.88)
            c.wire(fork, fork + P(side * 0.2, 1.55), .snow, 0.82)
            c.put(fork.x + side * 2, fork.y + 1.5, 89, .brass)
        }
        c.volume(head.x, head.y, 2.4, 1.4, .silver)
        c.wire(head + P(1, 0), head + P(3, -0.5), .brass)
        c.put(head.x + 3.5, head.y - 0.5, 42, lead ? .scarlet : .snow)
        c.put(head.x - 0.5, head.y + 0.3, 111, .snow)
        c.wire(body + P(-6, 1), body + P(-5, 0), .snow)
        c.wire(body + P(2, 2), body + P(4, -1), .brass, 0.95)
        c.put(body.x + 4, body.y - 1, 43, .scarlet)
    }

    func stardust(_ path: Flight, light: Double, step: Double) {
        // Sample the runner at emission time so the wake follows the turn.
        let lifetime = 1.65
        for n in 0..<54 {
            let age = (path.time / lifetime + random(n + 12)).truncatingRemainder(dividingBy: 1)
            let birth = path.time - age * lifetime
            guard birth >= 0 else { continue }
            let past = Flight(time: birth, width: w, height: h)
            let stride = step * past.scale / path.scale
            let spread = (random(n + 67) - 0.5) * (2 + 13 * age)
            let x = past.x - (38 + age * 5) * stride
            let y = past.y + (spread - 5 - 6 * past.pitch - 4 * age * age) * stride / 0.66
            let flicker = 0.5 + 0.5 * sin(age * 10 + Double(n))
            let glow = ramp(age / 0.08) * ramp((1 - age) / 0.85) * (0.56 + 0.44 * flicker)
            let spark: UInt8 = n.isMultiple(of: 7) ? 42 : (n.isMultiple(of: 3) ? 43 : 46)
            let fog = cover(x / w, y / h, at: path.time)
            mark(spark, x, y, n.isMultiple(of: 3) ? .amber : .brass, light * glow * (1 - fog))
        }
    }
}
