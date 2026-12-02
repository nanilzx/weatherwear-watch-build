import Foundation

struct WatchWidgetCard: Equatable, Sendable {
    let symbol: String
    let title: String
    let time: String?
    let detail: String

    var accessibilityText: String {
        if let time { return "\(title)。下一条提醒，\(time)，\(detail)。" }
        return "\(title)。\(detail)。"
    }
}

struct WatchWidgetSnapshot: Codable, Equatable, Sendable {
    static let kind = "org.weatherwear.wrist-outfit"
    static let unsynced = Self(plan: .empty(cityName: nil, at: .distantPast), scheduled: [])

    let cityName: String?
    let timeZoneIdentifier: String?
    let expiresAt: Date?
    let outfits: [OutfitSnapshot]
    let scheduled: [WeatherReminder]

    init(plan: ReminderPlan, scheduled: [WeatherReminder]) {
        cityName = plan.cityName
        timeZoneIdentifier = plan.timeZoneIdentifier
        expiresAt = plan.validUntil
        outfits = plan.outlook
        self.scheduled = scheduled
    }

    func card(at date: Date) -> WatchWidgetCard {
        guard let expiresAt else {
            return WatchWidgetCard(
                symbol: "arrow.triangle.2.circlepath", title: "等待同步", time: nil,
                detail: cityName == nil ? "在 iPhone 选择城市" : "在 iPhone 更新天气"
            )
        }
        guard date < expiresAt else {
            return WatchWidgetCard(symbol: "clock", title: "预报已过期", time: nil, detail: "在 iPhone 刷新天气")
        }

        let outfit = outfits.last { $0.hour.date <= date && date.timeIntervalSince($0.hour.date) < 3600 }
        let next = scheduled
            .filter { $0.triggerAt > date && $0.triggerAt < expiresAt }
            .min { $0.triggerAt < $1.triggerAt }
        let zone = timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        return WatchWidgetCard(
            symbol: "tshirt", title: outfit?.outfit.clothing ?? "暂无小时建议",
            time: next.map { WeatherDisplay.upcoming($0.triggerAt, in: zone, now: date) },
            detail: next.map { $0.compactAction ?? $0.title } ?? "暂无待发提醒"
        )
    }

    func timelineDates(startingAt start: Date) -> [Date] {
        guard let expiresAt, start < expiresAt else { return [start] }
        let forecastDates = outfits.flatMap { [$0.hour.date, $0.hour.date.addingTimeInterval(3600)] }
        let relevant = (forecastDates + scheduled.map(\.triggerAt))
            .filter { start < $0 && $0 < expiresAt }
        var changes = Set(relevant)
        changes.insert(start)
        changes.insert(expiresAt)
        return changes.sorted()
    }
}
