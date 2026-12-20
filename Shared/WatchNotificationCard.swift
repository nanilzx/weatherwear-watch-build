import Foundation

struct WatchNotificationCard: Codable, Equatable, Sendable {
    enum Style: String, Codable, Sendable {
        case morning, wind, cold, warm, rain, storm, snow, sun
    }

    struct Action: Codable, Equatable, Sendable {
        enum Icon: String, Codable, Hashable, Sendable {
            case jacket, umbrella, boots, sun
        }

        let icon: Icon
        let title: String
        let timing: String
    }

    let style: Style
    let heading: String?
    let title: String
    let detail: String
    let secondaryDetail: String?
    let actions: [Action]
    var qWeatherAttributions: [String]? = nil
    var narrowTitle: String? = nil
    var careForecast: String? = nil
    var narrowDetail: String? = nil
    var freshnessWarning: String? = nil

    var snowAlertSymbol: String? {
        // In a combined alert the primary style may be wind or cold.
        guard style != .morning, style == .snow || actions.contains(where: { $0.icon == .boots }) else {
            return nil
        }
        return "snowflake"
    }

    static let testMorning = Self(
        style: .morning,
        heading: "测试示例",
        title: "穿短袖就好啦",
        detail: "上午 26°C",
        secondaryDetail: nil,
        actions: [
            .init(icon: .jacket, title: "带件外套哦", timing: "14:00 风会大起来"),
            .init(icon: .umbrella, title: "伞也带上吧", timing: "16:00 前后可能下雨")
        ],
        narrowTitle: "短袖就好啦"
    )
}

enum WatchNotificationPayload {
    static let category = "weatherWear.forecast.card"
    private static let cardKey = "weatherWear.watchCard"

    static func userInfo(for card: WatchNotificationCard) throws -> [AnyHashable: Any] {
        [cardKey: try JSONEncoder().encode(card)]
    }

    static func card(from userInfo: [AnyHashable: Any]) -> WatchNotificationCard? {
        guard let data = userInfo[cardKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchNotificationCard.self, from: data)
    }
}
