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
    private enum Ink: Int, CaseIterable {
        case snow, brass, scarlet, fir, copper, amber, coral, mint, violet, ice
        var rgb: SIMD3<Double> {
            switch self {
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
    private var reserved = CGRect.zero
    private var moon: CGPoint?
    private var wind = 0.0

    private func random(_ n: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: n) &* 0x9e3779b97f4a7c15
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return Double((x ^ (x >> 31)) & 65535) / 65535
    }

    func prepare(_ scene: FestivalFrame, width: Double, height: Double, brightness: Double,
                 statusCenter: Double, statusHalfWidth: Double, lighting: SkyLighting?, crosswind: Double) {
        w = width
        h = height
        wind = crosswind
        let scale = min(width / 1000, height / 650)
        let pointSize = max(3.3, min(18, scale * (scene.art == .sleigh ? 7.2 : 8.8)))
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
        }
        for i in sky.indices {
            sky[i].glyphs.removeAll(keepingCapacity: true)
            sky[i].points.removeAll(keepingCapacity: true)
            water[i].glyphs.removeAll(keepingCapacity: true)
            water[i].points.removeAll(keepingCapacity: true)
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
        let i = tone(ink, light)
        sky[i].glyphs.append(glyphs[Int(ascii)])
        sky[i].points.append(CGPoint(x: x - size * 0.30, y: y - size * 0.32))
    }

    func draw(in context: CGContext, reflections: Bool) {
        guard let font else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFont(font)
        context.setFontSize(size)
        let groups = reflections ? water : sky
        for i in groups.indices where !groups[i].glyphs.isEmpty {
            context.setFillColor(palette[i])
            context.showGlyphs(groups[i].glyphs, at: groups[i].points)
        }
    }

    private func sleigh(_ t: Double) {
        let u = t / 18
        let unit = min(size, h * 0.0093)
        let dx = min(size * 0.66, w / 76)
        let x = -48 * dx + (w + 66 * dx) * u
        let y = h * (0.786 + 0.005 * sin(2 * .pi * u - 1)) + unit * 0.18 * sin(2.4 * t)
        let fade = min(1, max(0, min(t, 18 - t) * 1.5))
        func row(_ line: String, _ column: Double, _ level: Double, _ color: Ink, _ power: Double = 1) {
            for (i, char) in line.utf8.enumerated() {
                mark(char, x + (column + Double(i)) * dx, y + level * unit, color, power * fade)
            }
        }
        // Powdery wake, lit gift boxes, white beard and curled gold runners.
        for n in 0..<88 {
            let age = (t * 0.38 + random(n + 40)).truncatingRemainder(dividingBy: 1)
            let px = x - (10 + age * 55) * dx
            let py = y + unit * (sin(age * 8) - age * (1 + 3 * random(n + 3)) + random(n + 15) * 2)
            mark(n % 7 == 0 ? 42 : (n % 3 == 0 ? 43 : 46), px, py, n % 3 == 0 ? .brass : .ice,
                 (1 - age) * (0.45 + 0.30 * sin(t * 5 + Double(n))) * fade)
        }
        row("*", -2, 4, .snow)
        row("___", -1, 4, .scarlet)
        row("/###\\", -1, 3, .scarlet)
        row("=====", -1, 2, .snow)
        row("(o>", 1, 1, .snow)
        row("##", 0, 1, .scarlet)
        row("WWW", 1, 0, .snow)
        row("####", -2, 0, .scarlet)
        row("#", 4, 0, .scarlet)
        row("o", 5, 0, .snow)
        row("+", -8, 2, .brass)
        row("[#|#]", -10, 1, .fir)
        row("[=|=]", -10, 0, .fir)
        row("[+]", -5, 0, .brass)
        row("\\=============/", -11, -1, .brass)
        row("\\############/", -10, -2, .scarlet)
        row("'==========='", -9, -3, .scarlet)
        row("|       |", -7, -4, .brass)
        row("'----------------'~", -11, -5, .brass)
        for k in 0..<3 {
            let col = 10.0 + Double(k) * 12
            let cycle = t * 5.8 + Double(k) * 1.7
            let lift = sin(cycle) * 0.52 + Double(k) * 0.68
            for i in 0..<9 {
                let f = Double(i) / 9
                row(i.isMultiple(of: 2) ? "-" : ".", col - 6 + Double(i),
                    lift - 0.7 - sin(.pi * f) * 0.68, .brass, 0.64)
            }
            row("\\|/", col + 4, lift + 2, .brass)
            row("Y", col + 5, lift + 1, .brass)
            row(".", col + 3, lift + 1, .snow, 0.70)
            row("/^o-", col + 4, lift, .brass)
            row("*", col + 8, lift, k == 2 ? .scarlet : .brass)
            row("'====/", col, lift - 1, .copper)
            row("###/", col + 1, lift - 2, .copper, 0.96)
            row("+", col + 4, lift - 1, .scarlet)
            row(sin(cycle) > 0 ? "/  >" : "\\  /", col + 1, lift - 3, .brass, 0.89)
            row(sin(cycle) > 0 ? "'   '" : " > /", col, lift - 4, .copper, 0.76)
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
