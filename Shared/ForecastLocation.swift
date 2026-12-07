import Foundation

struct ForecastLocation: Codable, Equatable, Sendable {
    private(set) var manualCity: WeatherCity? = nil
    private(set) var currentCity: WeatherCity? = nil

    var city: WeatherCity? { currentCity ?? manualCity }
    var usesCurrentLocation: Bool { currentCity != nil }

    mutating func selectManual(_ city: WeatherCity) {
        manualCity = city
        currentCity = nil
    }

    mutating func setCurrent(_ city: WeatherCity) {
        currentCity = city
    }

    mutating func fallBackToManual() {
        currentCity = nil
    }

    static let presets = [
        WeatherCity(id: 1816670, name: "北京", region: nil, country: "中国", latitude: 39.9042, longitude: 116.4074),
        WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.2304, longitude: 121.4737),
        WeatherCity(id: 1809858, name: "广州", region: "广东", country: "中国", latitude: 23.1291, longitude: 113.2644),
        WeatherCity(id: 1795565, name: "深圳", region: "广东", country: "中国", latitude: 22.5431, longitude: 114.0579),
        WeatherCity(
            id: 11876377, name: "光明区", region: "广东", country: "中国", latitude: 22.76615, longitude: 113.93033,
            parentCity: "深圳", countryCode: "CN", timeZoneIdentifier: "Asia/Shanghai"
        ),
        WeatherCity(id: 1808926, name: "杭州", region: "浙江", country: "中国", latitude: 30.2741, longitude: 120.1551),
        WeatherCity(id: 1815286, name: "成都", region: "四川", country: "中国", latitude: 30.5728, longitude: 104.0668)
    ]

    static func presets(matching term: String) -> [WeatherCity] {
        let words = term.split { $0.isWhitespace || $0 == "·" }
        return presets.filter { city in
            let name = city.displayName.replacingOccurrences(of: " · ", with: "")
            return words.allSatisfy { name.localizedCaseInsensitiveContains(String($0)) }
        }
    }
}

enum LocationAuthorization {
    case undetermined, allowed, denied

    enum Action: Equatable {
        case askPermission, locate, unavailable
    }

    func action(userInitiated: Bool) -> Action {
        switch self {
        case .undetermined: userInitiated ? .askPermission : .unavailable
        case .allowed: .locate
        case .denied: .unavailable
        }
    }
}
