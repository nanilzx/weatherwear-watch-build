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
        title: "短袖出门",
        detail: "上午 23°C",
        secondaryDetail: nil,
        actions: [
            .init(icon: .jacket, title: "带防风外套", timing: "14:00 起风大"),
            .init(icon: .umbrella, title: "带伞", timing: "16:00 前后可能下雨")
        ]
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

extension WatchNotificationCard.Action {
    func previewTitle(afterAnotherItem: Bool) -> String {
        #if os(macOS) || (WEATHERWEAR_PREVIEWS && targetEnvironment(simulator))
        if afterAnotherItem && title == "带伞" { return "伞也带上吧" }
        #endif
        return title.previewCopy
    }
}
