import AppKit
import CoreText
import QuartzCore
import IOKit.ps

typealias OceanRGB = SIMD3<Double>

enum OceanTheme: String, Codable, CaseIterable {
    case midnight, moonlight, aurora, deepOcean, deepPurple, monochrome

    var title: String {
        switch self {
        case .midnight: return "Midnight"
        case .moonlight: return "Moonlight"
        case .aurora: return "Aurora"
        case .deepOcean: return "Deep Ocean"
        case .deepPurple: return "Deep Purple"
        case .monochrome: return "Monochrome"
        }
    }

    private var palette: [OceanRGB] {
        switch self {
        case .midnight:
            return [OceanRGB(0.008, 0.025, 0.061), OceanRGB(0.025, 0.110, 0.290),
                    OceanRGB(0.045, 0.255, 0.520), OceanRGB(0.075, 0.500, 0.680),
                    OceanRGB(0.250, 0.760, 0.820), OceanRGB(0.570, 0.865, 0.880),
                    OceanRGB(0.875, 0.963, 0.990)]
        case .moonlight:
            return [OceanRGB(0.018, 0.027, 0.050), OceanRGB(0.075, 0.095, 0.160),
                    OceanRGB(0.164, 0.240, 0.360), OceanRGB(0.345, 0.460, 0.590),
                    OceanRGB(0.630, 0.740, 0.830), OceanRGB(0.840, 0.901, 0.950),
                    OceanRGB(0.960, 0.980, 1)]
        case .aurora:
            return [OceanRGB(0.006, 0.027, 0.058), OceanRGB(0.018, 0.120, 0.190),
                    OceanRGB(0.045, 0.330, 0.370), OceanRGB(0.100, 0.650, 0.480),
                    OceanRGB(0.310, 0.875, 0.680), OceanRGB(0.580, 0.780, 0.960),
                    OceanRGB(0.880, 0.890, 1)]
        case .deepOcean:
            return [OceanRGB(0.007, 0.012, 0.060), OceanRGB(0.035, 0.055, 0.240),
                    OceanRGB(0.085, 0.125, 0.510), OceanRGB(0.170, 0.305, 0.800),
                    OceanRGB(0.340, 0.560, 0.990), OceanRGB(0.585, 0.790, 1),
                    OceanRGB(0.880, 0.950, 1)]
        case .deepPurple:
            return [OceanRGB(0.035, 0.007, 0.055), OceanRGB(0.130, 0.028, 0.240),
                    OceanRGB(0.292, 0.078, 0.475), OceanRGB(0.490, 0.220, 0.690),
                    OceanRGB(0.720, 0.455, 0.915), OceanRGB(0.865, 0.690, 0.980),
                    OceanRGB(0.960, 0.895, 1)]
        case .monochrome:
            return [0.024, 0.13, 0.28, 0.50, 0.74, 0.88, 0.98].map {
                OceanRGB(repeating: $0)
            }
        }
    }

    func rgb(_ value: Double, brightness: Double, lighting: SkyLighting?) -> OceanRGB {
        let stops = [0.00, 0.18, 0.36, 0.58, 0.78, 0.92, 1.00]
        let palette = self.palette
        let t = min(1, max(0, value))
        let upper = stops.indices.dropFirst().first(where: { t <= stops[$0] }) ?? stops.count - 1
        let lower = upper - 1
        let mix = (t - stops[lower]) / (stops[upper] - stops[lower])
        let base = palette[lower] + (palette[upper] - palette[lower]) * mix
        return (lighting?.waterTint(base, monochrome: self == .monochrome) ?? base) * brightness
    }

    func shade(_ value: Double, brightness: Double = 1, lighting: SkyLighting? = nil) -> CGColor {
        let rgb = rgb(value, brightness: brightness, lighting: lighting)
        return CGColor(srgbRed: min(1, rgb.x), green: min(1, rgb.y), blue: min(1, rgb.z), alpha: 1)
    }
}

enum OceanPreset: String, CaseIterable {
    case classic, calmNight, rainyOcean, aurora, moonlight, deepOcean

    var title: String {
        switch self {
        case .classic: return "Classic Midnight"
        case .calmNight: return "Calm Night"
        case .rainyOcean: return "Rainy Ocean"
        case .aurora: return "Aurora"
        case .moonlight: return "Moonlight"
        case .deepOcean: return "Deep Ocean"
        }
    }

    private var appearance: (OceanTheme, OceanAtmosphere, Double, Double, Double) {
        switch self {
        case .classic: return (.midnight, .classic, 0.72, 1.0, 1.0)
        case .calmNight: return (.midnight, .clearNight, 0.40, 0.92, 0.84)
        case .rainyOcean: return (.deepOcean, .rain, 0.86, 0.91, 0.96)
        case .aurora: return (.aurora, .clearNight, 0.55, 0.86, 1.08)
        case .moonlight: return (.moonlight, .clearNight, 0.48, 1.06, 0.90)
        case .deepOcean: return (.deepOcean, .classic, 0.65, 0.78, 1.05)
        }
    }

    func applying(to settings: OceanSettings) -> OceanSettings {
        var result = settings
        let (theme, scene, speed, size, brightness) = appearance
        result.theme = theme
        result.atmosphere = scene
        result.speed = speed
        result.glyphSize = size
        result.brightness = brightness
        result.dynamicWeather = false
        return result
    }

    static func matching(_ settings: OceanSettings) -> OceanPreset? {
        allCases.first { $0.applying(to: settings) == settings }
    }
}

enum SkyMode: String, Codable, CaseIterable {
    case classic, automatic, dawn, day, dusk, night

    var title: String {
        switch self {
        case .classic: return "Classic sky"
        case .automatic: return "Automatic (local time)"
        case .dawn: return "Sunrise"
        case .day: return "Daylight"
        case .dusk: return "Sunset"
        case .night: return "Starry night"
        }
    }

    func lighting(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> SkyLighting? {
        switch self {
        case .classic: return nil
        case .dawn: return .at(hour: 6)
        case .day: return .at(hour: 12)
        case .dusk: return .at(hour: 18)
        case .night: return .at(hour: 0)
        case .automatic:
            let components = calendar.dateComponents([.hour, .minute, .second], from: date)
            return .at(hour: Double(components.hour ?? 0) + Double(components.minute ?? 0) / 60 + Double(components.second ?? 0) / 3600)
        }
    }
}

/// Time-based ambient lighting. This describes a stylized local day, not an astronomical forecast.
struct SkyLighting: Equatable {
    let daylight: Double
    let twilight: Double
    let sunX: Double
    let sunY: Double
    let moonX: Double
    let moonY: Double
    let title: String

