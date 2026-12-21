import Foundation

struct WeatherCity: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let name: String
    let region: String?
    let country: String?
    let latitude: Double
    let longitude: Double
    var parentCity: String? = nil
    var countryCode: String? = nil
    var timeZoneIdentifier: String? = nil

    private enum CodingKeys: String, CodingKey {
        case id, name, country, latitude, longitude, parentCity, countryCode, timeZoneIdentifier
        case region = "admin1"
    }

    var displayName: String {
        guard let parentCity, parentCity != name else { return name }
        return "\(parentCity) · \(name)"
    }

    var subtitle: String {
        [region, country].compactMap { $0 }.filter { $0 != name }.joined(separator: " · ")
    }

    var isInMainlandChina: Bool {
        if let countryCode { return countryCode == "CN" }
        return country == "中国" || country == "China"
    }

    static func coordinateID(latitude: Double, longitude: Double, isCurrent: Bool) -> Int {
        // Reserve negative IDs for the 0.01° cells used by the app's coordinate-based locations.
        let row = Int((latitude * 100).rounded()) + 9_000
        let column = Int((longitude * 100).rounded()) + 18_000
        return -(1 + row * 36_001 + column + (isCurrent ? 0 : 700_000_000))
    }
}

enum WeatherSource: String, Codable, Equatable, Sendable {
    case openMeteo, qWeather
}

enum WeatherCondition: Equatable, Sendable {
    case clear, partlyCloudy, overcast, fog, rain, snow, storm, unknown

    init(code: Int?) {
        switch code ?? -1 {
        case 0: self = .clear
        case 1, 2: self = .partlyCloudy
        case 3: self = .overcast
        case 45, 48: self = .fog
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82: self = .rain
        case 71, 73, 75, 77, 85, 86: self = .snow
        case 95, 96, 99: self = .storm
        default: self = .unknown
        }
    }

    var name: String {
        switch self {
        case .clear: "晴"
        case .partlyCloudy: "多云"
        case .overcast: "阴"
        case .fog: "雾"
        case .rain: "雨"
        case .snow: "雪"
        case .storm: "雷雨"
        case .unknown: "天气状况未知"
        }
    }

    var symbol: String {
        switch self {
        case .clear: "sun.max"
        case .partlyCloudy: "cloud.sun"
        case .overcast: "cloud"
        case .fog: "cloud.fog"
        case .rain: "cloud.rain"
        case .snow: "cloud.snow"
        case .storm: "cloud.bolt.rain"
        case .unknown: "cloud"
        }
    }
}

enum WeatherSky: Equatable, Sendable {
    case day, dusk, night, rain, unavailable

    init(condition: WeatherCondition, localHour: Int) {
        switch (condition, localHour) {
        case (.rain, _), (.storm, _): self = .rain
        case (_, 6..<17): self = .day
        case (_, 17..<20): self = .dusk
        default: self = .night
        }
    }

    func symbol(for condition: WeatherCondition, windproof: Bool = false) -> String {
        switch (self, condition) {
        case (_, .snow), (_, .rain), (_, .storm): condition.symbol
        case _ where windproof: "wind"
        case (.dusk, .clear): "sunset"
        case (.night, .clear): "moon.stars"
        case (.night, .partlyCloudy): "cloud.moon"
        default: condition.symbol
        }
    }
}

struct WeatherHour: Codable, Equatable, Sendable {
    var date: Date
    let temperature: Double
    let apparentTemperature: Double
    /// Kilometers per hour. A missing gust uses the sustained wind speed.
    let windSpeed: Double
    let windGust: Double
    /// Percent from 0 to 100, when available.
    let rainChance: Int?
    /// Millimeters of precipitation, when available.
    let rainAmount: Double?
    let uvIndex: Double?
    let conditionCode: Int?

    var condition: WeatherCondition { WeatherCondition(code: conditionCode) }
    var isRaining: Bool { condition == .rain || condition == .storm || (rainAmount ?? 0) >= 0.1 }
}

struct WeatherForecast: Codable, Equatable, Sendable {
    static let maximumAge: TimeInterval = 36 * 3600

    let city: WeatherCity
    let timeZoneIdentifier: String
    let fetchedAt: Date
    var hours: [WeatherHour]
    var source: WeatherSource? = nil
    var attributions: [String]? = nil

    // Keep the provider's observation time separate from download and hourly forecast times.
    var ruleBaseline: WeatherHour? = nil
    var ruleBaselineFetchedAt: Date? = nil
    var observation: WeatherHour? = nil
    var nextRain: Date? = nil

