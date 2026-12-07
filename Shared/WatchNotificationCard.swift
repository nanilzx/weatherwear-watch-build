import Foundation

struct WatchNotificationCard: Codable, Equatable, Sendable {
    enum Style: String, Codable, Sendable {
        case morning, wind, cold, rain, snow, sun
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
}