    static func at(hour: Double) -> SkyLighting {
        let hour = (hour.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
        func smooth(_ value: Double) -> Double {
            let t = min(1, max(0, value))
            return t * t * (3 - 2 * t)
        }
        let daylight = smooth((hour - 5) / 3) * smooth((20 - hour) / 3)
        let twilight = max(0, 1 - abs(hour - 6) / 2.1, 1 - abs(hour - 18) / 2.1)
        let arc = min(1, max(0, (hour - 5) / 15))
        let title = hour < 4.5 || hour >= 20 ? "Starry night" : hour < 8 ? "Sunrise" : hour < 17 ? "Daylight" : "Sunset"
        // The invisible part of the orbit wraps at midday, keeping midnight continuous.
        let nightHour = hour >= 12 ? hour - 24 : hour
        let phase = (nightHour - 0.5) * .pi / 18
        let moonX = 0.5 + 0.36 * sin(phase)
        let moonY = 0.89 + 0.055 * max(0, cos(phase))
        return SkyLighting(daylight: daylight, twilight: twilight, sunX: 0.15 + 0.70 * arc,
                           sunY: 0.80 + 0.12 * sin(.pi * arc), moonX: moonX, moonY: moonY, title: title)
    }

    var moonOpacity: Double { 1 - daylight }

    var moonlight: Double { moonOpacity * (1 - twilight * 0.94) }

    static let horizon = 0.73
    static let focalScale = 0.80
    var sunlight: OceanRGB {
        let ivory = OceanRGB(1.0, 0.96, 0.85)
        return ivory + (OceanRGB(1.0, 0.72, 0.46) - ivory) * twilight
    }

    var sunOpacity: Double { max(daylight, twilight * 0.85) }

    static let silver = OceanRGB(0.80, 0.90, 1.0)

    /// The water and ASCII sky share a camera. Positive z points toward the horizon.
    static func direction(x: Double, y: Double, aspect: Double) -> OceanRGB {
        let ray = OceanRGB((x - 0.5) * aspect, y - horizon, focalScale)
        return ray / sqrt((ray * ray).sum())
    }

    func visibility(cloudCover: Double) -> Double {
        1 - min(1, max(0, cloudCover / 100)) * 0.94
    }

    func waterTint(_ rgb: OceanRGB, monochrome: Bool) -> OceanRGB {
        let daylightTint = monochrome ? OceanRGB(repeating: 1.15) : OceanRGB(0.86, 1.16, 1.28)
        let twilightTint = monochrome ? OceanRGB(repeating: 1.10) : OceanRGB(1.65, 0.88, 0.68)
        let base = rgb + (rgb * daylightTint - rgb) * daylight * 0.72
        return base + (base * twilightTint - base) * twilight * 0.60
    }
}

enum ClockPosition: String, Codable, CaseIterable {
    case left, center, right
    var title: String { rawValue.capitalized }
    func anchor(width: Double, clockSize: Double) -> Double {
        let edge = min(0.5, max(0.22, (clockSize * 3.9 + 10) / width))
        switch self {
        case .left: return edge
        case .center: return 0.5
        case .right: return 1 - edge
        }
    }
}

enum ClockStyle: String, Codable, CaseIterable {
    case terminal, minimal, classic
    var title: String { rawValue.capitalized }
    func font(size: Double) -> CTFont {
        switch self {
        case .terminal: return CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        case .minimal:
            let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .light)
            return font as CTFont
        case .classic: return CTFontCreateWithName("Georgia" as CFString, size, nil)
        }
    }
}

enum ClockColor: String, Codable, CaseIterable {
    case theme, white, soft
    var title: String {
        switch self {
        case .theme: return "Match theme"
        case .white: return "White"
        case .soft: return "Soft gray"
        }
    }
}

struct ClockCustomization: Codable, Equatable {
    var seconds = true
    var date = false
    var size = 1.0
    var position: ClockPosition = .center
    var style: ClockStyle = .terminal
    var color: ClockColor = .theme
    static let sizeRange = 0.65...1.45

    var validated: ClockCustomization {
        var value = self
        value.size = size.isFinite ? min(Self.sizeRange.upperBound, max(Self.sizeRange.lowerBound, size)) : 1
        return value
    }
}

struct OceanSettings: Equatable, Codable {
    var speed: Double = 0.72
    var glyphSize: Double = 1.0
    var events = EventPreferences()
    var rainAmount: Double = 1.0
    var foamAmount: Double = 1.0
    var reflectionAmount: Double = 1.0
    var brightness: Double = 1.0
    var showClock: Bool = false
    var useTwelveHourClock: Bool = false
    var showBattery: Bool = true
    var dynamicWeather: Bool = false
    var weatherLocation: WeatherLocation? = nil
    // "all", "primary", or a persistent display UUID. Never store a transient screen index.
    var statusDisplay: String = "all"
    var syncMonitors: Bool = true
    var energySaver: Bool = true
    var theme: OceanTheme = .midnight
    var atmosphere: OceanAtmosphere = .classic
    var sky: SkyMode = .classic
    var clock: ClockCustomization = ClockCustomization()

    // Older settings records do not have the clock format or battery fields.
    private enum CodingKeys: String, CodingKey {
        case events, rainAmount
        case foamAmount
        case reflectionAmount
        case speed, glyphSize, brightness, showClock, useTwelveHourClock, showBattery
        case dynamicWeather, weatherLocation, statusDisplay, syncMonitors, energySaver, theme, atmosphere, sky, clock
    }

