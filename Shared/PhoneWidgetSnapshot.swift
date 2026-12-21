import Foundation

struct PhoneWidgetCard: Sendable {
    struct Tip: Sendable {
        let symbol: String
        let text: String
        var time: String?
    }

    let place: String
    let title: String
    let tips: [Tip]
    var sample: OutfitSnapshot?
    var sky: WeatherSky = .unavailable
    var label: String?
    var forecastLabel: String?

    var lockDetail: String {
        if let forecastLabel { return forecastLabel }
        guard let tip = tips.first else { return place }
        return [tip.time, tip.text].compactMap { $0 }.joined(separator: " ")
    }
    var link = "weatherwear://today"
    var hourly: [OutfitSnapshot] = []
    var zone: TimeZone = .current

    var compactTitle: String {
        guard let sample else { return title }
        return "\(sample.outfit.compactClothing) · \(WeatherDisplay.degrees(sample.hour.apparentTemperature))"
    }
}

struct PhoneWidgetSnapshot: Codable, Equatable, Sendable {
    enum State: String, Codable {
        case selectCity, loading, locationFailed, unavailable, forecast
    }

    static let kind = "org.weatherwear.phone-outfit"
    let plan: ReminderPlan
    let state: State

    static func make(forecast: WeatherForecast, warmth: WarmthPreference, now: Date) -> Self {
        // Widget events describe the weather, even if all notifications are off.
        let options = ReminderPreferences(morningEnabled: false, warmth: warmth)
        let plan = ReminderPlanner.plan(for: forecast, preferences: options, now: now)
        return Self(plan: plan, state: .forecast)
    }

    func timelineDates(from start: Date) -> [Date] {
        var dates = Set(WatchWidgetSnapshot(plan: plan, scheduled: []).timelineDates(startingAt: start))
        if let expiry = plan.validUntil, start < expiry {
            if let rain = plan.nextRain, rain > start && rain < expiry { dates.insert(rain) }
            if let fetched = plan.fetchedAt {
                let boundary = fetched.addingTimeInterval(1800)
                if start < boundary && boundary < expiry { dates.insert(boundary) }
            }
            for date in plan.reminders.compactMap(\.changeAt) where date > start && date < expiry {
                dates.insert(date)
            }
        }
        return dates.sorted()
    }

    func card(at date: Date) -> PhoneWidgetCard {
        let place = plan.cityName ?? "带件衣"
        func empty(_ title: String, _ text: String, _ symbol: String, _ route: String) -> PhoneWidgetCard {
            PhoneWidgetCard(place: place, title: title, tips: [.init(symbol: symbol, text: text)],
                            link: "weatherwear://\(route)")
        }
        switch state {
        case .selectCity: return empty("你在哪里呀？", "点一下选择城市", "map", "cities")
        case .locationFailed: return empty("找不到你的位置", "点一下选择地点", "location.slash", "cities")
        case .loading: return empty("正在看天气", "点一下查看进度", "cloud", "today")
        case .unavailable: return empty("暂时没查到天气", "点一下重试", "arrow.clockwise", "refresh")
        case .forecast: break
        }
        guard let sample = plan.displaySnapshot(at: date) else {
            return empty("天气该更新啦", "点一下刷新", "arrow.clockwise", "refresh")
        }
        let zone = plan.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        let calendar = WeatherDisplay.calendar(in: zone)
        let sky = WeatherSky(condition: sample.hour.condition, localHour: calendar.component(.hour, from: sample.hour.date))
        let forecastLabel = sample.forecastLabel(at: date, in: zone)
        let age = date.timeIntervalSince(plan.fetchedAt ?? date)
        var label = forecastLabel
        if age >= 3600 {
            let warning = age >= 21600 ? "数据过旧" : (age >= 10800 ? "请刷新" : "可能有变")
            label = [forecastLabel, warning].compactMap { $0 }.joined(separator: " · ")
        }
        var tips: [PhoneWidgetCard.Tip] = []
        if let current = Self.currentTip(for: sample) { tips.append(current) }
        if let onset = plan.nextRain, plan.rainHint(at: date) != nil, !sample.hour.isRaining,
           !plan.reminders.contains(where: { reminder in
               guard let change = reminder.changeAt, change > date,
                     abs(change.timeIntervalSince(onset)) <= 5400 else { return false }
               return reminder.kind == .rain || reminder.watchCard?.style == .rain ||
                   reminder.watchCard?.actions.contains { $0.icon == .boots || $0.icon == .umbrella } == true
           }) {
            let time = WeatherDisplay.upcoming(onset, in: zone, now: date)
            tips.append(.init(symbol: "umbrella", text: "可能下雨，记得带伞", time: time))
        }
        for reminder in plan.reminders where tips.count < 2 {
            guard let onset = reminder.changeAt, onset > date, calendar.isDate(onset, inSameDayAs: date),
                  let tip = changeTip(for: reminder, onset: onset, current: sample, zone: zone) else { continue }
            tips.append(tip)
        }
        if tips.isEmpty {
            let text = sample.outfit.coldGear ?? sample.outfit.layer.pairing ?? "按现在的穿法出门就好"
            tips.append(.init(symbol: "tshirt", text: text))
        }
        return PhoneWidgetCard(
            place: place, title: sample.outfit.recommendation, tips: tips, sample: sample, sky: sky,
            label: label, forecastLabel: forecastLabel, link: age >= 10800 ? "weatherwear://refresh" : "weatherwear://today",
            hourly: Array(plan.outlook.filter { $0.hour.date > max(date, sample.hour.date) }.prefix(4)), zone: zone
        )
    }