    // A wet interval already in progress is not a new rain onset.
    static func upcomingRain(in intervals: [(Date, Bool)], duration: TimeInterval, now: Date,
                             alreadyWet: Bool) -> Date? {
        var wet = alreadyWet
        for (date, rainy) in intervals.sorted(by: { $0.0 < $1.0 }) {
            guard date.addingTimeInterval(duration) > now else { continue }
            if date > now.addingTimeInterval(7200) { break }
            if date <= now {
                wet = wet || rainy
            } else {
                if rainy && !wet { return date }
                wet = rainy
            }
        }
        return nil
    }

    var provider: WeatherSource { source ?? .openMeteo }
    var freshUntil: Date { fetchedAt.addingTimeInterval(Self.maximumAge) }
}

enum WarmthPreference: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case runsCold, balanced, runsWarm

    var id: Self { self }

    var title: String {
        switch self {
        case .runsCold: "怕冷"
        case .balanced: "适中"
        case .runsWarm: "怕热"
        }
    }

    var clothingAdjustment: Double {
        switch self {
        case .runsCold: -4
        case .balanced: 0
        case .runsWarm: 3
        }
    }
}

enum ReminderDevice: String, Codable, Sendable, CaseIterable {
    case phone, watch, both

    var title: String {
        switch self {
        case .phone: "iPhone"
        case .watch: "Apple Watch"
        case .both: "两端独立提醒"
        }
    }
}

enum TomorrowMode: String, Codable, Sendable, CaseIterable {
    case off, changes, daily

    var title: String {
        switch self {
        case .off: "关闭"
        case .changes: "仅明显变化"
        case .daily: "每天"
        }
    }
}

struct ReminderPreferences: Codable, Equatable, Sendable {
    var morningEnabled = true
    var changesEnabled = true
    var morningHour = 7
    var morningMinute = 30
    var warmth: WarmthPreference = .balanced

    // Optional for settings saved by earlier releases and paired devices.
    var device: ReminderDevice?
    var tomorrow: TomorrowMode?
    var eveningMinutes: Int?
    var advanceMinutes: Int?
    var mutedChanges: Set<ReminderKind>?
    var handoffDates: [String: Date]?

    mutating func switchDevice(to next: ReminderDevice, at date: Date, previousSchedule: [String: Date]) {
        guard device != next else { return }
        // Carry only actions due before the switch. A newly discovered late event still gets its warning.
        let cutoff = date.addingTimeInterval(-WeatherForecast.maximumAge)
        var actions = handoffDates ?? [:]
        actions.merge(previousSchedule) { earlier, later in min(earlier, later) }
        handoffDates = actions.filter { $0.value > cutoff && $0.value <= date }
        device = next
    }

    var hasReminders: Bool { morningEnabled || changesEnabled || (tomorrow ?? .off) != .off }
    var leadTime: TimeInterval { TimeInterval((advanceMinutes ?? 30) * 60) }

    var forWatch: Self {
        var copy = self
        if device == .phone {
            // Older Watch apps only understand the two original switches.
            copy.morningEnabled = false
            copy.changesEnabled = false
            copy.tomorrow = .off
        }
        return copy
    }
}

enum ClothingLayer: Int, Codable, Comparable, CaseIterable, Sendable {
    // Existing plans store the integer IDs. Declaration order, not ID, represents warmth.
    case shortSleeves = 0, shortOrLightSleeves = 6, longSleeves = 1, sweater = 2
    case lightJacket = 3, warmCoat = 4, lightDownJacket = 7, downJacket = 5, heavyDownJacket = 8

    static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }

    var title: String {
        switch self {
        case .shortSleeves: "短袖"
        case .shortOrLightSleeves: "短袖或薄长袖"
        case .longSleeves: "长袖"
        case .sweater: "卫衣"
        case .lightJacket: "薄外套"
        case .warmCoat: "厚外套"
        case .lightDownJacket: "轻薄羽绒服"
        case .downJacket: "羽绒服"
        case .heavyDownJacket: "厚羽绒服"
        }
    }

    var pairing: String? {
        switch self {
        case .shortSleeves: "选轻薄透气款"
        case .shortOrLightSleeves: "早晚可加薄衫"
        case .longSleeves: nil
        case .sweater: "里面穿长袖"
        case .lightJacket: "内搭卫衣"
        case .warmCoat, .lightDownJacket: "内搭毛衣"
        case .downJacket: "内搭保暖内衣"
        case .heavyDownJacket: "内搭保暖内衣和毛衣"
        }
    }
}