    init(speed: Double = 0.72, glyphSize: Double = 1.0, brightness: Double = 1.0,
         events: EventPreferences = EventPreferences(), rainAmount: Double = 1,
         foamAmount: Double = 1,
         reflectionAmount: Double = 1,
         showClock: Bool = false, useTwelveHourClock: Bool = false, showBattery: Bool = true,
         dynamicWeather: Bool = false, weatherLocation: WeatherLocation? = nil,
         statusDisplay: String = "all", syncMonitors: Bool = true, energySaver: Bool = true,
         theme: OceanTheme = .midnight, atmosphere: OceanAtmosphere = .classic,
         sky: SkyMode = .classic, clock: ClockCustomization = ClockCustomization()) {
        self.speed = speed
        self.glyphSize = glyphSize
        self.events = events
        self.rainAmount = rainAmount
        self.foamAmount = foamAmount
        self.reflectionAmount = reflectionAmount
        self.brightness = brightness
        self.showClock = showClock
        self.useTwelveHourClock = useTwelveHourClock
        self.showBattery = showBattery
        self.dynamicWeather = dynamicWeather
        self.weatherLocation = weatherLocation
        self.statusDisplay = statusDisplay
        self.syncMonitors = syncMonitors
        self.energySaver = energySaver
        self.theme = theme
        self.atmosphere = atmosphere
        self.sky = sky
        self.clock = clock
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speed: try container.decodeIfPresent(Double.self, forKey: .speed) ?? 0.72,
            glyphSize: try container.decodeIfPresent(Double.self, forKey: .glyphSize) ?? 1.0,
            brightness: try container.decodeIfPresent(Double.self, forKey: .brightness) ?? 1.0,
            events: try container.decodeIfPresent(EventPreferences.self, forKey: .events) ?? .legacy,
            rainAmount: try container.decodeIfPresent(Double.self, forKey: .rainAmount) ?? 1,
            foamAmount: try container.decodeIfPresent(Double.self, forKey: .foamAmount) ?? 1,
            reflectionAmount: try container.decodeIfPresent(Double.self, forKey: .reflectionAmount) ?? 1,
            showClock: try container.decodeIfPresent(Bool.self, forKey: .showClock) ?? false,
            useTwelveHourClock: try container.decodeIfPresent(Bool.self, forKey: .useTwelveHourClock) ?? false,
            showBattery: try container.decodeIfPresent(Bool.self, forKey: .showBattery) ?? true,
            dynamicWeather: try container.decodeIfPresent(Bool.self, forKey: .dynamicWeather) ?? false,
            weatherLocation: try container.decodeIfPresent(WeatherLocation.self, forKey: .weatherLocation),
            statusDisplay: try container.decodeIfPresent(String.self, forKey: .statusDisplay) ?? "all",
            syncMonitors: try container.decodeIfPresent(Bool.self, forKey: .syncMonitors) ?? true,
            energySaver: try container.decodeIfPresent(Bool.self, forKey: .energySaver) ?? true,
            theme: (try? container.decode(OceanTheme.self, forKey: .theme)) ?? .midnight,
            atmosphere: (try? container.decode(OceanAtmosphere.self, forKey: .atmosphere)) ?? .classic,
            sky: (try? container.decode(SkyMode.self, forKey: .sky)) ?? .classic,
            clock: (try? container.decode(ClockCustomization.self, forKey: .clock)) ?? ClockCustomization()
        )
    }

    func showsStatus(on screen: String, connected: [String]) -> Bool {
        guard statusDisplay != "all", let primary = connected.first else { return true }
        return screen == (connected.contains(statusDisplay) ? statusDisplay : primary)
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
            events: events,
            rainAmount: clamp(rainAmount, 0...1.5, 1),
            foamAmount: clamp(foamAmount, 0...1.5, 1),
            reflectionAmount: clamp(reflectionAmount, 0...1.5, 1),
            showClock: showClock,
            useTwelveHourClock: useTwelveHourClock,
            showBattery: showBattery,
            dynamicWeather: dynamicWeather && weatherLocation?.isValid == true,
            weatherLocation: weatherLocation?.isValid == true ? weatherLocation : nil,
            statusDisplay: statusDisplay,
            syncMonitors: syncMonitors,
            energySaver: energySaver,
            theme: theme,
            atmosphere: atmosphere,
            sky: sky,
            clock: clock.validated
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
    }

    private struct SampleGeometry {
        let x: Double
        let z: Double
        let flatY: Double
        let projection: Double
        let detail: Double
        let reach: Double
        let horizonFade: Double
        let sine: SIMD8<Double>
        let cosine: SIMD8<Double>
    }

    private struct GridKey: Equatable {
        let width: Double
        let height: Double
        let stepX: Double
        let stepY: Double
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
    private let glintCount = 24
    private let lightLevels = 8
    private let hueSteps = 4
    private var lastFontSize: CGFloat = 0
    private var waterFont: CGFont?
    private var glyphs: [CGGlyph] = []
    private var cellWidth: CGFloat = 0
    private var ascent: CGFloat = 0
    private var descent: CGFloat = 0
    private var batches: [GlyphBatch] = []
    private var occupied: [Bool] = []
    // Maximum projected height of all nearer waves, including crests above the viewport.
    private var foreground: [Double] = []

    private func rainSurface(x: Double, flatY: Double, time: Double, timeOfHit: Double?, width: Double, height: Double,
                             stepX: Double, stepY: Double) -> RainSurface {
        let horizon = height * SkyLighting.horizon
        let focal = height * SkyLighting.focalScale
        let projection = (horizon - flatY) / 2.32
        let z = focal / projection
        let worldX = (x - width * 0.5) / projection
        var elevation = 0.0
        var tilt = 0.0
        for (i, wave) in waves.enumerated() {
            let phase = time == lastWeatherTime ? framePhase[i] : wavePhase(i, at: time)
            let angle = wave.kx * worldX + wave.kz * z + wave.phase + phase
            elevation += wave.amplitude * sin(angle)
            // Bisection only needs height; tilt is consumed at impact.
            if timeOfHit != nil { tilt += wave.amplitude * wave.kx * cos(angle) }
        }
        let column = Int(floor(x / stepX))
        let index = Int(ceil((flatY + height * 0.20) / (stepY * 0.78)))
        let y = flatY + elevation * waveHeight * projection
        guard x >= 0, x < width, index >= 0, index < samplesPerColumn else {
            return RainSurface(y: y, tilt: 0, crest: .infinity)
        }
        let start = column * samplesPerColumn
        let end = start + index
        var crest = foreground[end]
        // A crest can move between the collision and this frame. Reconstruct its
        // silhouette only for the actual hit, never during the root search.
        if let instant = timeOfHit {
            // Recent hits often share the current silhouette. Only skip the historical
            // scan when a nearer crest is guaranteed to cover this point at impact.
            let age = abs((lastWeatherTime ?? instant) - instant)
            if crest > y + age * maximumRise * waveHeight * (horizon + height * 0.20) / 2.32 {
                return RainSurface(y: y, tilt: 0, crest: crest)
            }
            var sine = SIMD8<Double>.zero
            var cosine = SIMD8<Double>.zero
            for i in waves.indices {
                let angle = wavePhase(i, at: instant)
                sine[i] = sin(angle)
                cosine[i] = cos(angle)
            }
            crest = -Double.infinity
            for index in (start..<end).reversed() {
                let g = grid[index]
                let elevation = (g.sine * cosine + g.cosine * sine).sum() * waveHeight
                crest = max(crest, g.flatY + elevation * g.projection)
                if crest > y { break }
            }
        }
        return RainSurface(y: y, tilt: tilt * waveHeight, crest: crest)
    }
    private var grid: [SampleGeometry] = []
    private var gridKey: GridKey?
    private var samplesPerColumn = 0
    private var waveKX = SIMD8<Double>.zero
    private var waveKZ = SIMD8<Double>.zero
    private let weatherArtwork = WeatherArtwork()
    private var timeline = EventTimeline()
    private lazy var eventArtwork = EventArtwork()
    private var cloudOpacity = 0.0
    private var previousScene: WeatherSnapshot?
    private var currentScene: WeatherSnapshot?
    private var sceneMix = 1.0
    private var lastWeatherTime: Double?
    private var waveHeight = 1.0
    private var seaBrightness = 1.0
    private var windMotion = 0.0
    static func projectedWind(_ kmh: Double) -> Double {
        min(1, max(-1, kmh / 48))
    }

