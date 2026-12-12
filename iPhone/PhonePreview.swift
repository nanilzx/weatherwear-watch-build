#if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
import SwiftUI

enum PhonePreview: String {
    case morning, morningDark = "morning-dark", today, night, cities, settings, empty
    case forecastGap = "forecast-gap"
    case weatherSource = "weather-source"

    static var requested: Self? {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--weatherwear-preview"), arguments.indices.contains(flag + 1) else {
            return nil
        }
        return Self(rawValue: arguments[flag + 1])
    }

    var isMorning: Bool { self == .morning || self == .morningDark }

    var now: Date {
        if isMorning { return Self.localDate(7, 20) }
        return self == .night ? Self.localDate(20, 48) : Self.localDate(12, 56)
    }

    var forecast: WeatherForecast? {
        guard self != .empty, self != .weatherSource,
              let city = ForecastLocation.presets(matching: "光明区").first else { return nil }
        let night = self == .night
        let start = isMorning ? 7 : (night ? 20 : 12)
        let firstHour = self == .forecastGap ? start + 1 : start
        let normalTemperature: Double = isMorning ? 23 : 22
        let normalApparent: Double = isMorning ? 24 : 23
        let uv: Double = night ? 0 : (isMorning ? 2 : 3)
        let hours = (firstHour...(start + 16)).map { hour -> WeatherHour in
            let windy = !night && (14...15).contains(hour)
            let rainy = !night && ((16...17).contains(hour) || (!isMorning && hour == 21))
            let temperature: Double = night ? (hour < 23 ? 15 : 14) : (rainy ? 20 : windy ? 21 : normalTemperature)
            return WeatherHour(
                date: Self.localDate(hour), temperature: temperature,
                apparentTemperature: night ? 18 : windy || rainy ? 17 : normalApparent,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: rainy ? 80 : 10, rainAmount: rainy ? 0.8 : 0,
                uvIndex: uv, conditionCode: rainy ? 61 : night && hour >= 23 ? 3 : 0
            )
        }
        return WeatherForecast(
            city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: Self.localDate(start, isMorning ? 15 : (night ? 42 : 48)),
            hours: hours, source: .qWeather
        )
    }

    private static func localDate(_ hour: Int, _ minute: Int = 0) -> Date {
        let midnight = ISO8601DateFormatter().date(from: "2026-06-01T16:00:00Z")!
        return midnight.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
}

@MainActor
struct PhonePreviewView: View {
    let preview: PhonePreview
    @StateObject private var store: PhoneStore

    init(preview: PhonePreview) {
        self.preview = preview
        _store = StateObject(wrappedValue: PhoneStore(preview: preview))
    }

    var body: some View {
        Group {
            switch preview {
            case .morning, .morningDark, .today, .night, .empty, .forecastGap:
                TodayView(store: store, previewTime: preview.now)
            case .cities:
                CityPickerView(store: store)
            case .settings:
                ReminderSettingsView(store: store)
            case .weatherSource:
                NavigationStack { QWeatherSettingsView(store: store) }
            }
        }
        .preferredColorScheme(preview == .morning ? .light : .dark)
        .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
    }
}
#endif
