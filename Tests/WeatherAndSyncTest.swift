import AppKit
import CoreGraphics

@main
struct WeatherAndSyncTest {
    static func main() throws {
        checkChristmasOverlay()
        try checkFestivalCalendar()
        try checkRainVisibility()
        var shower = OceanAtmosphere.rain.snapshot!
        let offlineSlope = WeatherArtwork.rainSlope(wind: shower.crosswind, depth: 0.5)
        precondition(offlineSlope > 0 && offlineSlope < 0.88)
        shower.windDirection = 90
        precondition(WeatherArtwork.rainSlope(wind: shower.crosswind, depth: 0.5) == -offlineSlope)
        shower.windDirection = 270
        precondition(WeatherArtwork.rainSlope(wind: shower.crosswind, depth: 0.5) == offlineSlope)
        shower.windDirection = 0
        precondition(WeatherArtwork.rainSlope(wind: shower.crosswind, depth: 0.5) == 0)
        precondition(WeatherArtwork.rainSlope(wind: 150, depth: 0) == 0.88)
        for x in [0.17, 0.83] {
            precondition(WeatherArtwork.moonTransmission(x: x, y: 0.90, time: 0, cover: 0) == 1)
            let dim = WeatherArtwork.moonTransmission(x: x, y: 0.90, time: 0, cover: 80)
            let shifted = WeatherArtwork.moonTransmission(x: x, y: 0.90, time: 13, cover: 80)
            precondition(dim > 0 && dim < 1 && abs(shifted - dim) > 0.05)
        }
        let legacy = Data(#"{"speed":0.8,"glyphSize":1.2,"brightness":0.9,"showClock":true,"useTwelveHourClock":true,"showBattery":true}"#.utf8)
        let migrated = try JSONDecoder().decode(OceanSettings.self, from: legacy)
        precondition(migrated.events == .legacy, "Upgrades keep the original ocean")
        precondition(migrated.showClock && migrated.useTwelveHourClock && migrated.showBattery)
        precondition(!migrated.dynamicWeather && migrated.syncMonitors && migrated.energySaver)
        precondition(migrated.theme == .midnight && migrated.atmosphere == .classic)
        precondition(migrated.sky == .classic && migrated.clock == ClockCustomization())
        precondition(migrated.statusDisplay == "all")
        var enabled = migrated
        enabled.statusDisplay = "external"
        precondition(enabled.showsStatus(on: "external", connected: ["main", "external"]))
        precondition(!enabled.showsStatus(on: "main", connected: ["main", "external"]))
        precondition(enabled.showsStatus(on: "main", connected: ["main"]))
        precondition(!enabled.showsStatus(on: "second", connected: ["main", "second"]))
        precondition(OceanSettings(statusDisplay: "primary").showsStatus(on: "second", connected: ["second", "main"]))
        precondition(migrated.showsStatus(on: "second", connected: ["main", "second"]))
        enabled.dynamicWeather = true
        precondition(!enabled.validated().dynamicWeather)
        enabled.weatherLocation = WeatherLocation(name: "Test city", latitude: 13.75, longitude: 100.5)
        enabled.sky = .automatic
        enabled.clock = ClockCustomization(seconds: false, date: true, size: 1.25, position: .right, style: .minimal, color: .white)
        let roundTrip = try JSONDecoder().decode(OceanSettings.self, from: JSONEncoder().encode(enabled))
        precondition(roundTrip == enabled && roundTrip.validated().dynamicWeather)

        let fixtures: [(Int, WeatherKind)] = [(0, .clear), (3, .cloudy), (45, .fog),
                                              (61, .rain), (73, .snow), (95, .storm)]
        let settings = OceanSettings(showClock: false, showBattery: false)
        for (code, kind) in fixtures {
            let weather = WeatherSnapshot(temperature: 24, windSpeed: 22, cloudCover: 80,
                                          precipitation: 1, code: code, isDay: false)
            precondition(weather.kind == kind && weather.waveHeight >= 1)
            let first = render(time: 123456.75, settings: settings, weather: weather)
            let second = render(time: 123456.75, settings: settings, weather: weather)
            let next = render(time: 123457.75, settings: settings, weather: weather)
            precondition(first == second, "A shared phase must render the same scene in independent instances")
            precondition(first != next, "An advancing phase must animate the scene")
        }

        let old = try JSONDecoder().decode(OceanSettings.self, from: Data(#"{"dynamicWeather":true,"weatherLocation":{"name":"Test city","latitude":13.75,"longitude":100.5},"theme":"unknown"}"#.utf8))
        precondition(old.dynamicWeather && old.weatherLocation?.name == "Test city" && old.theme == .midnight)
        for preset in OceanPreset.allCases {
            let selected = preset.applying(to: enabled)
            precondition(OceanPreset.matching(selected) == preset)
            precondition(selected.weatherLocation == enabled.weatherLocation && selected.showClock == enabled.showClock)
            precondition(selected.syncMonitors == enabled.syncMonitors && selected.energySaver == enabled.energySaver)
            precondition(!selected.dynamicWeather && selected.sky == enabled.sky && selected.clock == enabled.clock)
            let stored = try JSONDecoder().decode(OceanSettings.self, from: JSONEncoder().encode(selected))
            precondition(stored == selected)
        }
        let baseline = render(time: 27, settings: settings, weather: nil)
        var images = Set<Data>()
        for theme in OceanTheme.allCases {
            var themed = settings
            themed.theme = theme
            let image = render(time: 27, settings: themed, weather: nil)
            precondition(images.insert(image).inserted, "Each theme must have a distinct render")
        }
        precondition(migrated.rainAmount == 1 && migrated.foamAmount == 1 && migrated.reflectionAmount == 1)
        var tuned = settings
        tuned.rainAmount = 0
        tuned.foamAmount = 0.35
        tuned.reflectionAmount = 1.5
        let restored = try JSONDecoder().decode(OceanSettings.self, from: JSONEncoder().encode(tuned))
        precondition(restored == tuned)
        tuned.foamAmount = 2
        tuned.rainAmount = -1
        precondition(tuned.validated().foamAmount == 1.5 && tuned.validated().rainAmount == 0)
        let squall = OceanAtmosphere.storm.snapshot!
        func stormImage(_ options: OceanSettings) -> Data {
            render(time: 27, settings: options, weather: squall)
        }
        let originalStorm = stormImage(settings)
        var effect = settings
        effect.rainAmount = 0
        precondition(originalStorm != stormImage(effect))
        effect = settings
        effect.foamAmount = 0
        precondition(originalStorm != stormImage(effect))
        effect = settings
        effect.reflectionAmount = 0
        precondition(originalStorm != stormImage(effect))
        precondition(OceanRenderer.projectedWind(-48) == -1 && OceanRenderer.projectedWind(24) == 0.5)
        var east = squall
        east.windDirection = 90
        var west = squall
        west.windDirection = 270
        var waterOnly = settings
        waterOnly.rainAmount = 0
        let westFrame = render(time: 27, settings: waterOnly, weather: west)
        let eastFrame = render(time: 27, settings: waterOnly, weather: east)
        precondition(westFrame.prefix(640 * 80 * 4) != eastFrame.prefix(640 * 80 * 4))
        precondition(westFrame.suffix(640 * 180 * 4) != eastFrame.suffix(640 * 180 * 4))
        let cloud = WeatherArtwork.moonTransmission(x: 0.84, y: 0.94, time: 0, cover: 80)
        let moving = WeatherArtwork.moonTransmission(x: 0.94, y: 0.94, time: 0, cover: 80, offset: 0.10)
        precondition(abs(cloud - moving) < 0.000001)
        var rainy = settings
        rainy.atmosphere = .rain
        precondition(render(time: 27, settings: rainy, weather: nil) != baseline)
        rainy.dynamicWeather = true
        rainy.weatherLocation = enabled.weatherLocation
        precondition(render(time: 27, settings: rainy, weather: nil) == baseline)
        let staticRain = OceanPreset.rainyOcean.applying(to: settings)
        precondition(staticRain.atmosphere == .rain && staticRain.theme == .deepOcean)
        precondition(WeatherService.shared.snapshot(enabled: false, location: enabled.weatherLocation) == nil)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func dateAt(_ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour))!
        }
        precondition(SkyMode.automatic.lighting(at: dateAt(6), calendar: calendar)?.title == "Sunrise")
        precondition(SkyMode.automatic.lighting(at: dateAt(12), calendar: calendar)?.daylight == 1)
        precondition(SkyMode.automatic.lighting(at: dateAt(18), calendar: calendar)?.title == "Sunset")
        precondition(SkyMode.automatic.lighting(at: dateAt(0), calendar: calendar)?.moonOpacity == 1)
        precondition(SkyMode.classic.lighting(at: dateAt(12)) == nil)
        let night = SkyLighting.at(hour: 0)
        for minute in 0..<1440 {
            let sky = SkyLighting.at(hour: Double(minute) / 60)
            if sky.sunOpacity > 0 && sky.moonlight > 0 {
                precondition(abs(sky.moonX - sky.sunX) > 0.45)
            }
            guard sky.moonlight > 0 else { continue }
            let next = SkyLighting.at(hour: Double(minute + 1) / 60)
            precondition(abs(next.moonX - sky.moonX) < 0.002 && abs(next.moonY - sky.moonY) < 0.001)
            precondition(sky.moonY > SkyLighting.horizon && sky.moonY + 0.043 < 1)
        }
        let evening = SkyLighting.at(hour: 19 + 31.0 / 60)
        precondition(evening.moonX < 0.25 && evening.sunX > 0.8)
        var lunarScene = settings
        lunarScene.showClock = false
        lunarScene.showBattery = false
        lunarScene.sky = .automatic
        func localHour(_ hour: Int) -> Date {
            Calendar.autoupdatingCurrent.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour))!
        }
        let rising = render(time: 27, settings: lunarScene, weather: nil, date: localHour(21), showStatus: false)
        let setting = render(time: 27, settings: lunarScene, weather: nil, date: localHour(3), showStatus: false)
        precondition(rising.suffix(640 * 240 * 4) != setting.suffix(640 * 240 * 4))
        precondition(night.visibility(cloudCover: 95) < night.visibility(cloudCover: 0))
        precondition(night.moonlight == 1 && night.sunOpacity == 0)
        let dusk = SkyLighting.at(hour: 18)
        precondition(dusk.sunOpacity > dusk.moonlight)
        // A horizontal facet returns a distant source to the mirrored camera ray.
        // Tilting the same facet must reduce the glint even at the identical pixel.
        let ray = SkyLighting.direction(x: dusk.sunX, y: dusk.sunY, aspect: 1.6)
        let view = OceanRGB(-ray.x, ray.y, -ray.z)
        let source = OceanRenderer.IncidentLight(direction: ray, power: 1, roughness: 0.145)
        let facing = OceanRGB(0, 1, 0)
        let aligned = source.glint(normal: facing, view: view, facing: ray.y)
        let tilted = OceanRGB(0.6, 0.8, 0)
        let offAxis = source.glint(normal: tilted, view: view, facing: (view * tilted).sum())
        precondition(aligned > 0 && aligned > offAxis)
        precondition(source.glint(normal: facing, view: view, facing: -1) == 0)
        precondition(source.glint(normal: -facing, view: view, facing: 1) == 0)
        precondition(SkyLighting.direction(x: 0.5, y: SkyLighting.horizon, aspect: 2) == OceanRGB(0, 0, 1))
        var clear = settings
        clear.sky = .dusk
        let alignedWater = render(time: 27, settings: clear, weather: nil, date: dateAt(18))
        clear.sky = .dawn
        let oppositeWater = render(time: 27, settings: clear, weather: nil, date: dateAt(6))
        precondition(alignedWater.suffix(640 * 240 * 4) != oppositeWater.suffix(640 * 240 * 4))
        clear.theme = .monochrome
        let mono = [UInt8](render(time: 27, settings: clear, weather: nil, date: dateAt(6)))
        for i in stride(from: 0, to: mono.count, by: 4) {
            precondition(mono[i] == mono[i + 1] && mono[i] == mono[i + 2], "Monochrome must stay neutral")
        }
        precondition(SkyLighting.at(hour: 24) == night)
        for minute in 300..<1200 {
            let x = SkyLighting.at(hour: Double(minute) / 60).sunX
            let next = SkyLighting.at(hour: Double(minute + 1) / 60).sunX
            precondition(next >= x && next - x < 0.001)
        }
        var sceneWithClock = enabled
        sceneWithClock.clock.position = .center
        let hidden = render(time: 27, settings: sceneWithClock, weather: nil, date: dateAt(0), showStatus: false)
        var bare = sceneWithClock
        bare.showClock = false
        bare.showBattery = false
        precondition(hidden == render(time: 27, settings: bare, weather: nil, date: dateAt(0)))
        precondition(hidden != render(time: 27, settings: sceneWithClock, weather: nil, date: dateAt(0)))
        // Suppression must keep the same water, even with a right-aligned clock and a live forecast.
        let forecast = WeatherSnapshot(temperature: 17, windSpeed: 6, cloudCover: 8, precipitation: 0, code: 0, isDay: false)
        let waterA = render(time: 27, settings: enabled, weather: forecast, date: dateAt(0), showStatus: false)
        let waterB = render(time: 27, settings: enabled, weather: forecast, date: dateAt(0))
        precondition(waterA.suffix(640 * 150 * 4) == waterB.suffix(640 * 150 * 4))
        precondition(waterA != waterB)
        // Reuse a single renderer while the number of light sources and palettes change.
        let bitmap = CGContext(data: nil, width: 480, height: 300, bitsPerComponent: 8, bytesPerRow: 480 * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let renderer = OceanRenderer(batteryReader: { nil })
        for theme in OceanTheme.allCases {
            var draft = settings
            draft.theme = theme
            for scene in [SkyMode.night, .dawn, .day, .dusk, .night, .classic] {
                draft.sky = scene
                renderer.draw(in: bitmap, bounds: CGRect(x: 0, y: 0, width: 480, height: 300),
                              time: 10, settings: draft, date: dateAt(18))
            }
        }
        var skies = Set<Data>()
        for sky in [SkyMode.classic, .dawn, .day, .dusk, .night] {
            var scene = settings
            scene.sky = sky
            precondition(skies.insert(render(time: 27, settings: scene, weather: nil, date: dateAt(12))).inserted, "Distinct sky scenes must have distinct renders")
        }
        var custom = settings
        custom.showClock = true
        custom.clock = enabled.clock
        custom.sky = .dusk
        let clockRender = render(time: 27, settings: custom, weather: nil, date: dateAt(12))
        precondition(clockRender == render(time: 27, settings: custom, weather: nil, date: dateAt(12)))
        custom.clock.position = .left
        precondition(clockRender != render(time: 27, settings: custom, weather: nil, date: dateAt(12)))
        custom.clock.position = .center
        custom.clock.seconds = true
        custom.clock.style = .classic
        precondition(clockRender != render(time: 27, settings: custom, weather: nil, date: dateAt(12)))
        custom.clock.size = 99
        precondition(custom.validated().clock.size == ClockCustomization.sizeRange.upperBound)
        print("PASS: wind, rain, foam, reflections, settings migration, weather classification, deterministic synchronized animation, themes, presets, dynamic sky, reflections, display routing, and clock customization")

        if CommandLine.arguments.contains("--live") {
            try liveWeatherCheck()
        }
    }

