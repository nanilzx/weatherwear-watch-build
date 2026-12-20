import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct QWeatherCredentials: Codable, Sendable {
    let host: String
    let key: String

    init(host: String, key: String) throws {
        guard let canonicalHost = Self.canonicalHost(host) else { throw QWeatherError.invalidHost }
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, trimmedKey.utf8.count <= 1024,
              trimmedKey.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw QWeatherError.invalidKey
        }
        self.host = canonicalHost
        self.key = trimmedKey
    }

    static func canonicalHost(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: value.contains("://") ? value : "https://\(value)"),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let host = parts.host?.lowercased(), host.utf8.count <= 253,
              host.range(of: #"^([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+qweatherapi\.com$"#,
                         options: .regularExpression) != nil else { return nil }
        return host
    }
}

enum QWeatherError: LocalizedError {
    case invalidHost, invalidKey, authorization, requestRejected, rateLimit, unavailable, invalidForecast

    var errorDescription: String? {
        switch self {
        case .invalidHost: "请填写和风天气控制台分配的专属 API Host。"
        case .invalidKey: "请填写有效的 API Key。"
        case .authorization: "和风天气验证失败，请检查 API Host、API Key 及接口权限。"
        case .requestRejected: "和风天气未接受预报请求，请检查 API Host 和服务配置。"
        case .rateLimit: "和风天气请求次数达到限制，请稍后刷新。"
        case .unavailable: "暂时无法连接和风天气，请稍后刷新。"
        case .invalidForecast: "和风天气没有返回可用的逐小时预报。"
        }
    }
}

struct QWeatherClient: Sendable {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    func forecast(for city: WeatherCity, credentials: QWeatherCredentials) async throws -> WeatherForecast {
        guard let url = Self.forecastURL(host: credentials.host, city: city) else {
            throw QWeatherError.requestRejected
        }
        async let current = try? Self.current(for: city, credentials: credentials)
        async let rain = try? Self.rain(for: city, credentials: credentials)
        let hourly = try await Self.get(url, credentials: credentials)
        var forecast = try Self.decodeForecast(hourly, city: city, fetchedAt: .now)
        forecast.observation = await current
        if let data = await rain {
            forecast.nextRain = Self.decodeRain(data, at: .now, alreadyWet: forecast.observation?.isRaining == true)
        }
        try Task.checkCancellation()
        return forecast
    }

