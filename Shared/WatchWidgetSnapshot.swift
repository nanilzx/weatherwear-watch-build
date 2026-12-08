import Foundation

struct WatchWidgetCard: Equatable, Sendable {
    struct Weather: Equatable, Sendable {
        let temperature: Double
        let condition: WeatherCondition
    }

    enum Sky: Equatable, Sendable {
        case day, dusk, night, rain, unavailable

        init(condition: WeatherCondition, localHour: Int) {
            switch (condition, localHour) {
            case (.rain, _), (.storm, _): self = .rain
            case (_, 6..<17): self = .day
            case (_, 17..<20): self = .dusk
            default: self = .night
            }
        }
    }

    let symbol: String
    let title: String
    let time: String?
    let detail: String
    let weather: Weather?
    var qWeatherAttributions: [String]? = nil
    var placeName: String? = nil
    var sky: Sky = .unavailable
    var advice: String? = nil

    var stackSymbol: String {
        guard let condition = weather?.condition else { return symbol }
        switch (sky, condition) {
        case (.dusk, .clear): return "sunset"
        case (.night, .clear): return "moon.stars"
        case (.night, .partlyCloudy): return "cloud.moon"
        default: return condition.symbol
        }
    }

    var stackAccessibilityText: String {
        guard let weather else { return "\(title)。\(advice ?? detail)。" + attributionText }
        let heading = [weather.condition.name, placeName].compactMap { $0 }.joined(separator: "，")
        let recommendation = advice ?? title
        return "\(heading)，\(WeatherDisplay.degrees(weather.temperature))。\(recommendation)。" + attributionText
    }

    var weatherLabel: String { qWeatherAttributions == nil ? "现在穿" : "现在穿 · 和风天气" }

    var narrowDetail: String {
        guard let separator = detail.firstIndex(of: "、") else { return detail }
        return "\(detail[..<separator])等"
    }

    var accessibilityText: String {
        let current = weather.map {
            "现在穿\(title)，\($0.condition.name)，\(WeatherDisplay.degrees($0.temperature))。"
        } ?? "\(title)。"
        let reminder = time.map { "下一条提醒，\($0)，\(detail)。" } ?? "\(detail)。"
        return current + reminder + attributionText
    }

    private var attributionText: String {
        qWeatherAttributions.map { (["天气数据由和风天气提供"] + $0).joined(separator: "。") } ?? ""
    }
}

struct WatchWidgetSnapshot: Codable, Equatable, Sendable {
    static let kind = "org.weatherwear.wrist-outfit"
    static let unsynced = Self(plan: .empty(cityName: nil, at: .distantPast), scheduled: [])

    static func sharedGroupIdentifiers(configured: String, bundleIdentifier: String?) -> [String] {
        // WatchBridge adds the team ID to the host ID before registering its app group.
        let watchSuffixes = [".watchkitapp.widget", ".watchkitapp"]
        guard let bundleIdentifier, let suffix = watchSuffixes.first(where: bundleIdentifier.hasSuffix) else {
            return [configured]
        }
        let group = "group.\(bundleIdentifier.dropLast(suffix.count))"
        return group.hasPrefix(configured + ".") ? [group, configured] : [configured]
    }

    let cityName: String?
    let timeZoneIdentifier: String?
    let expiresAt: Date?
    let outfits: [OutfitSnapshot]
    let scheduled: [WeatherReminder]
    private var qWeatherAttributions: [String]? = nil

    init(plan: ReminderPlan, scheduled: [WeatherReminder]) {
        cityName = plan.cityName
        timeZoneIdentifier = plan.timeZoneIdentifier
        expiresAt = plan.validUntil
        outfits = plan.outlook
        self.scheduled = scheduled
        if plan.source == .qWeather { qWeatherAttributions = plan.attributions ?? [] }
    }

    func card(at date: Date) -> WatchWidgetCard {
        guard let expiresAt else {
            return WatchWidgetCard(
                symbol: "arrow.triangle.2.circlepath", title: "等待同步", time: nil,
                detail: cityName == nil ? "在 iPhone 选择城市" : "在 iPhone 更新天气", weather: nil
            )
        }
        guard date < expiresAt else {
            return WatchWidgetCard(
                symbol: "clock", title: "预报已过期", time: nil, detail: "在 iPhone 刷新天气", weather: nil
            )
        }

        let outfit = outfits.last { $0.hour.date <= date && date.timeIntervalSince($0.hour.date) < 3600 }
        let next = scheduled
            .filter { $0.triggerAt > date && $0.triggerAt < expiresAt }
            .min { $0.triggerAt < $1.triggerAt }
        let zone = timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        return WatchWidgetCard(
            symbol: outfit == nil ? "clock" : "tshirt", title: outfit?.outfit.compactClothing ?? "暂无小时建议",
            time: next.map { WeatherDisplay.upcoming($0.triggerAt, in: zone, now: date) },
            detail: next.map { $0.compactAction ?? $0.title } ?? "暂无待发提醒",
            weather: outfit.map { .init(temperature: $0.hour.temperature, condition: $0.hour.condition) },
            qWeatherAttributions: qWeatherAttributions,
            placeName: placeName,
            sky: outfit.map {
                let hour = WeatherDisplay.calendar(in: zone).component(.hour, from: $0.hour.date)
                return .init(condition: $0.hour.condition, localHour: hour)
            } ?? .unavailable,
            advice: outfit.map { Self.advice(for: $0.outfit) }
                ?? (outfits.contains { $0.hour.date > date && $0.hour.date < expiresAt }
                    ? "等待下一小时预报" : "在 iPhone 刷新天气")
        )
    }

    private var placeName: String? {
        cityName?.components(separatedBy: " · ").reversed()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != "当前位置" }
    }

    private static func advice(for outfit: OutfitAdvice) -> String {
        switch outfit.precipitation {
        case .rain: return "出门带伞"
        case .snow: return "穿防水鞋"
        case .none: return outfit.layer == .shortSleeves && !outfit.windproof ? "短袖出门" : outfit.compactClothing
        }
    }

    func timelineDates(startingAt start: Date) -> [Date] {
        guard let expiresAt, start < expiresAt else { return [start] }
        let forecastDates = outfits.flatMap { [$0.hour.date, $0.hour.date.addingTimeInterval(3600)] }
        let zone = timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        let calendar = WeatherDisplay.calendar(in: zone)
        let reminderDates = scheduled.flatMap { [$0.triggerAt, calendar.startOfDay(for: $0.triggerAt)] }
        let relevant = (forecastDates + reminderDates)
            .filter { start < $0 && $0 < expiresAt }
        var changes = Set(relevant)
        changes.insert(start)
        changes.insert(expiresAt)
        return changes.sorted()
    }
}
