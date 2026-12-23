import AppKit
import CoreGraphics

@main
struct WeatherAndSyncTest {
    static func main() throws {
        let legacy = Data(#"{"speed":0.8,"glyphSize":1.2,"brightness":0.9,"showClock":true,"useTwelveHourClock":true,"showBattery":true}"#.utf8)
        let migrated = try JSONDecoder().decode(OceanSettings.self, from: legacy)
        precondition(migrated.showClock && migrated.useTwelveHourClock && migrated.showBattery)
        precondition(!migrated.dynamicWeather && migrated.syncMonitors && migrated.energySaver)
        precondition(migrated.theme == .midnight && migrated.atmosphere == .classic)
        var enabled = migrated
        enabled.dynamicWeather = true
        precondition(!enabled.validated().dynamicWeather)
        enabled.weatherLocation = WeatherLocation(name: "Test city", latitude: 13.75, longitude: 100.5)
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
            precondition(!selected.dynamicWeather)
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
        var rainy = settings
        rainy.atmosphere = .rain
        precondition(render(time: 27, settings: rainy, weather: nil) != baseline)
        rainy.dynamicWeather = true
        rainy.weatherLocation = enabled.weatherLocation
        precondition(render(time: 27, settings: rainy, weather: nil) == baseline)
        let staticRain = OceanPreset.rainyOcean.applying(to: settings)
        precondition(staticRain.atmosphere == .rain && staticRain.theme == .deepOcean)
        precondition(WeatherService.shared.snapshot(enabled: false, location: enabled.weatherLocation) == nil)
        print("PASS: settings migration, weather classification, deterministic synchronized animation, themes, and presets")

        if CommandLine.arguments.contains("--live") {
            try liveWeatherCheck()
        }
    }

    private static func render(time: Double, settings: OceanSettings, weather: WeatherSnapshot?) -> Data {
        let width = 640
        let height = 400
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        OceanRenderer(batteryReader: { nil }).draw(in: context, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                                                    time: time, settings: settings, weather: weather)
        return Data(bytes: context.data!, count: width * height * 4)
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