    private static func render(time: Double, settings: OceanSettings, weather: WeatherSnapshot?, date: Date = Date(timeIntervalSince1970: 1_700_000_000), showStatus: Bool = true) -> Data {
        let width = 640
        let height = 400
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        OceanRenderer(batteryReader: { nil }).draw(in: context, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                                                    time: time, settings: settings, weather: weather, date: date, showStatus: showStatus)
        return Data(bytes: context.data!, count: width * height * 4)
    }

    private static func checkRainVisibility() throws {
        let width = 640, height = 400
        let storm = OceanAtmosphere.storm.snapshot!
        let artwork = WeatherArtwork()
        func frame(hiddenAtHit: Bool, hiddenNow: Bool, tilt: Double = 0) -> Data {
            let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            var hits = 0
            artwork.draw(in: ctx, width: Double(width), height: Double(height), time: 7.5,
                         weather: storm, brightness: 1, theme: .midnight) { _, flatY, _, atHit in
                if atHit { hits += 1 }
                let hidden = atHit ? hiddenAtHit : hiddenNow
                return RainSurface(y: flatY, tilt: tilt, crest: hidden ? flatY + 0.1 : -1)
            }
            precondition(hits > 0)
            return Data(bytes: ctx.data!, count: width * height * 4)
        }
        let visible = frame(hiddenAtHit: false, hiddenNow: false)
        let blocked = frame(hiddenAtHit: true, hiddenNow: false)
        precondition(visible != blocked, "Visible hits should produce ripples")
        precondition(blocked == frame(hiddenAtHit: false, hiddenNow: true),
                     "A nearer crest must hide the ripple even after a visible hit")
        precondition(visible != frame(hiddenAtHit: false, hiddenNow: false, tilt: 0.9))
    }