    private var maximumRise = 0.0
    private var windTravel = 0.0
    private var lateralWind = 0.0
    private var framePhase = SIMD8<Double>.zero

    // The same phase drives water glyphs and the collision solver. Long swells
    // keep their inertia while short waves travel with the projected wind.
    private func wavePhase(_ i: Int, at time: Double) -> Double {
        guard i >= 3 else { return -time * waves[i].frequency }
        let travel = windTravel + (time - (lastWeatherTime ?? time)) * lateralWind
        let gust = sin(time * 2.2 + Double(i)) * windMotion * 0.9
        return -time * waves[i].frequency + gust - waves[i].kx * travel * 1.25
    }

    private var cachedWeatherLine: CTLine?
    private var cachedWeatherText = ""
    private var cachedWeatherSize = 0.0
    private var cachedWeatherBrightness = -1.0
    private var cachedClockLine: CTLine?
    private var cachedClockSize = 0.0
    private var cachedClockBrightness = -1.0
    private var cachedClockStyle: ClockStyle?
    private var cachedClockColor: ClockColor?
    private var cachedDateLine: CTLine?
    private var cachedDateText = ""
    private var cachedDateMinute: Double = -.infinity
    private var cachedDateSize = 0.0
    private var cachedDateBrightness = -1.0
    private var cachedBatteryLine: CTLine?
    private var cachedBatteryStatus: BatteryStatus?
    private var cachedBatterySize = 0.0
    private var cachedBatteryBrightness = -1.0
    private var colors: [CGColor] = []
    private var lastBrightness: Double = -1
    private var lastTheme: OceanTheme?
    private var lastLighting: SkyLighting?
    private var statusTheme: OceanTheme = .midnight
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
    private var lastClockFormat = ""
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("EEE MMM d yyyy")
        return formatter
    }()
    private var cachedClock = ""

    init(batteryReader: @escaping () -> BatteryStatus? = BatteryStatus.current) {
        self.batteryReader = batteryReader
        batches = Array(repeating: GlyphBatch(), count: colorCount)
        for i in waves.indices {
            waveKX[i] = waves[i].kx
            waveKZ[i] = waves[i].kz
        }
    }

    private func prepareFont(size: CGFloat) {
        guard waterFont == nil || abs(size - lastFontSize) > 0.01 else { return }
        lastFontSize = size
        let mono = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        waterFont = CTFontCopyGraphicsFont(mono, nil)
        glyphs = Array(repeating: 0, count: characters.count)
        _ = CTFontGetGlyphsForCharacters(mono, characters, &glyphs, characters.count)
        var advance = CGSize.zero
        var testGlyph = glyphs[8]
        CTFontGetAdvancesForGlyphs(mono, .horizontal, &testGlyph, &advance, 1)
        cellWidth = max(1, advance.width)
        ascent = CTFontGetAscent(mono)
        descent = CTFontGetDescent(mono)
    }

