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
    let date: Date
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
}

struct WeatherForecast: Codable, Equatable, Sendable {
    static let maximumAge: TimeInterval = 36 * 3600

    let city: WeatherCity
    let timeZoneIdentifier: String
    let fetchedAt: Date
    let hours: [WeatherHour]
    var source: WeatherSource? = nil
    var attributions: [String]? = nil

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

    var adjustment: Double {
        switch self {
        case .runsCold: -2
        case .balanced: 0
        case .runsWarm: 2
        }
    }
}

struct ReminderPreferences: Codable, Equatable, Sendable {
    var morningEnabled = true
    var changesEnabled = true
    var morningHour = 7
    var morningMinute = 30
    var warmth: WarmthPreference = .balanced

    var hasReminders: Bool { morningEnabled || changesEnabled }
}

enum ClothingLayer: Int, Codable, Comparable, Sendable {
    case shortSleeves, longSleeves, sweater, lightJacket, warmCoat, downJacket

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .shortSleeves: "短袖"
        case .longSleeves: "薄长袖"
        case .sweater: "长袖加卫衣"
        case .lightJacket: "薄外套"
        case .warmCoat: "保暖外套"
        case .downJacket: "羽绒服"
        }
    }
}

enum PrecipitationAdvice: String, Codable, Equatable, Sendable {
    case none, rain, snow

    var item: String? {
        switch self {
        case .none: nil
        case .rain: "带雨具"
        case .snow: "穿防水鞋"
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

    var accessories: [String] {
        [precipitation.item, sunProtection ? "注意防晒" : nil].compactMap { $0 }
    }
}

struct OutfitSnapshot: Codable, Equatable, Identifiable, Sendable {
    let hour: WeatherHour
    let outfit: OutfitAdvice

    var id: Date { hour.date }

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
    case morning, layer, warm, rain, sun

    var symbol: String {
        switch self {
        case .morning: "sunrise"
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
    let title: String
    let body: String
    var compactAction: String? = nil
    var watchCard: WatchNotificationCard? = nil
    var changeAt: Date? = nil

    var symbol: String { watchCard?.snowAlertSymbol ?? kind.symbol }

    // The same shower can move by an hour or two when the forecast is revised.
    // Only precipitation actions have an onset suffix. Daily actions use their exact ID.
    func hasUnhandledAction(in handledIDs: Set<String>) -> Bool {
        actionIDs.contains { action in
            if handledIDs.contains(action) { return false }
            guard let changeAt else { return true }
            let onset = Int(changeAt.timeIntervalSince1970)
            let suffix = ".\(onset)"
            guard action.hasSuffix(suffix) else { return true }
            let key = action.dropLast(suffix.count)
            return !handledIDs.contains("\(key).\(onset - 3600)")
                && !handledIDs.contains("\(key).\(onset - 7200)")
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

    var conciseBody: String {
        guard let watchCard, watchCard.style != .morning, watchCard.actions.isEmpty else { return body }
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
        OutfitSnapshot.forDisplay(in: outlook, at: date, validUntil: validUntil)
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
    static func calendar(in zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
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

// Only the simulator preview target and the macOS SwiftUI renderer use this copy.
// Keep fixture dates, temperatures, probabilities and reminder decisions unchanged.
extension String {
    var previewCopy: String {
        #if os(macOS) || (WEATHERWEAR_PREVIEWS && targetEnvironment(simulator))
        switch self {
        case "短袖出门": return "穿短袖就好啦"
        case "薄长袖": return "薄长袖刚刚好呀"
        case "薄外套": return "套件薄外套吧"
        case "带防风外套": return "带件外套哦"
        case "加防风外套": return "加件防风衣哦"
        case "换薄长袖": return "换件薄长袖吧"
        case "带伞": return "带伞哦"
        case "出门带伞": return "带伞哦"
        case "穿防水鞋": return "换双防水鞋吧"
        case "做好防晒": return "记得防晒呀"
        case "天气变化提醒计划": return "待会儿提醒你"
        case "暂无单独的天气变化提醒": return "暂时没有小提醒啦"
        case "出门准备": return "出门别忘了哦"
        case "接下来几小时": return "接下来的天气"
        case "下一条提醒": return "下次提醒你"
        case "暂无待发提醒": return "暂时没有小提醒啦"
        default:
            return replacingOccurrences(of: "起风变大", with: "风会大起来")
                .replacingOccurrences(of: "起风大", with: "风会大起来")
                .replacingOccurrences(of: "体感转凉", with: "开始转凉")
                .replacingOccurrences(of: "体感回升", with: "开始回暖")
                .replacingOccurrences(of: "起紫外线较强", with: "紫外线增强")
        }
        #else
        return self
        #endif
    }
}