    private static func liveWeatherCheck() throws {
        var locations: Result<[WeatherLocation], Error>?
        WeatherAPI.search("Bangkok") { locations = $0 }
        wait { locations != nil }
        guard let locations else { throw URLError(.timedOut) }
        let matches = try locations.get()
        guard let city = matches.first(where: { $0.name.contains("Thailand") }) else {
            throw URLError(.cannotParseResponse)
        }
        var forecast: Result<WeatherSnapshot, Error>?
        WeatherAPI.forecast(city) { forecast = $0 }
        wait { forecast != nil }
        guard let forecast else { throw URLError(.timedOut) }
        let actual = try forecast.get()
        print("PASS: live city lookup and weather forecast — \(actual.statusText)")
    }

    private static func wait(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(22)
        while !condition() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }
}

extension WeatherAndSyncTest {
    // Hold wall time and animation phase fixed. Compare with the ordinary
    // display at that same instant, including the pixels between HUD glyphs.
    private static func checkChristmasOverlay() {
        let width = 790, height = 500
        var settings = OceanSettings.standard
        settings.events.automatic = false
        settings.showClock = true
        settings.showBattery = true
        settings.sky = .classic
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let renderer = OceanRenderer(batteryReader: { BatteryStatus(percentage: 77, state: .charging) })
        func snapshot(_ second: Double? = nil, status: Bool = true) -> Data {
            renderer.draw(in: context, bounds: bounds, time: 4, settings: settings, date: date,
                          showStatus: status, previewEvent: second.map { OceanEvent.christmas.preview(at: $0) })
            return Data(bytes: context.data!, count: width * height * 4)
        }
        for position in ClockPosition.allCases {
            settings.clock.position = position
            settings.clock.date = position != .center
            let background = snapshot(status: false)
            let ordinary = snapshot()
            // Locate the real status block via a render without status. Do not
            // duplicate the layout formula being tested.
            var left = width, right = 0, first = height, last = 0
            for row in 0..<(height / 4) {
                for col in 0..<width {
                    let i = (row * width + col) * 4
                    if ordinary[i] != background[i] || ordinary[i + 1] != background[i + 1] ||
                        ordinary[i + 2] != background[i + 2] {
                        first = min(first, row)
                        last = max(last, row)
                        left = min(left, col)
                        right = max(right, col)
                    }
                }
            }
            precondition(right > left && last - first > 14)
            for t in [0.0, 3.0, 5.0, 7.25, 9.0, 10.5, 12.5, 14.5, 16.0, 17.75] {
                let flying = snapshot(t)
                for row in first...last {
                    let start = (row * width + left) * 4
                    let end = (row * width + right + 1) * 4
                    precondition(flying[start..<end] == ordinary[start..<end],
                                 "Christmas artwork moved or covered the clock/battery at \(t)")
                }
            }
            precondition(snapshot(0) == ordinary && snapshot(18) == ordinary)
        }
        settings.clock.position = .center
        // Adding the clock must not change the flight projection on the left.
        let unobscured = snapshot(5, status: false)
        let pass = snapshot(5)
        for row in 0..<(height / 4) {
            let start = row * width * 4
            let end = start + (width / 4) * 4
            precondition(pass[start..<end] == unobscured[start..<end])
        }
        precondition(pass != snapshot(9) && pass == snapshot(5))
        precondition(snapshot(10, status: false) != snapshot(10))
        print("PASS: Christmas never moves or paints over the clock, date or battery")
    }