    // Add radiance in linear light rather than replacing a wave's color with a darker stripe.
    // Only the cached palette pays for sRGB conversion, never the inner sampling loop.
    private func prepareColors(brightness: Double, theme: OceanTheme, lighting: SkyLighting?) {
        let changedLight = lastLighting?.daylight != lighting?.daylight || lastLighting?.twilight != lighting?.twilight
        guard colors.isEmpty || lastTheme != theme || changedLight || abs(brightness - lastBrightness) > 0.001 else { return }
        lastLighting = lighting
        lastBrightness = brightness
        lastTheme = theme
        colors = (0..<colorCount).map {
            theme.shade(Double($0) / Double(colorCount - 1), brightness: brightness, lighting: lighting)
        }
        // Only twilight needs both sources. Reuse all batches between frames.
        let simultaneous = (lighting?.sunOpacity ?? 0) > 0 && (lighting?.moonlight ?? 0) > 0
        let banks = simultaneous ? hueSteps + 1 : 1
        let count = lighting == nil ? colorCount : colorCount + banks * lightLevels * glintCount
        if batches.count != count {
            batches = Array(repeating: GlyphBatch(), count: count)
        }
        guard let lighting else { return }
        let luminance = OceanRGB(0.2126, 0.7152, 0.0722)
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        func encode(_ channel: Double) -> Double {
            let c = min(1, max(0, channel))
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        let water = (0..<glintCount).map { index -> OceanRGB in
            let value = (Double(index) + 0.5) / Double(glintCount)
            let rgb = theme.rgb(value, brightness: 1, lighting: lighting)
            return OceanRGB(linear(rgb.x), linear(rgb.y), linear(rgb.z))
        }
        let solar = lighting.sunOpacity == 0 ? SkyLighting.silver : lighting.sunlight
        let lunar = SkyLighting.silver
        for hue in 0..<banks {
            let source = solar + (lunar - solar) * (Double(hue) / Double(hueSteps))
            let tint = theme == .monochrome ? OceanRGB(repeating: 1) : source
            let radiance = OceanRGB(linear(tint.x), linear(tint.y), linear(tint.z))
            let normalized = radiance / (radiance * luminance).sum()
            for level in 1...lightLevels {
                // Finer steps at low intensity keep the outer penumbra close to the theme.
                let fraction = Double(level) / Double(lightLevels)
                let strength = fraction * fraction
                for (index, base) in water.enumerated() {
                    let value = (Double(index) + 0.5) / Double(glintCount)
                    let exposure = (base * luminance).sum() + 0.50 * value
                    // Saturated wave crests catch more of the source. Keep the darker
                    // troughs in the original ocean palette, even at golden hour.
                    let tintWeight = strength * (0.26 + 0.71 * value)
                    let mixed = base + (normalized * exposure - base) * tintWeight
                    colors.append(CGColor(srgbRed: min(1, encode(mixed.x) * brightness),
                                          green: min(1, encode(mixed.y) * brightness),
                                          blue: min(1, encode(mixed.z) * brightness), alpha: 1))
                }
            }
        }
    }

    struct IncidentLight {
        let direction: OceanRGB
        let power: Double
        let roughness: Double

        // Peak-normalized GGX-style lobe. Only facets facing both the light and viewer can glint.
        @inline(__always)
        func glint(normal: OceanRGB, view: OceanRGB, facing: Double) -> Double {
            let incidence = (normal * direction).sum()
            guard incidence > 0, facing > 0 else { return 0 }
            let half = view + direction
            let projected = max(0, (normal * half).sum())
            let alignment = min(1, projected * projected / max(1e-10, (half * half).sum()))
            let peak = roughness / (1 - alignment + roughness * alignment)
            // A distant sea is smoother in azimuth than in elevation. Let the
            // projected path fan out in the foreground without a hard screen-space edge.
            let lateral = direction.x * view.z - direction.z * view.x
            let spread = 0.023 + view.y * view.y * 0.085
            let path = spread / (spread + lateral * lateral)
            let grazing = 1 - min(1, facing)
            // A ray directed below the horizon sees dark water instead of the sky.
            let sky = min(1, max(0, (2 * normal.y * facing - view.y + 0.075) * 7))
            let masking = min(1, incidence * 10) * min(1, facing * 10) * sky
            return power * path * peak * (0.54 + 0.46 * peak) * masking * (0.60 + 0.40 * grazing * grazing)
        }
    }

    private func prepareGrid(width: Double, height: Double, stepX: Double, stepY: Double) {
        let key = GridKey(width: width, height: height, stepX: stepX, stepY: stepY)
        guard gridKey != key else { return }
        gridKey = key
        let horizon = height * SkyLighting.horizon
        let focalLength = height * SkyLighting.focalScale
        let cameraHeight = 2.32
        let columns = max(1, Int(ceil(width / stepX)))
        let flatRows = Array(stride(from: -height * 0.20,
                                    through: horizon - cameraHeight * focalLength / 108,
                                    by: stepY * 0.78))
        samplesPerColumn = flatRows.count
        grid.removeAll(keepingCapacity: true)
        grid.reserveCapacity(columns * samplesPerColumn)

        for column in 0..<columns {
            let rayX = ((Double(column) + 0.5) * stepX - width * 0.5) / focalLength
            for flatY in flatRows {
                let z = cameraHeight * focalLength / (horizon - flatY)
                let x = rayX * z
                var sine = SIMD8<Double>.zero
                var cosine = SIMD8<Double>.zero
                for i in waves.indices {
                    let wave = waves[i]
                    let angle = wave.kx * x + wave.kz * z + wave.phase
                    sine[i] = wave.amplitude * sin(angle)
                    cosine[i] = wave.amplitude * cos(angle)
                }
                grid.append(SampleGeometry(
                    x: x, z: z, flatY: flatY, projection: focalLength / z,
                    detail: 0.5 + 0.5 * sin(x * 9.17 + z * 5.73 + sin(z * 1.9) * 2),
                    reach: 1 / (1 + z * 0.014),
                    horizonFade: 0.06 + 0.94 * pow(min(1, max(0, (108 - z) / 78)), 1.45),
                    sine: sine, cosine: cosine
                ))
            }
        }
    }

    @inline(__always)
    private func sampleCell(_ sample: Surface, geometry: SampleGeometry, cameraHeight: Double,
                            sun: IncidentLight?, moon: IncidentLight?, reflection: Double) -> Cell {
        let x = geometry.x
        let z = geometry.z
        let length = sqrt(1 + sample.dx * sample.dx + sample.dz * sample.dz)
        let nx = -sample.dx / length
        let ny = 1 / length
        let nz = -sample.dz / length

        // Preserve the original cool fill, adding directional light on sun-facing slopes.
        let fill = max(0, nx * 0.36 + ny * 0.37 + nz * -0.856)
        let normal = OceanRGB(nx, ny, nz)
        var diffuse = fill
        if let sun {
            let direct = max(0, (sun.direction * normal).sum())
            diffuse += (direct - fill) * min(0.40, sun.power * 0.38)
        }
        let viewLength = sqrt(x * x + z * z + (cameraHeight - sample.height) * (cameraHeight - sample.height))
        let vx = -x / viewLength
        let vy = (cameraHeight - sample.height) / viewLength
        let vz = -z / viewLength
        // Classic sky keeps its original studio light. With a sky, compute
        // specular glints only from the visible bodies, never from a second fixed sun.
        var accent = 0.0
        if sun == nil && moon == nil && reflection > 0 {
            let hx = vx + 0.36
            let hy = vy + 0.37
            let hz = vz - 0.856
            let halfLength = sqrt(hx * hx + hy * hy + hz * hz)
            accent = pow(max(0, (nx * hx + ny * hy + nz * hz) / halfLength), 15) * 0.69 * reflection
        }
        let facing = nx * vx + ny * vy + nz * vz
        let reflection = 1 - max(0, facing)
        let fresnel = reflection * reflection * reflection
        let crest = max(0, min(1, (sample.height + 0.15) * 1.13))
        let detail = geometry.detail
        let reach = geometry.reach
        let horizonFade = geometry.horizonFade
        let ambient = 0.13 + diffuse * 0.42 + fresnel * 0.09 + crest * 0.36 + crest * crest * 0.20
        let light = ambient + accent
        let shade = min(1, max(0, pow(light, 0.78) * (0.79 + detail * 0.20) * (0.64 + 0.36 * reach) * horizonFade))
        var intensity = 0.0
        var bank = 0
        if reflection > 0 && (sun != nil || moon != nil) {
            let view = OceanRGB(vx, vy, vz)
            let warm = sun?.glint(normal: normal, view: view, facing: facing) ?? 0
            let cool = moon?.glint(normal: normal, view: view, facing: facing) ?? 0
            let scatter = 0.14 + 0.86 * max(crest, shade * shade)
            intensity = min(1, reflection * (warm + cool) * horizonFade * (0.82 + 0.18 * detail) * scatter * 2.45)
            if cool > 0 && colors.count > colorCount + lightLevels * glintCount {
                let hue = Int(Double(hueSteps) * cool / (warm + cool) + 0.5)
                bank = min(hueSteps, hue) * lightLevels
            }
        }
        let lit = shade + (1 - shade) * intensity * 0.54
        let density = min(1, max(0, (lit * 1.03 + detail * 0.22) * (0.76 + reach * 0.24)))
        let glyph = min(characters.count - 1, Int(density * Double(characters.count - 1)))
        let level = intensity > 0 ? min(lightLevels, Int(sqrt(intensity) * Double(lightLevels) + 0.5)) : 0
        let tone = level == 0 ? Int(lit * Double(colorCount - 1)) :
            colorCount + (bank + level - 1) * glintCount + min(glintCount - 1, Int(lit * Double(glintCount)))
        return Cell(glyph: glyph, shade: tone)
    }

    func draw(in context: CGContext, bounds: CGRect, time: Double, settings: OceanSettings, weather: WeatherSnapshot? = nil, transitionWeather: Bool = true, date: Date = Date(),
              previewLighting: SkyLighting? = nil, showStatus: Bool = true, previewEvent: FestivalFrame? = nil) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let settings = settings.validated()
        let liveWeather = weather
        let weather = liveWeather ?? (settings.dynamicWeather ? nil : settings.atmosphere.snapshot)
        if statusTheme != settings.theme {
            statusTheme = settings.theme
            cachedClockLine = nil
            cachedDateLine = nil
            cachedBatteryLine = nil
            cachedWeatherLine = nil
        }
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
        refreshBattery(showStatus && settings.showBattery)
        let baseSize = max(10, min(48, min(width * 0.041, height * 0.065)))
        let hasStatus = showStatus && (settings.showClock || battery != nil || liveWeather != nil)
        let clockSize = min(baseSize * settings.clock.size, height * 0.085)
        let center = settings.showClock ? settings.clock.position.anchor(width: width, clockSize: clockSize) : 0.5
        let halfWidth = hasStatus ? min(0.45, max(0.13, (clockSize * 3.6 + 8) / width)) : -1
        let event = previewEvent ?? timeline.frame(at: date, preferences: settings.events)
        let lighting = previewLighting ?? settings.sky.lighting(at: date)
        let solarX = lighting?.sunX ?? 0.5
        let moonX = lighting?.moonX ?? 0.5
        let moonY = lighting?.moonY ?? SkyLighting.horizon
        // Use elapsed seconds so wave speed and display refresh do not change the fade.
        let elapsed = max(0, time - (lastWeatherTime ?? time)) / max(0.01, settings.speed)
        let smooth = transitionWeather && lastWeatherTime != nil
        if weather != currentScene {
            previousScene = currentScene
            currentScene = weather
            sceneMix = 0
        }
        sceneMix = smooth ? min(1, sceneMix + elapsed / 8) : 1
        if sceneMix == 1 { previousScene = nil }
        let blend = smooth ? 1 - exp(-elapsed / 3) : 1
        cloudOpacity += ((weather?.cloudCover ?? 0) - cloudOpacity) * blend
        let targetLateral = Self.projectedWind(weather?.crosswind ?? 0)
        let initialWind = lateralWind
        lateralWind += (targetLateral - lateralWind) * blend
        let delta = time - (lastWeatherTime ?? time)
        if smooth && delta >= 0 {
            // Integrate exponential smoothing exactly, including a wind reversal
            // between frames on monitors with different refresh rates.
            windTravel += delta * targetLateral + (initialWind - targetLateral) * 3 * settings.speed * blend
        } else {
            windTravel = time * lateralWind
        }
        let cloudOffset = windTravel * 0.018 + 0.018 * sin(time * 0.12)
        let cover = cloudOpacity
        let visibility = lighting?.visibility(cloudCover: cover) ?? 0
        let solarPower = (lighting?.sunOpacity ?? 0) * (0.46 + (lighting?.twilight ?? 0) * 0.90) * visibility
        let lunarPower = (lighting?.moonlight ?? 0) * visibility * WeatherArtwork.moonTransmission(x: moonX, y: moonY, time: time, cover: cover, offset: cloudOffset)
        let aspect = width / height
        let sun = solarPower > 0.01 ? IncidentLight(
            direction: SkyLighting.direction(x: solarX, y: lighting?.sunY ?? 0.8, aspect: aspect),
            power: solarPower, roughness: 0.145) : nil
        let moon = lunarPower > 0.01 ? IncidentLight(
            direction: SkyLighting.direction(x: moonX, y: moonY, aspect: aspect),
            power: lunarPower, roughness: 0.115) : nil
        // Use the same typography in logical display points on every monitor.
        // Only scale down when the actual view is a small preview.
        let referenceScale = max(0.28, min(1.0, min(width / 1000, height / 650)))
        let fontSize = CGFloat(max(3.6, 11.7 * referenceScale * settings.glyphSize))
        prepareFont(size: fontSize)
        let targetHeight = weather?.waveHeight ?? 1
        let targetBrightness = weather?.oceanBrightness ?? 1
        let targetWind = min(1, max(0, ((weather?.windSpeed ?? 0) - 8) / 45))
        if smooth {
            let fraction = blend
            waveHeight += (targetHeight - waveHeight) * fraction
            seaBrightness += (targetBrightness - seaBrightness) * fraction
            windMotion += (targetWind - windMotion) * fraction
        } else {
            waveHeight = targetHeight
            seaBrightness = targetBrightness
            windMotion = targetWind
        }
        lastWeatherTime = time
        prepareColors(brightness: settings.brightness * seaBrightness, theme: settings.theme, lighting: lighting)
        guard let waterFont else { return }

        let stepX = Double(cellWidth)
        let stepY = Double(fontSize) * 1.19
        let columns = max(1, Int(ceil(width / stepX)))
        let rows = max(1, Int(ceil(height / stepY)))
        let count = columns * rows
        if occupied.count != count {
            occupied = Array(repeating: false, count: count)
        } else {
            occupied.withUnsafeMutableBufferPointer { buffer in
                for i in buffer.indices { buffer[i] = false }
            }
        }

        prepareGrid(width: width, height: height, stepX: stepX, stepY: stepY)
        var phaseSine = SIMD8<Double>.zero
        var phaseCosine = SIMD8<Double>.zero
        maximumRise = 0
        for i in waves.indices {
            let wave = waves[i]
            let extraRate = i < 3 ? 0 : 1.98 * windMotion + abs(wave.kx * lateralWind * 1.25)
            maximumRise += wave.amplitude * (wave.frequency + extraRate)
            let phase = wavePhase(i, at: time)
            framePhase[i] = phase
            phaseSine[i] = sin(phase)
            phaseCosine[i] = cos(phase)
        }

        for i in batches.indices {
            batches[i].glyphs.removeAll(keepingCapacity: true)
            batches[i].positions.removeAll(keepingCapacity: true)
        }

        let status = hasStatus ? statusLayout(width: width, height: height, settings: settings, weather: liveWeather,
                                               baseSize: baseSize, clockSize: clockSize, center: center, lighting: lighting) : nil
        let fireworks = event?.art == .fireworks
        if let event {
            eventArtwork.prepare(event, width: width, height: height, brightness: settings.brightness,
                                 statusCenter: center, statusHalfWidth: halfWidth, lighting: lighting, crosswind: lateralWind,
                                 statusArea: status?.area ?? .null)
        }
        let foamStrength = settings.foamAmount * windMotion
        let baseline = Double((CGFloat(stepY) - ascent - descent) / 2 + descent) - stepY * 0.5
        let needsRain = settings.rainAmount > 0 && [weather?.kind, previousScene?.kind].contains {
            $0 == .rain || $0 == .storm
        }
        if needsRain && foreground.count != grid.count {
            foreground = Array(repeating: 0, count: grid.count)
        }
        // Near-to-far traversal resolves occlusion and builds glyph batches in one pass.
        for column in 0..<columns {
            let screenX = Double(column) * stepX
            var crestY = -Double.infinity
            let start = column * samplesPerColumn
            for index in start..<(start + samplesPerColumn) {
                let geometry = grid[index]
                // Only compute normals for the nearest visible sample in each cell.
                let sine = geometry.sine * phaseCosine + geometry.cosine * phaseSine
                let elevation = sine.sum() * waveHeight
                let screenY = geometry.flatY + elevation * geometry.projection
                if needsRain {
                    foreground[index] = crestY
                    crestY = max(crestY, screenY)
                }
                let row = Int(floor(screenY / stepY))
                guard row >= 0, row < rows else { continue }
                let cellIndex = row * columns + column
                guard !occupied[cellIndex] else { continue }
                occupied[cellIndex] = true
                let cosine = geometry.cosine * phaseCosine - geometry.sine * phaseSine
                let sample = Surface(height: elevation, dx: (cosine * waveKX).sum() * waveHeight,
                                     dz: (cosine * waveKZ).sum() * waveHeight)
                var cell = sampleCell(sample, geometry: geometry, cameraHeight: 2.32, sun: sun, moon: moon, reflection: settings.reflectionAmount)
                if foamStrength > 0 && elevation > 0.48 {
                    let steepness = sample.dx * sample.dx + sample.dz * sample.dz
                    let breaking = min(1, max(0, (steepness - 0.35) * 1.35))
                    let foam = min(1, foamStrength * breaking * (elevation - 0.48) * geometry.detail * geometry.horizonFade)
                    if foam > 0.08 {
                        cell.glyph = max(cell.glyph, foam > 0.45 ? 9 : 6)
                        if cell.shade < colorCount {
                            cell.shade += Int(Double(colorCount - 1 - cell.shade) * foam)
                        }
                    }
                }
                guard cell.glyph != 0 else { continue }
                let shade = max(1, cell.shade)
                if fireworks {
                    eventArtwork.reflect(glyph: glyphs[cell.glyph], x: screenX, y: screenY, baseline: baseline,
                                         dx: sample.dx, dz: sample.dz, strength: settings.reflectionAmount)
                }
                batches[shade].glyphs.append(glyphs[cell.glyph])
                batches[shade].positions.append(CGPoint(x: screenX, y: screenY + baseline))
            }
        }

        context.saveGState()
        // Glyph IDs and positions are already resolved, so draw the batches directly.
        context.setFont(waterFont)
        context.setFontSize(fontSize)
        for i in batches.indices where !batches[i].glyphs.isEmpty {
            context.setFillColor(colors[i])
            context.showGlyphs(batches[i].glyphs, at: batches[i].positions)
        }

        context.restoreGState()

        if fireworks { eventArtwork.draw(in: context, reflections: true) }
        if let lighting {
            weatherArtwork.drawSky(in: context, width: width, height: height, time: time,
                                   lighting: lighting, cloudCover: cover, brightness: settings.brightness,
                                   theme: settings.theme, statusCenter: center, statusHalfWidth: halfWidth, solarX: solarX, cloudOffset: cloudOffset)
        }
        let mix = sceneMix * sceneMix * (3 - 2 * sceneMix)
        let oldDensity = previousScene?.kind.cloudDensity ?? 0
        let density = oldDensity + ((weather?.kind.cloudDensity ?? 0) - oldDensity) * mix
        func drawLayer(_ weather: WeatherSnapshot?, opacity: Double, cloudsOnly: Bool = false) {
            guard let weather, opacity > 0 else { return }
            context.saveGState()
            defer { context.restoreGState() }
            context.setAlpha(CGFloat(opacity))
            weatherArtwork.draw(in: context, width: width, height: height, time: time,
                                weather: weather, brightness: settings.brightness, theme: settings.theme,
                                cloudDensity: cloudsOnly ? density : nil, rainAmount: settings.rainAmount, cloudOffset: cloudOffset,
                                statusCenter: center, statusHalfWidth: halfWidth, dynamicSky: lighting != nil) { x, flatY, instant, atImpact in
                self.rainSurface(x: x, flatY: flatY, time: instant, timeOfHit: atImpact ? instant : nil, width: width, height: height,
                                 stepX: stepX, stepY: stepY)
            }
        }
        if density > 0 { drawLayer(weather ?? previousScene, opacity: 1, cloudsOnly: true) }
        if let old = previousScene, let next = weather, old.kind == next.kind, old.isDay == next.isDay {
            let wind = old.crosswind + (next.crosswind - old.crosswind) * mix
            let rain = old.precipitation + (next.precipitation - old.precipitation) * mix
            drawLayer(WeatherSnapshot(temperature: next.temperature, windSpeed: wind, cloudCover: cover,
                                      precipitation: rain, code: next.code, isDay: next.isDay), opacity: 1)
        } else {
            drawLayer(previousScene, opacity: 1 - mix)
            drawLayer(weather, opacity: mix)
        }
        if event != nil { eventArtwork.draw(in: context, reflections: false) }
        guard let status else { return }
        drawStatus(in: context, width: width, height: height, settings: settings, weather: liveWeather,
                   date: date, baseSize: baseSize, clockSize: clockSize, center: center, layout: status)
    }

