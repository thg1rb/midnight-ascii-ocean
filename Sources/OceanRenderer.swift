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

    func shade(_ value: Double, brightness: Double = 1) -> CGColor {
        let stops = [0.00, 0.18, 0.36, 0.58, 0.78, 0.92, 1.00]
        let palette = self.palette
        let t = min(1, max(0, value))
        let upper = stops.indices.dropFirst().first(where: { t <= stops[$0] }) ?? stops.count - 1
        let lower = upper - 1
        let mix = (t - stops[lower]) / (stops[upper] - stops[lower])
        let rgb = (palette[lower] + (palette[upper] - palette[lower]) * mix) * brightness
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

struct OceanSettings: Equatable, Codable {
    var speed: Double = 0.72
    var glyphSize: Double = 1.0
    var brightness: Double = 1.0
    var showClock: Bool = false
    var useTwelveHourClock: Bool = false
    var showBattery: Bool = true
    var dynamicWeather: Bool = false
    var weatherLocation: WeatherLocation? = nil
    var syncMonitors: Bool = true
    var energySaver: Bool = true
    var theme: OceanTheme = .midnight
    var atmosphere: OceanAtmosphere = .classic

    // Older settings records do not have the clock format or battery fields.
    private enum CodingKeys: String, CodingKey {
        case speed, glyphSize, brightness, showClock, useTwelveHourClock, showBattery
        case dynamicWeather, weatherLocation, syncMonitors, energySaver, theme, atmosphere
    }

    init(speed: Double = 0.72, glyphSize: Double = 1.0, brightness: Double = 1.0,
         showClock: Bool = false, useTwelveHourClock: Bool = false, showBattery: Bool = true,
         dynamicWeather: Bool = false, weatherLocation: WeatherLocation? = nil,
         syncMonitors: Bool = true, energySaver: Bool = true,
         theme: OceanTheme = .midnight, atmosphere: OceanAtmosphere = .classic) {
        self.speed = speed
        self.glyphSize = glyphSize
        self.brightness = brightness
        self.showClock = showClock
        self.useTwelveHourClock = useTwelveHourClock
        self.showBattery = showBattery
        self.dynamicWeather = dynamicWeather
        self.weatherLocation = weatherLocation
        self.syncMonitors = syncMonitors
        self.energySaver = energySaver
        self.theme = theme
        self.atmosphere = atmosphere
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speed: try container.decodeIfPresent(Double.self, forKey: .speed) ?? 0.72,
            glyphSize: try container.decodeIfPresent(Double.self, forKey: .glyphSize) ?? 1.0,
            brightness: try container.decodeIfPresent(Double.self, forKey: .brightness) ?? 1.0,
            showClock: try container.decodeIfPresent(Bool.self, forKey: .showClock) ?? false,
            useTwelveHourClock: try container.decodeIfPresent(Bool.self, forKey: .useTwelveHourClock) ?? false,
            showBattery: try container.decodeIfPresent(Bool.self, forKey: .showBattery) ?? true,
            dynamicWeather: try container.decodeIfPresent(Bool.self, forKey: .dynamicWeather) ?? false,
            weatherLocation: try container.decodeIfPresent(WeatherLocation.self, forKey: .weatherLocation),
            syncMonitors: try container.decodeIfPresent(Bool.self, forKey: .syncMonitors) ?? true,
            energySaver: try container.decodeIfPresent(Bool.self, forKey: .energySaver) ?? true,
            theme: (try? container.decode(OceanTheme.self, forKey: .theme)) ?? .midnight,
            atmosphere: (try? container.decode(OceanAtmosphere.self, forKey: .atmosphere)) ?? .classic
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
            showBattery: showBattery,
            dynamicWeather: dynamicWeather && weatherLocation?.isValid == true,
            weatherLocation: weatherLocation?.isValid == true ? weatherLocation : nil,
            syncMonitors: syncMonitors,
            energySaver: energySaver,
            theme: theme,
            atmosphere: atmosphere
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
    private var lastFontSize: CGFloat = 0
    private var font: CTFont?
    private var glyphs: [CGGlyph] = []
    private var cellWidth: CGFloat = 0
    private var ascent: CGFloat = 0
    private var descent: CGFloat = 0
    private var batches: [GlyphBatch] = []
    private var occupied: [Bool] = []
    private var grid: [SampleGeometry] = []
    private var gridKey: GridKey?
    private var samplesPerColumn = 0
    private var waveKX = SIMD8<Double>.zero
    private var waveKZ = SIMD8<Double>.zero
    private let weatherArtwork = WeatherArtwork()
    private var lastWeatherTime: Double?
    private var waveHeight = 1.0
    private var seaBrightness = 1.0
    private var windMotion = 0.0
    private var cachedWeatherLine: CTLine?
    private var cachedWeatherText = ""
    private var cachedWeatherSize = 0.0
    private var cachedWeatherBrightness = -1.0
    private var cachedClockLine: CTLine?
    private var cachedClockSize = 0.0
    private var cachedClockBrightness = -1.0
    private var cachedBatteryLine: CTLine?
    private var cachedBatteryStatus: BatteryStatus?
    private var cachedBatterySize = 0.0
    private var cachedBatteryBrightness = -1.0
    private var colors: [CGColor] = []
    private var lastBrightness: Double = -1
    private var lastTheme: OceanTheme?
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
    private var lastClockFormat = false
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

    private func prepareColors(brightness: Double, theme: OceanTheme) {
        guard colors.isEmpty || lastTheme != theme || abs(brightness - lastBrightness) > 0.001 else { return }
        lastBrightness = brightness
        lastTheme = theme
        colors = (0..<colorCount).map {
            theme.shade(Double($0) / Double(colorCount - 1), brightness: brightness)
        }
    }

    private func prepareGrid(width: Double, height: Double, stepX: Double, stepY: Double) {
        let key = GridKey(width: width, height: height, stepX: stepX, stepY: stepY)
        guard gridKey != key else { return }
        gridKey = key
        let horizon = height * 0.73
        let focalLength = height * 0.80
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
                    horizonFade: min(1, max(0.10, (108 - z) / 46)),
                    sine: sine, cosine: cosine
                ))
            }
        }
    }

    @inline(__always)
    private func surface(_ geometry: SampleGeometry, phaseSine: SIMD8<Double>,
                         phaseCosine: SIMD8<Double>, amplitude: Double) -> Surface {
        // sin(a+b) and cos(a+b) reuse the spatial terms across every animation frame.
        let sine = geometry.sine * phaseCosine + geometry.cosine * phaseSine
        let cosine = geometry.cosine * phaseCosine - geometry.sine * phaseSine
        return Surface(height: sine.sum() * amplitude,
                       dx: (cosine * waveKX).sum() * amplitude,
                       dz: (cosine * waveKZ).sum() * amplitude)
    }

    @inline(__always)
    private func sampleCell(_ sample: Surface, geometry: SampleGeometry, cameraHeight: Double) -> Cell {
        let x = geometry.x
        let z = geometry.z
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
        let reflection = 1 - max(0, nx * vx + ny * vy + nz * vz)
        let fresnel = reflection * reflection * reflection
        let crest = max(0, min(1, (sample.height + 0.15) * 1.13))
        let detail = geometry.detail
        let reach = geometry.reach
        let horizonFade = geometry.horizonFade
        let light = 0.13 + diffuse * 0.42 + fresnel * 0.09 + crest * 0.36 + crest * crest * 0.20 + specular * 0.69
        let shade = min(1, max(0, pow(light, 0.78) * (0.79 + detail * 0.20) * (0.64 + 0.36 * reach) * horizonFade))
        let density = min(1, max(0, (shade * 1.03 + detail * 0.22) * (0.76 + reach * 0.24)))
        let glyph = min(characters.count - 1, Int(density * Double(characters.count - 1)))
        return Cell(glyph: glyph, shade: min(colorCount - 1, Int(shade * Double(colorCount - 1))))
    }

    func draw(in context: CGContext, bounds: CGRect, time: Double, settings: OceanSettings, weather: WeatherSnapshot? = nil, transitionWeather: Bool = true) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let settings = settings.validated()
        let liveWeather = weather
        let weather = liveWeather ?? (settings.dynamicWeather ? nil : settings.atmosphere.snapshot)
        if statusTheme != settings.theme {
            statusTheme = settings.theme
            cachedClockLine = nil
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
        // Use the same typography in logical display points on every monitor.
        // Only scale down when the actual view is a small preview.
        let referenceScale = max(0.28, min(1.0, min(width / 1000, height / 650)))
        let fontSize = CGFloat(max(3.6, 11.7 * referenceScale * settings.glyphSize))
        prepareFont(size: fontSize)
        let targetHeight = weather?.waveHeight ?? 1
        let targetBrightness = weather?.oceanBrightness ?? 1
        let targetWind = min(1, max(0, ((weather?.windSpeed ?? 0) - 8) / 45))
        if transitionWeather, let previous = lastWeatherTime {
            let fraction = min(1, max(0, abs(time - previous) * 0.7))
            waveHeight += (targetHeight - waveHeight) * fraction
            seaBrightness += (targetBrightness - seaBrightness) * fraction
            windMotion += (targetWind - windMotion) * fraction
        } else {
            waveHeight = targetHeight
            seaBrightness = targetBrightness
            windMotion = targetWind
        }
        lastWeatherTime = time
        prepareColors(brightness: settings.brightness * seaBrightness, theme: settings.theme)
        guard let font else { return }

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
        for i in waves.indices {
            let disturbance = i >= 3 ? sin(time * 2.2 + Double(i)) * windMotion * 0.9 : 0
            let phase = -time * waves[i].frequency + disturbance
            phaseSine[i] = sin(phase)
            phaseCosine[i] = cos(phase)
        }

        for i in batches.indices {
            batches[i].glyphs.removeAll(keepingCapacity: true)
            batches[i].positions.removeAll(keepingCapacity: true)
        }

        let baseline = Double((CGFloat(stepY) - ascent - descent) / 2 + descent) - stepY * 0.5
        // Near-to-far traversal resolves occlusion and builds glyph batches in one pass.
        for column in 0..<columns {
            let screenX = Double(column) * stepX
            let start = column * samplesPerColumn
            for index in start..<(start + samplesPerColumn) {
                let geometry = grid[index]
                let sample = surface(geometry, phaseSine: phaseSine, phaseCosine: phaseCosine,
                                     amplitude: waveHeight)
                let screenY = geometry.flatY + sample.height * geometry.projection
                let row = Int(floor(screenY / stepY))
                guard row >= 0, row < rows else { continue }
                let cellIndex = row * columns + column
                guard !occupied[cellIndex] else { continue }
                occupied[cellIndex] = true
                let cell = sampleCell(sample, geometry: geometry, cameraHeight: 2.32)
                guard cell.glyph != 0 else { continue }
                let shade = max(1, cell.shade)
                batches[shade].glyphs.append(glyphs[cell.glyph])
                batches[shade].positions.append(CGPoint(x: screenX, y: screenY + baseline))
            }
        }

        for i in batches.indices where !batches[i].glyphs.isEmpty {
            context.setFillColor(colors[i])
            CTFontDrawGlyphs(font, batches[i].glyphs, batches[i].positions, batches[i].glyphs.count, context)
        }

        if let weather {
            weatherArtwork.draw(in: context, width: width, height: height, time: time,
                                weather: weather, brightness: settings.brightness, theme: settings.theme)
        }
        drawStatus(in: context, width: width, height: height, settings: settings, weather: liveWeather)
    }

    private func drawStatus(in context: CGContext, width: Double, height: Double,
                            settings: OceanSettings, weather: WeatherSnapshot?) {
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
                cachedClockLine = nil
            }
            if cachedClockLine == nil || cachedClockSize != size || cachedClockBrightness != settings.brightness {
                let color = settings.theme == .midnight
                    ? statusColor(0.48, 0.79, 0.87, brightness: settings.brightness)
                    : settings.theme.shade(0.86, brightness: settings.brightness)
                cachedClockLine = makeLine(cachedClock, size: size, color: color)
                cachedClockSize = size
                cachedClockBrightness = settings.brightness
            }
            guard let line = cachedClockLine else { return }
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            drawLine(line, in: context, x: (width - lineWidth) / 2,
                     centerY: height * (weather != nil ? 0.905 : (hasBattery ? 0.894 : 0.865)))
        }

        if let battery, hasBattery {
            drawBattery(battery, in: context, width: width,
                        centerY: height * (settings.showClock ? (weather != nil ? 0.845 : 0.827) : (weather != nil ? 0.9 : 0.865)),
                        size: max(4.5, min(15, size * 0.32)), brightness: settings.brightness)
        }
        if let weather {
            let labelSize = max(4.5, min(12, width / 100))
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
            guard let line = cachedWeatherLine else { return }
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            let y = settings.showClock && hasBattery ? 0.792 : (settings.showClock || hasBattery ? 0.825 : 0.865)
            drawLine(line, in: context, x: (width - lineWidth) / 2, centerY: height * y)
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