    private static func checkFestivalCalendar() throws {
        let zone = TimeZone(identifier: "Asia/Bangkok")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func local(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ sec: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: month == 1 ? 2027 : 2026, month: month, day: day,
                                               hour: hour, minute: minute, second: sec))!
        }
        var timeline = EventTimeline()
        let active = EventPreferences()
        func frame(_ date: Date, _ prefs: EventPreferences = EventPreferences()) -> FestivalFrame? {
            OceanEvent.scheduled(at: date, preferences: prefs, timeZone: zone)
        }
        let eve = local(12, 24, 18, 0)
        let midnight = local(1, 1, 0, 0)
        precondition(OceanSettings.standard.events.automatic)
        precondition(frame(eve.addingTimeInterval(-0.01)) == nil)
        precondition(frame(eve)?.art == .sleigh && frame(eve.addingTimeInterval(17.95)) != nil)
        precondition(frame(eve.addingTimeInterval(18)) == nil)
        precondition(frame(eve.addingTimeInterval(240))?.seconds == 0)
        precondition(frame(local(12, 25, 0, 0))?.art == .sleigh)
        precondition(frame(local(12, 25, 6, 0)) == nil)
        precondition(frame(local(12, 25, 18, 0))?.art == .sleigh)
        precondition(frame(local(12, 26, 6, 0)) == nil)
        precondition(frame(local(12, 31, 23, 54, 59)) == nil)
        precondition(frame(local(12, 31, 23, 55))?.art == .fireworks)
        precondition(frame(midnight.addingTimeInterval(-0.5))?.seconds == -0.5)
        precondition(frame(midnight) == OceanEvent.newYear.preview(at: 5))
        precondition(frame(midnight.addingTimeInterval(0.75))?.seconds == 0.75)
        precondition(frame(local(1, 1, 0, 9, 40))?.art == .fireworks)
        precondition(frame(local(1, 1, 0, 15)) == nil)
        precondition(frame(midnight, .legacy) == nil)
        for time in [-300.0, -51.24, -0.25, 0, 0.42, 1.92, 17, 28, 300, 900, 0] {
            let instant = midnight.addingTimeInterval(time)
            let resolved = timeline.frame(at: instant, preferences: active, zone: zone)
            let reference = frame(instant)
            precondition(resolved?.art == reference?.art)
            precondition(abs((resolved?.seconds ?? 0) - (reference?.seconds ?? 0)) < 0.00001)
        }
        precondition(timeline.frame(at: midnight, preferences: active, zone: TimeZone(secondsFromGMT: 0)!) == nil)
        let stable = frame(midnight.addingTimeInterval(28))
        let alternate = frame(midnight.addingTimeInterval(44))
        precondition(stable?.variation != alternate?.variation && stable?.seconds == alternate?.seconds)
        let muted = EventPreferences(disabled: ["new-year"])
        precondition(timeline.frame(at: midnight, preferences: muted, zone: zone) == nil)
        precondition(frame(eve, EventPreferences(disabled: ["christmas"])) == nil)
        precondition(frame(midnight, EventPreferences(disabled: ["new-year"])) == nil)
        precondition(OceanEvent.scheduled(at: midnight, preferences: active, timeZone: TimeZone(secondsFromGMT: 0)!) == nil)
        let special = OceanEvent(id: "one-off", name: "One-off", schedule: "2027", description: "Test flight", month: 1, day: 1, hour: 0,
                                 year: 2027, duration: 18, priority: 90, art: .sleigh,
                                 cues: [.init(start: 0, end: 18, interval: 18, length: 18)], previewStart: 0)
        precondition(OceanEvent.scheduled(at: midnight, preferences: active, timeZone: zone,
                                         rules: [.newYear, special])?.art == .sleigh)
        precondition(special.frame(at: local(1, 1, 0, 0).addingTimeInterval(365 * 86400), calendar: calendar) == nil)
        var options = OceanSettings.standard
        options.events.disabled = ["christmas", "future-rule"]
        let stored = try JSONEncoder().encode(options)
        let restored = try JSONDecoder().decode(OceanSettings.self, from: stored)
        precondition(restored.validated().events == options.events)
        let stamp = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, second: 1))!
        options.showClock = false
        options.showBattery = false
        let scheduled = render(time: 42, settings: options, weather: nil, date: stamp)
        precondition(scheduled == render(time: 42, settings: options, weather: nil, date: stamp, showStatus: false))
        options.reflectionAmount = 0
        let noGlare = render(time: 42, settings: options, weather: nil, date: stamp)
        precondition(noGlare.prefix(640 * 92 * 4) == scheduled.prefix(640 * 92 * 4))
        precondition(noGlare.suffix(640 * 250 * 4) != scheduled.suffix(640 * 250 * 4))
        options.events.automatic = false
        let plain = render(time: 42, settings: options, weather: nil, date: stamp)
        precondition(plain.suffix(640 * 250 * 4) == noGlare.suffix(640 * 250 * 4))
        precondition(plain != noGlare)
        print("PASS: local holiday schedule, midnight, priority, migration, reflection and display sync")
    }
}
