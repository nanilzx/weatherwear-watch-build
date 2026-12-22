import Foundation

enum WidgetNotice: Error, Equatable, Sendable {
    case noGroup, missing, unreadable, invalid
    case chooseCity, unavailable, expired

    var title: String {
        switch self {
        case .noGroup: "无法共享数据"
        case .missing: "尚未收到数据"
        case .unreadable: "暂时无法读取"
        case .invalid: "数据格式异常"
        case .chooseCity: "请选择城市"
        case .unavailable: "暂时没查到天气"
        case .expired: "预报已过期"
        }
    }

    var detail: String {
        switch self {
        case .noGroup: "请添加「独立天气」"
        case .missing: "请打开本机 App 同步"
        case .unreadable: "请解锁后重试"
        case .invalid: "请打开 App 刷新"
        case .chooseCity: "编辑小组件选择城市"
        case .unavailable, .expired: "联网后自动重试"
        }
    }

    static func read<Value: Decodable>(from url: URL?) -> Result<Value, WidgetNotice> {
        guard let url else { return .failure(.noGroup) }
        do {
            let data = try Data(contentsOf: url)
            return .success(try JSONDecoder().decode(Value.self, from: data))
        } catch CocoaError.fileReadNoSuchFile {
            return .failure(.missing)
        } catch is DecodingError {
            return .failure(.invalid)
        } catch {
            return .failure(.unreadable)
        }
    }
}

// The identifier is persisted by WidgetKit. It must resolve even offline, after
// a restart, and without a shared directory or a second geocoding request.
extension WeatherCity {
    var widgetIdentifier: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self).base64EncodedString()) ?? ""
    }

    static func widgetCity(id: String) -> Self? {
        guard let data = Data(base64Encoded: id),
              let city = try? JSONDecoder().decode(Self.self, from: data),
              !city.name.isEmpty, (-90...90).contains(city.latitude),
              (-180...180).contains(city.longitude) else { return nil }
        return city
    }
}

struct IndependentWeather: Sendable {
    let plan: ReminderPlan
    let cached: Bool

    static let refreshInterval: TimeInterval = 30 * 60
    static let retryInterval: TimeInterval = 15 * 60

    static func load(
        city: WeatherCity?, now: Date, directory: URL?,
        fetch: (WeatherCity) async throws -> WeatherForecast
    ) async -> Result<Self, WidgetNotice> {
        guard let city else { return .failure(.chooseCity) }
        let file = directory?.appendingPathComponent("independent-weather-v1-\(city.id).json")
        let saved: Result<WeatherForecast, WidgetNotice> = WidgetNotice.read(from: file)
        let previous = try? saved.get()
        let local = previous.flatMap { weather in
            weather.city == city && weather.provider == .openMeteo && weather.fetchedAt <= now ? weather : nil
        }
        if let local, now.timeIntervalSince(local.fetchedAt) < refreshInterval,
           let current = usable(local, at: now, cached: false) {
            return .success(current)
        }

        if let weather = try? await fetch(city), weather.city == city, weather.provider == .openMeteo,
           let current = usable(weather, at: max(now, weather.fetchedAt), cached: false) {
            // An unwritable cache must not hide a successful response.
            if let file {
                try? JSONEncoder().encode(weather).write(to: file, options: .atomic)
            }
            return .success(current)
        }
        guard let local else { return .failure(.unavailable) }
        guard let fallback = usable(local, at: now, cached: true) else { return .failure(.expired) }
        return .success(fallback)
    }

    private static func usable(_ forecast: WeatherForecast, at date: Date, cached: Bool) -> Self? {
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(morningEnabled: false), now: date)
        guard plan.displaySnapshot(at: date) != nil else { return nil }
        return Self(plan: plan, cached: cached)
    }

    func updateLabel(at date: Date) -> String {
        guard let fetchedAt = plan.fetchedAt else { return "" }
        let zone = plan.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        let time = WeatherDisplay.upcoming(fetchedAt, in: zone, now: date)
        return "\(cached ? "缓存" : "更新") \(time)"
    }
}