    private func refreshBattery(_ enabled: Bool) {
        if enabled {
            let now = CACurrentMediaTime()
            if now - lastBatteryRead >= 2 {
                battery = batteryReader()
                lastBatteryRead = now
            }
        } else {
            battery = nil
            lastBatteryRead = -.infinity
        }
    }

    private func clockColor(_ settings: OceanSettings) -> CGColor {
        switch settings.clock.color {
        case .theme:
            return settings.theme == .midnight
                ? statusColor(0.48, 0.79, 0.87, brightness: settings.brightness)
                : settings.theme.shade(0.86, brightness: settings.brightness)
        case .white: return statusColor(0.95, 0.97, 1, brightness: settings.brightness)
        case .soft: return statusColor(0.57, 0.62, 0.65, brightness: settings.brightness)
        }
    }

    // The overlay owns its geometry. Artwork can read its footprint, never move it.
    private struct StatusLayout {
        let top, batterySize, labelSize, dateSize, gap: Double
        let showDate: Bool
        let area: CGRect
    }

    private func statusLayout(width: Double, height: Double, settings: OceanSettings,
                              weather: WeatherSnapshot?, baseSize: Double, clockSize: Double,
                              center: Double, lighting: SkyLighting?) -> StatusLayout {
        let clock = settings.clock
        let hasBattery = battery != nil
        let batterySize = max(4.5, min(15, baseSize * 0.32))
        let labelSize = max(4.5, min(12, width / 100))
        let dateSize = max(5, clockSize * 0.36)
        let gap = max(2, min(8, height * 0.010))
        let showDate = settings.showClock && clock.date
        let rowHeights = [settings.showClock ? clockSize * 1.18 : 0, showDate ? dateSize * 1.2 : 0,
                          hasBattery ? batterySize * 1.25 : 0, weather != nil ? labelSize * 1.25 : 0].filter { $0 > 0 }
        let total = rowHeights.reduce(0, +) + gap * Double(max(0, rowHeights.count - 1))
        // Allocate one compact block above the waves; all rows share the selected center.
        var top = min(height * 0.967, height * 0.865 + total / 2)
        if let lighting, lighting.moonlight > 0 {
            // Reserve space gradually as the crescent approaches the clock.
            let gap = abs(lighting.moonX - center) - (clockSize * 3.6 + 8) / width
            let t = min(1, max(0, (0.16 - gap) / 0.10))
            top -= max(0, top - height * (lighting.moonY - 0.052)) * t * t * (3 - 2 * t) * min(1, lighting.moonlight / 0.04)
        }
        let half = max(settings.showClock ? clockSize * 3.6 + 8 : 0,
                       hasBattery ? batterySize * 8 : 0, weather != nil ? labelSize * 12 : 0)
        let area = CGRect(x: width * center - half, y: top - total, width: half * 2, height: total)
        return StatusLayout(top: top, batterySize: batterySize, labelSize: labelSize, dateSize: dateSize,
                            gap: gap, showDate: showDate, area: area)
    }