    private static func get(_ url: URL, credentials: QWeatherCredentials) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue(credentials.key, forHTTPHeaderField: "X-QW-Api-Key")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw QWeatherError.unavailable
        }
        try Task.checkCancellation()
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw QWeatherError.unavailable }
        switch status {
        case 200: return data
        case 401, 403: throw QWeatherError.authorization
        case 400, 404: throw QWeatherError.requestRejected
        case 429: throw QWeatherError.rateLimit
        default: throw QWeatherError.unavailable
        }
    }

    static func forecastURL(host: String, city: WeatherCity) -> URL? {
        guard let host = QWeatherCredentials.canonicalHost(host),
              let grid = grid(for: city) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/weather/v1/hourly/\(grid)"
        components.queryItems = [
            .init(name: "hours", value: "48"),
            .init(name: "localTime", value: "true"),
            .init(name: "lang", value: "zh")
        ]
        return components.url
    }

    static func currentURL(host: String, city: WeatherCity) -> URL? {
        guard let host = QWeatherCredentials.canonicalHost(host), let grid = grid(for: city) else { return nil }
        return URL(string: "https://\(host)/weather/v1/current/\(grid)?localTime=true&lang=zh")
    }

    private static func current(for city: WeatherCity, credentials: QWeatherCredentials) async throws -> WeatherHour? {
        guard let url = currentURL(host: credentials.host, city: city) else { return nil }
        let data = try await get(url, credentials: credentials)
        return decodeCurrent(data, at: .now)
    }

    static func decodeCurrent(_ data: Data, at now: Date) -> WeatherHour? {
        guard let value = try? JSONDecoder().decode(Hour.self, from: data),
              let raw = value.validTime, let (time, _) = ForecastClock().parse(raw),
              (0..<OutfitSnapshot.observationLifetime).contains(now.timeIntervalSince(time)),
              let hour = sample(value, at: time), hour.conditionCode != nil else { return nil }
        return hour
    }

    static func rainURL(host: String, city: WeatherCity) -> URL? {
        guard city.isInMainlandChina, let host = QWeatherCredentials.canonicalHost(host),
              let grid = grid(for: city) else { return nil }
        let location = grid.split(separator: "/").reversed().joined(separator: ",")
        return URL(string: "https://\(host)/v7/minutely/5m?location=\(location)&lang=zh")
    }

    private static func rain(for city: WeatherCity, credentials: QWeatherCredentials) async throws -> Data? {
        guard let url = rainURL(host: credentials.host, city: city) else { return nil }
        return try await get(url, credentials: credentials)
    }

    static func decodeRain(_ data: Data, at now: Date, alreadyWet: Bool = false) -> Date? {
        struct Report: Decodable {
            struct Row: Decodable { let fxTime, precip, type: String }
            let code, updateTime: String
            let minutely: [Row]
        }
        let clock = ForecastClock()
        guard let report = try? JSONDecoder().decode(Report.self, from: data), report.code == "200",
              let (updated, _) = clock.parse(report.updateTime), (0..<1800).contains(now.timeIntervalSince(updated))
        else { return nil }
        let intervals = report.minutely.compactMap { row -> (Date, Bool)? in
            guard let amount = Double(row.precip), amount.isFinite, amount >= 0,
                  let (date, _) = clock.parse(row.fxTime) else { return nil }
            return (date, row.type == "rain" && amount > 0)
        }
        return WeatherForecast.upcomingRain(in: intervals, duration: 300, now: now, alreadyWet: alreadyWet)
    }

    static func grid(for city: WeatherCity) -> String? {
        guard (-90...90).contains(city.latitude), (-180...180).contains(city.longitude) else { return nil }
        let (latitude, longitude) = coordinates(for: city)
        let locale = Locale(identifier: "en_US_POSIX")
        let lat = String(format: "%.2f", locale: locale, latitude)
        let lon = String(format: "%.2f", locale: locale, longitude)
        return "\(lat)/\(lon)"
    }

    static func decodeForecast(_ data: Data, city: WeatherCity, fetchedAt: Date) throws -> WeatherForecast {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw QWeatherError.invalidForecast
        }
        let clock = ForecastClock()
        var seenDates: Set<Date> = []
        let samples = response.hours.compactMap { value -> (hour: WeatherHour, offset: Int)? in
            guard let rawTime = value.forecastTime, let (date, offset) = clock.parse(rawTime),
                  let hour = sample(value, at: date), seenDates.insert(date).inserted else { return nil }
            return (hour, offset)
        }.sorted { $0.hour.date < $1.hour.date }
        guard let first = samples.first,
              let zone = timeZone(for: city, samples: samples, firstOffset: first.offset) else {
            throw QWeatherError.invalidForecast
        }
        return WeatherForecast(
            city: city, timeZoneIdentifier: zone.identifier, fetchedAt: fetchedAt, hours: samples.map(\.hour),
            source: .qWeather, attributions: response.metadata?.attributions
        )
    }

    private static func sample(_ value: Hour, at date: Date) -> WeatherHour? {
        guard let temperature = value.temperature?.value(in: "°C"), (-150...100).contains(temperature),
              let feelsLike = value.feelsLike?.value(in: "°C"), (-150...100).contains(feelsLike),
              let speed = value.wind?.speed?.value(in: "m/s").map({ $0 * 3.6 }), (0...500).contains(speed) else { return nil }
        let gust = value.windGust?.value(in: "m/s").map { $0 * 3.6 }
        let amount = value.precipitation?.amount?.value(in: "mm")
        let probability = value.precipitation?.probability
        return WeatherHour(
            date: date, temperature: temperature, apparentTemperature: feelsLike,
            windSpeed: speed, windGust: gust.flatMap { (0...600).contains($0) ? $0 : nil } ?? speed,
            rainChance: probability.flatMap { (0...1).contains($0) ? Int(($0 * 100).rounded()) : nil },
            rainAmount: amount.flatMap { $0 >= 0 ? $0 : nil },
            uvIndex: value.uvIndex.flatMap { (0...15).contains($0) ? $0 : nil },
            conditionCode: conditionCode(value.condition?.code, precipitation: value.precipitation?.type)
        )
    }

    private static func conditionCode(_ code: String?, precipitation: String?) -> Int? {
        // Store representative WMO codes so cached plans and existing Watch displays share the same categories.
        switch code.flatMap(Int.init) ?? -1 {
        case 100: return 0
        case 101...103: return 2
        case 104: return 3
        case 302...304: return 95
        case 300, 301, 305...318, 399: return 61
        case 400...410, 499: return 71
        case 500...504, 507...515: return 45
        default:
            switch precipitation {
            case "rain": return 61
            case "snow", "ice", "mixed": return 71
            default: return nil
            }
        }
    }

    private static func timeZone(
        for city: WeatherCity, samples: [(hour: WeatherHour, offset: Int)], firstOffset: Int
    ) -> TimeZone? {
        if let name = city.timeZoneIdentifier, let zone = TimeZone(identifier: name) { return zone }
        if samples.contains(where: { $0.offset != firstOffset }) {
            // A change in the response's UTC offset identifies the local clock through this forecast window.
            return TimeZone.knownTimeZoneIdentifiers.lazy.compactMap { TimeZone(identifier: $0) }.first { zone in
                samples.allSatisfy { zone.secondsFromGMT(for: $0.hour.date) == $0.offset }
            }
        }
        return TimeZone(secondsFromGMT: firstOffset)
    }

    private static func coordinates(for city: WeatherCity) -> (latitude: Double, longitude: Double) {
        let latitude = city.latitude
        let longitude = city.longitude
        guard city.isInMainlandChina, (17...55).contains(latitude), (72...136).contains(longitude) else {
            return (latitude, longitude)
        }

        // Core Location and GeoNames supply WGS-84. QWeather expects GCJ-02 in mainland China.
        let x = longitude - 105
        let y = latitude - 35
        let pi = Double.pi
        let shared = (20 * sin(6 * x * pi) + 20 * sin(2 * x * pi)) * 2 / 3
        var latDelta = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x)) + shared
        latDelta += (20 * sin(y * pi) + 40 * sin(y * pi / 3)) * 2 / 3
        latDelta += (160 * sin(y * pi / 12) + 320 * sin(y * pi / 30)) * 2 / 3
        var lonDelta = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x)) + shared
        lonDelta += (20 * sin(x * pi) + 40 * sin(x * pi / 3)) * 2 / 3
        lonDelta += (150 * sin(x * pi / 12) + 300 * sin(x * pi / 30)) * 2 / 3

        let semiMajorAxis = 6_378_245.0
        let eccentricitySquared = 0.006693421622965943
        let radians = latitude * pi / 180
        let sine = sin(radians)
        let correction = 1 - eccentricitySquared * sine * sine
        let root = sqrt(correction)
        let offsetLat = latDelta * 180 * correction * root / (semiMajorAxis * (1 - eccentricitySquared) * pi)
        let offsetLon = lonDelta * 180 * root / (semiMajorAxis * cos(radians) * pi)
        return (latitude + offsetLat, longitude + offsetLon)
    }

    private struct ForecastClock {
        let minutes: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"
            return formatter
        }()
        let seconds = ISO8601DateFormatter()
        let fractionalSeconds: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        func parse(_ text: String) -> (Date, Int)? {
            let offset: Int
            if text.hasSuffix("Z") {
                offset = 0
            } else {
                let suffix = text.suffix(6)
                guard let sign = suffix.first, sign == "+" || sign == "-",
                      suffix.dropFirst(3).first == ":",
                      let hour = Int(suffix.dropFirst().prefix(2)), (0...18).contains(hour),
                      let minute = Int(suffix.suffix(2)), (0...59).contains(minute) else { return nil }
                offset = (sign == "-" ? -1 : 1) * (hour * 3600 + minute * 60)
            }
            guard let date = seconds.date(from: text) ?? fractionalSeconds.date(from: text) ?? minutes.date(from: text)
            else { return nil }
            return (date, offset)
        }
    }

    private struct Response: Decodable {
        struct Metadata: Decodable { let attributions: [String]? }
        let metadata: Metadata?
        let hours: [Hour]
    }

    private struct Quantity: Decodable {
        let value: Double
        let unit: String

        func value(in expectedUnit: String) -> Double? {
            unit == expectedUnit && value.isFinite ? value : nil
        }
    }

    private struct Hour: Decodable {
        struct Condition: Decodable { let code: String? }
        struct Wind: Decodable { let speed: Quantity? }
        struct Precipitation: Decodable {
            let amount: Quantity?
            let probability: Double?
            let type: String?
        }

        let forecastTime: String?
        let validTime: String?
        let condition: Condition?
        let temperature: Quantity?
        let feelsLike: Quantity?
        let wind: Wind?
        let windGust: Quantity?
        let precipitation: Precipitation?
        let uvIndex: Double?
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