enum PrecipitationAdvice: String, Codable, Equatable, Sendable {
    case none, rain, snow

    var item: String? {
        switch self {
        case .none: nil
        case .rain: "记得带把伞哦"
        case .snow: "换双防水鞋，路上慢点走哦"
        }
    }
}

struct OutfitAdvice: Codable, Equatable, Sendable {
    let layer: ClothingLayer
    let windproof: Bool
    let precipitation: PrecipitationAdvice
    let sunProtection: Bool

    var clothing: String {
        if windproof {
            return layer <= .lightJacket ? "防风外套" : "\(layer.title)（选防风款）"
        }
        return layer.title
    }

    var compactClothing: String {
        if windproof && layer > .lightJacket { return "防风\(layer.title)" }
        return clothing
    }

    var coldGear: String? {
        switch layer {
        case .heavyDownJacket: "戴围巾、帽子和手套"
        case .downJacket: "戴围巾"
        default: nil
        }
    }

    var coldRain: Bool { precipitation == .rain && layer >= .warmCoat }

    var coldReminder: String? {
        guard layer >= .warmCoat else { return nil }
        return [watchRecommendation, coldGear, coldRain ? "外层防风防水" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var recommendation: String {
        if windproof {
            switch layer {
            case .warmCoat: return "厚外套选挡风的更暖和哦"
            case .lightDownJacket, .downJacket, .heavyDownJacket: return "穿件挡风的\(layer.title)哦"
            default: return "穿件防风外套哦"
            }
        }
        switch layer {
        case .shortSleeves: return "穿短袖就好啦"
        case .shortOrLightSleeves: return "短袖或薄长袖都行呀"
        case .longSleeves: return "穿件长袖哦"
        case .sweater: return "穿件卫衣哦"
        case .lightJacket: return "穿件薄外套哦"
        case .warmCoat: return "穿件厚外套哦"
        case .lightDownJacket: return "穿件轻薄羽绒服哦"
        case .downJacket: return "记得穿羽绒服"
        case .heavyDownJacket: return "今天要穿厚羽绒服哦"
        }
    }

    var watchRecommendation: String {
        if windproof {
            switch layer {
            case .warmCoat, .lightDownJacket, .downJacket, .heavyDownJacket: return "穿\(compactClothing)"
            default: return "穿件防风衣哦"
            }
        }
        switch layer {
        case .shortOrLightSleeves: return layer.title
        case .lightDownJacket, .heavyDownJacket: return "穿\(layer.title)"
        case .sweater: return "长袖配卫衣哦"
        default: return recommendation
        }
    }

    var carryAction: String {
        switch layer {
        case .shortSleeves: return "带件短袖哦"
        case .shortOrLightSleeves: return "带件薄长袖哦"
        case .longSleeves: return "带件长袖哦"
        case .sweater: return "带件卫衣哦"
        case .lightJacket: return windproof ? "带件外套哦" : "带件薄外套哦"
        case .warmCoat, .lightDownJacket, .downJacket, .heavyDownJacket:
            return windproof ? "带\(compactClothing)" : "带件\(layer.title)哦"
        }
    }
}

struct OutfitSnapshot: Codable, Equatable, Identifiable, Sendable {
    let hour: WeatherHour
    let outfit: OutfitAdvice

    var id: Date { hour.date }

    var feelsLikeDetail: String {
        let temperature = "体感 \(WeatherDisplay.degrees(hour.apparentTemperature))C"
        return outfit.windproof ? "\(temperature) · 风大" : temperature
    }

    var accessories: [String] {
        let wet = hour.condition == .storm ? "可能有雷雨哦，尽量在室内避雨" : outfit.precipitation.item
        return [outfit.coldGear, wet, outfit.coldRain ? "外层防风防水" : nil, outfit.sunProtection ? "记得防晒呀" : nil]
            .compactMap { $0 }
    }

    static let observationLifetime: TimeInterval = 30 * 60

    func live(at date: Date, validUntil: Date?) -> Self? {
        guard let validUntil, date < validUntil, (0..<Self.observationLifetime).contains(date.timeIntervalSince(hour.date))
        else { return nil }
        return self
    }

    // Rolling forecasts may start at the next hour. Only the display may look ahead.
    static func forDisplay(in outlook: [Self], at date: Date, validUntil: Date?) -> Self? {
        guard let validUntil, date < validUntil else { return nil }
        if let current = outlook.last(where: { $0.hour.date <= date && date.timeIntervalSince($0.hour.date) < 3600 }) {
            return current
        }
        return outlook.first { $0.hour.date > date && $0.hour.date < validUntil }
    }

    func forecastLabel(at date: Date, in zone: TimeZone) -> String? {
        guard hour.date > date else { return nil }
        return "\(WeatherDisplay.upcoming(hour.date, in: zone, now: date)) 预报"
    }
}

enum ReminderKind: String, Codable, Equatable, Sendable {
    case morning, layer, warm, rain, sun, evening

    var symbol: String {
        switch self {
        case .morning: "sunrise"
        case .evening: "moon.stars"
        case .layer: "wind"
        case .warm: "thermometer.high"
        case .rain: "cloud.rain"
        case .sun: "sun.max"
        }
    }
}

struct WeatherReminder: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let kind: ReminderKind
    let actionIDs: [String]
    var triggerAt: Date
    var title: String
    var body: String
    var compactAction: String? = nil
    var watchCard: WatchNotificationCard? = nil
    var changeAt: Date? = nil
    var departureForecastDate: Date? = nil

    var symbol: String {
        if let snow = watchCard?.snowAlertSymbol { return snow }
        if kind == .layer, watchCard?.style == .cold { return "thermometer.low" }
        if kind == .layer, watchCard?.style == .rain { return "cloud.rain" }
        return kind.symbol
    }

    // The same shower can move earlier or later when the forecast is revised.
    // Only precipitation actions have an onset suffix. Daily actions use their exact ID.
    func hasUnhandledAction(in handledIDs: Set<String>) -> Bool {
        // Moving the morning time can attach a new warning to an already delivered report.
        // Leave that warning to its own request, including after a device handoff.
        if kind == .morning && handledIDs.contains(id) { return false }
        return actionIDs.contains { action in
            if handledIDs.contains(action) { return false }
            guard changeAt != nil, let dot = action.lastIndex(of: "."),
                  let onset = Int(action[action.index(after: dot)...]) else { return true }
            let key = action[..<dot]
            guard key.hasSuffix(".rain") || key.hasSuffix(".storm") || key.hasSuffix(".snow") else { return true }
            return ![-2, -1, 1, 2].contains { offset in
                handledIDs.contains("\(key).\(onset + offset * 3600)")
            }
        }
    }

    // The phone can refresh late, and the Watch can receive the same plan even later.
    func scheduled(after now: Date) -> Self? {
        if triggerAt > now { return self }
        let retry = now.addingTimeInterval(5)
        guard let changeAt, retry < changeAt else { return nil }
        var reminder = self
        reminder.triggerAt = retry
        return reminder
    }

    func markingOldForecast(fetchedAt: Date?) -> Self {
        guard let date = departureForecastDate ?? fetchedAt, triggerAt.timeIntervalSince(date) >= 6 * 3600 else { return self }
        var copy = self
        let note = "预报已满 6 小时，请先确认天气"
        copy.body = "根据较早的预报，天气可能有变。\(body)出门前再看看最新天气。"
        copy.watchCard?.freshnessWarning = note
        return copy
    }

    var phoneCopy: Self {
        var copy = self
        guard let card = watchCard else { return copy }
        if kind == .morning {
            let items = card.actions.compactMap { action -> String? in
                switch action.icon {
                case .umbrella: return "带伞"
                case .boots: return "穿防水鞋"
                case .jacket: return action.title.hasPrefix("带") ? action.title.trimmingCharacters(in: CharacterSet(charactersIn: "哦啦呀")) : nil
                case .sun: return nil
                }
            }
            copy.title = ([card.title] + items.prefix(2)).joined(separator: "，")
            if card.freshnessWarning == nil {
                let lines = [card.detail, card.secondaryDetail].compactMap { $0 } + card.actions.map { "\($0.timing)，\($0.title)" }
                copy.body = lines.joined(separator: "。") + "。"
            }
        } else if actionIDs.count == 1 && kind == .rain && card.style == .rain {
            copy.title = "出门记得带伞"
        }
        return copy
    }

    var conciseBody: String {
        guard let watchCard, watchCard.style != .morning, watchCard.careForecast == nil,
              watchCard.actions.isEmpty else { return body }
        return [watchCard.detail, watchCard.secondaryDetail].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ReminderPlan: Codable, Equatable, Sendable {
    static let contextKey = "weatherWear.reminderPlan.v1"
    static let notificationPrefix = "weatherWear.forecast."

    let cityName: String?
    let timeZoneIdentifier: String?
    let generatedAt: Date
    let fetchedAt: Date?
    let validUntil: Date?
    let todaySummary: String?
    let outlook: [OutfitSnapshot]
    let reminders: [WeatherReminder]
    var source: WeatherSource? = nil
    var attributions: [String]? = nil
    var todayPreparation: [WatchNotificationCard.Action]? = nil
    var observation: OutfitSnapshot? = nil
    var nextRain: Date? = nil

    static func empty(cityName: String?, at date: Date) -> Self {
        Self(
            cityName: cityName, timeZoneIdentifier: nil, generatedAt: date, fetchedAt: nil,
            validUntil: nil, todaySummary: nil, outlook: [], reminders: []
        )
    }

    var current: OutfitSnapshot? { snapshot(at: generatedAt) }

    func snapshot(at date: Date) -> OutfitSnapshot? {
        guard let sample = displaySnapshot(at: date), sample.hour.date <= date else { return nil }
        return sample
    }

    func displaySnapshot(at date: Date) -> OutfitSnapshot? {
        if let live = observation?.live(at: date, validUntil: validUntil) { return live }
        return OutfitSnapshot.forDisplay(in: outlook, at: date, validUntil: validUntil)
    }

    func freshness(at now: Date) -> String? {
        guard let fetchedAt else { return nil }
        guard let validUntil, now < validUntil else { return "预报已过期" }
        if let live = observation?.live(at: now, validUntil: validUntil) {
            return "实况 · \(WeatherDisplay.age(since: live.hour.date, at: now))"
        }
        let elapsed = now.timeIntervalSince(fetchedAt)
        let warning = elapsed >= 21600 ? " · 数据过旧" : elapsed >= 10800 ? " · 请刷新" : elapsed >= 3600 ? " · 可能有变" : ""
        return "预报 · \(WeatherDisplay.age(since: fetchedAt, at: now))\(warning)"
    }

    func rainHint(at now: Date) -> String? {
        guard let nextRain, let fetchedAt, now.timeIntervalSince(fetchedAt) < 1800,
              nextRain > now, nextRain.timeIntervalSince(now) <= 7200, nextRain < (validUntil ?? .distantPast) else { return nil }
        return "约 \(Int(ceil(nextRain.timeIntervalSince(now) / 60))) 分钟后可能下雨"
    }

    func pending(at now: Date, handledIDs: Set<String> = []) -> [WeatherReminder] {
        guard let validUntil, now < validUntil else { return [] }
        let reports = reminders.filter { $0.kind == .morning && $0.triggerAt > now && !handledIDs.contains($0.id) }
        let covered = handledIDs.union(reports.flatMap { $0.actionIDs.dropFirst() })
        return reminders.compactMap { reminder in
            guard reminder.hasUnhandledAction(in: covered),
                  let pending = reminder.scheduled(after: now), pending.triggerAt < validUntil else { return nil }
            return pending
        }.sorted { $0.triggerAt < $1.triggerAt }
    }

    static func obsoleteNotificationIDs(_ pendingIDs: [String], keeping desiredIDs: Set<String>) -> [String] {
        pendingIDs.filter { $0.hasPrefix(notificationPrefix) && !desiredIDs.contains($0) }
    }
}

enum WeatherDisplay {
    static func age(since date: Date, at now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 5 { return "刚刚更新" }
        return minutes < 60 ? "\(minutes) 分钟前" : "\(minutes / 60) 小时前"
    }

    static func calendar(in zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static func greeting(at date: Date, in zone: TimeZone, includeOutfitQuestion: Bool = false) -> String {
        switch calendar(in: zone).component(.hour, from: date) {
        case 5..<9: includeOutfitQuestion ? "早呀，今天穿什么呢？" : "早呀"
        case 9..<12: "上午好呀"
        case 12..<14: "中午好呀"
        case 14..<18: "下午好呀"
        case 18..<23: "晚上好呀"
        default: "夜深啦"
        }
    }

    static func clock(_ date: Date, in zone: TimeZone) -> String {
        text(date, in: zone, format: "HH:mm")
    }

    static func upcoming(_ date: Date, in zone: TimeZone, now: Date = .now) -> String {
        let calendar = Self.calendar(in: zone)
        if calendar.isDate(date, inSameDayAs: now) {
            return clock(date, in: zone)
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天 \(clock(date, in: zone))"
        }
        return text(date, in: zone, format: "M月d日 HH:mm")
    }

    static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    private static func text(_ date: Date, in zone: TimeZone, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
