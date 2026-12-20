import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct OpenMeteoClient: Sendable {
    private let session: URLSession = .shared

    func forecast(for city: WeatherCity) async throws -> WeatherForecast {
        let variables = [
            "temperature_2m", "apparent_temperature", "wind_speed_10m", "wind_gusts_10m",
            "precipitation_probability", "rain", "uv_index", "weather_code"
        ]
        let data = try await get(
            host: "api.open-meteo.com", path: "/v1/forecast",
            query: [
                .init(name: "latitude", value: String(city.latitude)),
                .init(name: "longitude", value: String(city.longitude)),
                .init(name: "current", value: variables.filter { $0 != "precipitation_probability" }.joined(separator: ",")),
                .init(name: "minutely_15", value: "rain"),
                .init(name: "hourly", value: variables.joined(separator: ",")),
                .init(name: "temperature_unit", value: "celsius"),
                .init(name: "wind_speed_unit", value: "kmh"),
                .init(name: "precipitation_unit", value: "mm"),
                .init(name: "timezone", value: "auto"),
                .init(name: "timeformat", value: "unixtime"),
                .init(name: "forecast_days", value: "3")
            ]
        )
        return try Self.decodeForecast(data, city: city, fetchedAt: .now)
    }

    func searchCities(for name: String) async throws -> [WeatherCity] {
        let data = try await get(
            host: "geocoding-api.open-meteo.com", path: "/v1/search",
            query: [
                .init(name: "name", value: name), .init(name: "count", value: "12"),
                .init(name: "language", value: "zh"), .init(name: "format", value: "json")
            ]
        )
        return try JSONDecoder().decode(GeocodingResponse.self, from: data).results?.map(\.city) ?? []
    }

    static func decodeForecast(_ data: Data, city: WeatherCity, fetchedAt: Date) throws -> WeatherForecast {
        let wire = try JSONDecoder().decode(ForecastResponse.self, from: data)
        guard TimeZone(identifier: wire.timezone) != nil else { throw ClientError.invalidForecast }
        let hourly = wire.hourly
        var hours: [WeatherHour] = []
        for (index, timestamp) in hourly.time.enumerated() {
            guard let temperature = hourly.temperature.value(at: index), (-150...100).contains(temperature),
                  let apparent = hourly.apparent.value(at: index), (-150...100).contains(apparent),
                  let speed = hourly.wind.value(at: index), (0...500).contains(speed) else { continue }
            let gust = hourly.gust?.value(at: index).flatMap { (0...600).contains($0) ? $0 : nil } ?? speed
            hours.append(WeatherHour(
                date: Date(timeIntervalSince1970: TimeInterval(timestamp)), temperature: temperature,
                apparentTemperature: apparent, windSpeed: speed, windGust: gust,
                rainChance: hourly.rainChance?.value(at: index).flatMap { (0...100).contains($0) ? $0 : nil },
                rainAmount: hourly.rain?.value(at: index).flatMap { $0 >= 0 && $0.isFinite ? $0 : nil },
                uvIndex: hourly.uv?.value(at: index).flatMap { (0...30).contains($0) ? $0 : nil },
                conditionCode: hourly.code?.value(at: index)
            ))
        }
        guard !hours.isEmpty else { throw ClientError.invalidForecast }
        var result = WeatherForecast(city: city, timeZoneIdentifier: wire.timezone, fetchedAt: fetchedAt, hours: hours)
        if let current = wire.current, let time = current["time"],
           let temp = current["temperature_2m"], (-150...100).contains(temp),
           let apparent = current["apparent_temperature"], (-150...100).contains(apparent),
           let speed = current["wind_speed_10m"], (0...500).contains(speed),
           let code = current["weather_code"].flatMap({ Int(exactly: $0) }) {
            let date = Date(timeIntervalSince1970: time)
            if (0..<OutfitSnapshot.observationLifetime).contains(fetchedAt.timeIntervalSince(date)) {
                result.observation = WeatherHour(
                    date: date, temperature: temp, apparentTemperature: apparent, windSpeed: speed,
                    windGust: current["wind_gusts_10m"].flatMap { (0...600).contains($0) ? $0 : nil } ?? speed,
                    rainChance: nil, rainAmount: current["rain"], uvIndex: current["uv_index"], conditionCode: code
                )
            }
        }
        if let minutes = wire.minutely_15 {
            let intervals = zip(minutes.time, minutes.rain).compactMap { time, rain -> (Date, Bool)? in
                guard let rain else { return nil }
                // Open-Meteo accumulates rain over the preceding 15-minute interval.
                let start = Date(timeIntervalSince1970: time - 900)
                return (start, rain >= 0.1)
            }
            result.nextRain = WeatherForecast.upcomingRain(in: intervals, duration: 900, now: fetchedAt,
                                                          alreadyWet: result.observation?.isRaining == true)
        }
        return result
    }

    private func get(host: String, path: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = query
        guard let url = components.url else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw ClientError.unavailable
        }
        return data
    }

    private enum ClientError: LocalizedError {
        case unavailable, invalidForecast

        var errorDescription: String? {
            switch self {
            case .unavailable: "天气服务暂时无法连接。"
            case .invalidForecast: "天气服务没有返回可用的逐小时预报。"
            }
        }
    }

    private struct GeocodingResponse: Decodable {
        struct Place: Decodable {
            let id: Int
            let name: String
            let admin1: String?
            let admin2: String?
            let country: String?
            let countryCode: String?
            let timeZoneIdentifier: String?
            let latitude: Double
            let longitude: Double

            enum CodingKeys: String, CodingKey {
                case id, name, admin1, admin2, country, latitude, longitude
                case countryCode = "country_code"
                case timeZoneIdentifier = "timezone"
            }

            var city: WeatherCity {
                let parent = countryCode == "CN" && name.hasSuffix("区") ? admin2 : nil
                return WeatherCity(
                    id: id, name: name, region: admin1, country: country, latitude: latitude, longitude: longitude,
                    parentCity: parent, countryCode: countryCode, timeZoneIdentifier: timeZoneIdentifier
                )
            }
        }

        let results: [Place]?
    }

    private struct ForecastResponse: Decodable {
        let timezone: String
        let hourly: HourlyResponse
        let current: [String: Double]?
        let minutely_15: Minutes?

        struct Minutes: Decodable {
            let time: [Double]
            let rain: [Double?]
        }

        enum CodingKeys: String, CodingKey { case timezone, hourly, current, minutely_15 }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            timezone = try container.decode(String.self, forKey: .timezone)
            hourly = try container.decode(HourlyResponse.self, forKey: .hourly)
            current = try? container.decode([String: Double?].self, forKey: .current).compactMapValues { $0 }
            minutely_15 = try? container.decode(Minutes.self, forKey: .minutely_15)
        }
    }

    private struct HourlyResponse: Decodable {
        let time: [Int64]
        let temperature: [Double?]
        let apparent: [Double?]
        let wind: [Double?]
        let gust: [Double?]?
        let rainChance: [Int?]?
        let rain: [Double?]?
        let uv: [Double?]?
        let code: [Int?]?

        enum CodingKeys: String, CodingKey {
            case time, rain
            case temperature = "temperature_2m"
            case apparent = "apparent_temperature"
            case wind = "wind_speed_10m"
            case gust = "wind_gusts_10m"
            case rainChance = "precipitation_probability"
            case uv = "uv_index"
            case code = "weather_code"
        }
    }
}

private extension Array {
    func value<Value>(at index: Int) -> Value? where Element == Value? {
        indices.contains(index) ? self[index] : nil
    }
}
