import Foundation

struct WeatherLocation: Codable, Equatable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double

    var isValid: Bool {
        !name.isEmpty && latitude.isFinite && longitude.isFinite &&
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

enum WeatherKind: String, CaseIterable, Sendable {
    case clear, cloudy, fog, rain, snow, storm

    var title: String {
        switch self {
        case .clear: return "Clear"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .rain: return "Rain"
        case .snow: return "Snow"
        case .storm: return "Thunderstorm"
        }
    }
}

/// An offline scene selected by the user. It supplies visual parameters only;
/// no simulated temperature or forecast attribution is shown for these scenes.
enum OceanAtmosphere: String, Codable, CaseIterable {
    case classic, clearNight, cloudy, fog, rain, snow, storm

    var title: String {
        switch self {
        case .classic: return "Classic sky"
        case .clearNight: return "Clear night"
        case .cloudy: return "Cloud banks"
        case .fog: return "Fog"
        case .rain: return "Rain"
        case .snow: return "Snow"
        case .storm: return "Thunderstorm"
        }
    }

    var snapshot: WeatherSnapshot? {
        let conditions: (Int, Double, Double, Double)
        switch self {
        case .classic: return nil
        case .clearNight: conditions = (0, 7, 8, 0)
        case .cloudy: conditions = (3, 12, 82, 0)
        case .fog: conditions = (45, 5, 55, 0)
        case .rain: conditions = (63, 24, 90, 1.8)
        case .snow: conditions = (73, 12, 70, 0.7)
        case .storm: conditions = (95, 48, 100, 4.7)
        }
        return WeatherSnapshot(temperature: 0, windSpeed: conditions.1,
                               cloudCover: conditions.2, precipitation: conditions.3,
                               code: conditions.0, isDay: false)
    }
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    let temperature: Double
    let windSpeed: Double
    let cloudCover: Double
    let precipitation: Double
    let code: Int
    let isDay: Bool
    var windDirection: Double? = nil

    // Meteorological bearings describe where the wind comes from. Screen right is east.
    var crosswind: Double {
        guard let windDirection else { return windSpeed }
        return -windSpeed * sin(windDirection * .pi / 180)
    }

    var kind: WeatherKind {
        switch code {
        case 0, 1: return .clear
        case 2, 3: return .cloudy
        case 45, 48: return .fog
        case 51...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95...99: return .storm
        default: return cloudCover >= 50 ? .cloudy : .clear
        }
    }

    var waveHeight: Double {
        let wind = min(1, max(0, (windSpeed - 8) / 45))
        let extra = kind == .storm ? 0.24 : 0
        return min(1.65, 1 + wind * 0.40 + extra)
    }

    var oceanBrightness: Double {
        switch kind {
        case .clear: return 1
        case .cloudy: return 0.87
        case .fog: return 0.76
        case .rain: return 0.89
        case .snow: return 0.92
        case .storm: return 0.82
        }
    }

    var statusText: String {
        "\(kind.title)  ·  \(Int(temperature.rounded()))°C  ·  open-meteo.com"
    }


}

enum WeatherAPI {
    private struct GeocodingResponse: Decodable, Sendable {
        let results: [Place]?
        struct Place: Decodable, Sendable {
            let name: String
            let latitude: Double
            let longitude: Double
            let admin1: String?
            let country: String?

            var location: WeatherLocation {
                var parts = [name]
                if let admin1, !parts.contains(admin1) { parts.append(admin1) }
                if let country, !parts.contains(country) { parts.append(country) }
                return WeatherLocation(name: parts.joined(separator: ", "), latitude: latitude, longitude: longitude)
            }
        }
    }

    private struct ForecastResponse: Decodable, Sendable {
        let current: Current
        struct Current: Decodable, Sendable {
            let temperature_2m: Double
            let wind_speed_10m: Double
            let wind_direction_10m: Double?
            let cloud_cover: Double
            let precipitation: Double
            let weather_code: Int
            let is_day: Int

            var snapshot: WeatherSnapshot {
                WeatherSnapshot(temperature: temperature_2m, windSpeed: wind_speed_10m,
                                cloudCover: cloud_cover, precipitation: precipitation,
                                code: weather_code, isDay: is_day == 1, windDirection: wind_direction_10m)
            }
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    @discardableResult
    static func search(_ query: String, completion: @escaping (Result<[WeatherLocation], Error>) -> Void) -> URLSessionDataTask {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        return request(components.url!, type: GeocodingResponse.self) { result in
            completion(result.map { ($0.results ?? []).map(\.location).filter(\.isValid) })
        }
    }

    @discardableResult
    static func forecast(_ location: WeatherLocation, completion: @escaping (Result<WeatherSnapshot, Error>) -> Void) -> URLSessionDataTask {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(location.latitude)),
            URLQueryItem(name: "longitude", value: String(location.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,wind_speed_10m,wind_direction_10m,cloud_cover,precipitation,weather_code,is_day"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        return request(components.url!, type: ForecastResponse.self) { result in
            completion(result.map { $0.current.snapshot })
        }
    }

    private static func request<T: Decodable & Sendable>(_ url: URL, type: T.Type,
                                               completion: @escaping (Result<T, Error>) -> Void) -> URLSessionDataTask {
        let task = session.dataTask(with: url) { data, response, error in
            let result: Result<T, Error> = Result {
                if let error { throw error }
                guard let response = response as? HTTPURLResponse,
                      (200..<300).contains(response.statusCode), let data else {
                    throw URLError(.badServerResponse)
                }
                return try JSONDecoder().decode(type, from: data)
            }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
    }
}

/// Owned by the screen saver host. All callers and completions use the main queue.
/// Multiple displays share one in-flight request and one current forecast.
final class WeatherService {
    static let shared = WeatherService()

    private struct CacheRecord: Codable {
        let location: WeatherLocation
        let snapshot: WeatherSnapshot
        let fetchedAt: Date
    }

    private let persistCache: Bool

    init(persistCache: Bool = true) {
        self.persistCache = persistCache
    }

    private var cacheURL: URL? {
        guard persistCache else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Midnight ASCII Ocean", isDirectory: true)
            .appendingPathComponent("weather.json")
    }

    private var location: WeatherLocation?
    private var cached: WeatherSnapshot?
    private var lastSuccess: TimeInterval = -.infinity
    private var nextAttempt: TimeInterval = -.infinity
    private var task: URLSessionDataTask?
    private var requestGeneration = 0

    func snapshot(enabled: Bool, location requested: WeatherLocation?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> WeatherSnapshot? {
        let requested = enabled ? requested : nil
        if requested != location {
            task?.cancel()
            task = nil
            requestGeneration += 1
            location = requested
            cached = nil
            lastSuccess = -.infinity
            nextAttempt = -.infinity
            if let requested, let cacheURL,
               let data = try? Data(contentsOf: cacheURL),
               let record = try? JSONDecoder().decode(CacheRecord.self, from: data),
               record.location == requested {
                let elapsed = Date().timeIntervalSince(record.fetchedAt)
                if elapsed >= 0, elapsed <= 2 * 60 * 60 {
                    cached = record.snapshot
                    lastSuccess = now - elapsed
                    nextAttempt = max(now, lastSuccess + 15 * 60)
                }
            }
        }

        guard let requested, requested.isValid else { return nil }
        if task == nil && now >= nextAttempt {
            nextAttempt = now + 120
            requestGeneration += 1
            let generation = requestGeneration
            task = WeatherAPI.forecast(requested) { [weak self] result in
                guard let self, generation == self.requestGeneration else { return }
                self.task = nil
                if case .success(let forecast) = result {
                    self.cached = forecast
                    self.lastSuccess = ProcessInfo.processInfo.systemUptime
                    self.nextAttempt = self.lastSuccess + 15 * 60
                    if let cacheURL = self.cacheURL,
                       let data = try? JSONEncoder().encode(CacheRecord(
                           location: requested, snapshot: forecast, fetchedAt: Date()
                       )) {
                        try? FileManager.default.createDirectory(
                            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
                        )
                        try? data.write(to: cacheURL, options: .atomic)
                    }
                }
            }
        }
        // Keep a recent result through transient failures, then restore the calm ocean.
        return now - lastSuccess <= 2 * 60 * 60 ? cached : nil
    }
}