    private static func currentTip(for sample: OutfitSnapshot) -> PhoneWidgetCard.Tip? {
        let hour = sample.hour
        if hour.condition == .storm { return .init(symbol: "cloud.bolt.rain", text: "雷雨天气，注意安全") }
        if sample.outfit.precipitation == .snow { return .init(symbol: "snowflake", text: "穿防水鞋，路上慢点走") }
        if sample.outfit.precipitation == .rain {
            return .init(symbol: "umbrella", text: sample.outfit.coldRain ? "带伞，外层要防水" : "出门记得带伞")
        }
        if sample.outfit.sunProtection { return .init(symbol: "sun.max", text: "出门记得防晒") }
        if let gear = sample.outfit.coldGear { return .init(symbol: "snowflake", text: gear) }
        return nil
    }

    private func changeTip(for reminder: WeatherReminder, onset: Date, current: OutfitSnapshot, zone: TimeZone) -> PhoneWidgetCard.Tip? {
        let time = WeatherDisplay.clock(onset, in: zone)
        let future = plan.outlook.first { $0.hour.date == onset }
        let card = reminder.watchCard
        if card?.snowAlertSymbol != nil {
            return .init(symbol: "snowflake", text: "可能下雪，穿防水鞋", time: time)
        }
        if card?.style == .storm || future?.hour.condition == .storm {
            return .init(symbol: "cloud.bolt.rain", text: "可能有雷雨，注意安全", time: time)
        }
        switch reminder.kind {
        case .rain:
            return .init(symbol: "umbrella", text: "可能下雨，记得带伞", time: time)
        case .layer:
            if card?.style == .rain {
                return .init(symbol: "umbrella", text: "有雨降温，带伞加衣", time: time)
            }
            let temperature = future.map { "体感 \(WeatherDisplay.degrees($0.hour.apparentTemperature))" } ?? "转凉"
            let action: String
            if let future, future.outfit.layer > current.outfit.layer && future.outfit.layer >= .sweater {
                action = "带件\(future.outfit.compactClothing)"
            } else {
                action = card?.style == .wind ? "风大，注意保暖" : "记得加衣"
            }
            return .init(symbol: "wind", text: "\(temperature)，\(action)", time: time)
        case .warm: return .init(symbol: "thermometer.sun", text: "暖和起来，热了就减一件", time: time)
        case .sun: return .init(symbol: "sun.max", text: "紫外线增强，注意防晒", time: time)
        case .morning, .evening: return nil
        }
    }
}