    private func drawStatus(in context: CGContext, width: Double, height: Double,
                            settings: OceanSettings, weather: WeatherSnapshot?, date: Date,
                            baseSize: Double, clockSize: Double, center: Double, layout: StatusLayout) {
        let clock = settings.clock
        let batterySize = layout.batterySize, labelSize = layout.labelSize
        let dateSize = layout.dateSize, showDate = layout.showDate
        let gap = layout.gap
        var top = layout.top
        func rowY(_ rowHeight: Double) -> Double {
            let y = top - rowHeight / 2
            top -= rowHeight + gap
            return y
        }
        let x = width * center
        func centered(_ line: CTLine, y: Double) {
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            drawLine(line, in: context, x: max(2, min(width - lineWidth - 2, x - lineWidth / 2)), centerY: y)
        }

        if settings.showClock {
            let second = floor(date.timeIntervalSince1970 / (clock.seconds ? 1 : 60))
            let format = (settings.useTwelveHourClock ? "hh:mm" : "HH:mm") + (clock.seconds ? ":ss" : "") + (settings.useTwelveHourClock ? " a" : "")
            if second != clockSecond || lastClockFormat != format {
                clockFormatter.dateFormat = format
                cachedClock = clockFormatter.string(from: date)
                clockSecond = second
                lastClockFormat = format
                cachedClockLine = nil
            }
            if cachedClockLine == nil || cachedClockSize != clockSize || cachedClockBrightness != settings.brightness ||
                cachedClockStyle != clock.style || cachedClockColor != clock.color {
                cachedClockLine = makeLine(cachedClock, size: clockSize, color: clockColor(settings), font: clock.style.font(size: clockSize))
                cachedClockSize = clockSize
                cachedClockBrightness = settings.brightness
                cachedClockStyle = clock.style
                if cachedClockColor != clock.color { cachedDateLine = nil }
                cachedClockColor = clock.color
            }
            if let line = cachedClockLine { centered(line, y: rowY(clockSize * 1.18)) }
        }
        if showDate {
            let minute = floor(date.timeIntervalSince1970 / 60)
            if cachedDateMinute != minute {
                cachedDateMinute = minute
                let text = dateFormatter.string(from: date)
                if text != cachedDateText {
                    cachedDateText = text
                    cachedDateLine = nil
                }
            }
            if cachedDateLine == nil || cachedDateSize != dateSize || cachedDateBrightness != settings.brightness {
                cachedDateLine = makeLine(cachedDateText, size: dateSize, color: clockColor(settings).copy(alpha: 0.78) ?? clockColor(settings))
                cachedDateSize = dateSize
                cachedDateBrightness = settings.brightness
            }
            if let line = cachedDateLine { centered(line, y: rowY(dateSize * 1.2)) }
        }
        if let battery {
            drawBattery(battery, in: context, width: width, centerX: x, centerY: rowY(batterySize * 1.25),
                        size: batterySize, brightness: settings.brightness)
        }
        if let weather {
            let color = settings.theme == .midnight
                ? statusColor(0.25, 0.52, 0.61, brightness: settings.brightness)
                : settings.theme.shade(0.65, brightness: settings.brightness)
            if cachedWeatherLine == nil || cachedWeatherText != weather.statusText ||
                cachedWeatherSize != labelSize || cachedWeatherBrightness != settings.brightness {
                cachedWeatherLine = makeLine(weather.statusText, size: labelSize, color: color)
                cachedWeatherText = weather.statusText
                cachedWeatherSize = labelSize
                cachedWeatherBrightness = settings.brightness
            }
            if let line = cachedWeatherLine { centered(line, y: rowY(labelSize * 1.25)) }
        }
    }

    private func statusColor(_ red: Double, _ green: Double, _ blue: Double, brightness: Double) -> CGColor {
        CGColor(red: min(1, red * brightness), green: min(1, green * brightness),
                blue: min(1, blue * brightness), alpha: 1)
    }

    private func makeLine(_ text: String, size: Double, color: CGColor, font: CTFont? = nil) -> CTLine {
        let font = font ?? CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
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
                             centerX: Double, centerY: Double, size: Double, brightness: Double) {
        let charging = battery.state == .charging
        let color: CGColor
        if statusTheme == .midnight {
            color = charging
                ? statusColor(0.41, 0.88, 0.77, brightness: brightness)
                : statusColor(0.38, 0.67, 0.76, brightness: brightness)
        } else {
            color = statusTheme.shade(charging ? 0.88 : 0.72, brightness: brightness)
        }
        if cachedBatteryLine == nil || cachedBatteryStatus != battery || cachedBatterySize != size || cachedBatteryBrightness != brightness {
            cachedBatteryLine = makeLine("\(battery.percentage)%  ·  \(battery.state.label)", size: size, color: color)
            cachedBatteryStatus = battery
            cachedBatterySize = size
            cachedBatteryBrightness = brightness
        }
        guard let text = cachedBatteryLine else { return }
        let textWidth = CTLineGetTypographicBounds(text, nil, nil, nil)
        let bodyWidth = size * 2.7
        let bodyHeight = size * 0.94
        let terminalWidth = size * 0.19
        let gap = size * 0.68
        let totalWidth = bodyWidth + terminalWidth + gap + textWidth
        let start = max(2, min(width - totalWidth - 2, centerX - totalWidth / 2))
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
            context.setFillColor(statusTheme == .midnight
                ? statusColor(0.88, 1, 0.96, brightness: brightness)
                : statusTheme.shade(1, brightness: brightness))
            context.addPath(bolt)
            context.fillPath()
        }
        context.restoreGState()

        drawLine(text, in: context, x: start + bodyWidth + terminalWidth + gap, centerY: centerY)
    }
}
