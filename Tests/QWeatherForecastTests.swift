import Foundation
import XCTest
@testable import WeatherWearCore

final class QWeatherForecastTests: XCTestCase {
    func testHourlyURLUsesTheDedicatedHostLatitudeThenLongitudeAndLocalTime() throws {
        let city = try XCTUnwrap(ForecastLocation.presets.first { $0.name == "北京" })
        let url = try XCTUnwrap(QWeatherClient.forecastURL(host: " https://test.example.qweatherapi.com/ ", city: city))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "test.example.qweatherapi.com")
        XCTAssertEqual(components.path, "/weather/v1/hourly/39.91/116.41")
        XCTAssertEqual(components.queryItems, [
            .init(name: "hours", value: "48"), .init(name: "localTime", value: "true"), .init(name: "lang", value: "zh")
        ])

        let other = WeatherCity(
            id: 1, name: "悉尼", region: nil, country: nil, latitude: -33.8688, longitude: 151.2093, countryCode: "AU"
        )
        XCTAssertEqual(QWeatherClient.grid(for: other), "-33.87/151.21")
        for host in [
            "http://test.qweatherapi.com", "test.qweatherapi.com.evil.invalid", "test.qweatherapi.com:444",
            "test.qweatherapi.com/path", "test.qweatherapi.com?extra=1", "user@test.qweatherapi.com", "api.qweather.com"
        ] {
            XCTAssertNil(QWeatherCredentials.canonicalHost(host))
        }
    }

    func testHourlyFieldsUseMetricUnitsAndFeedTheExistingWeatherRules() throws {
        let city = try XCTUnwrap(ForecastLocation.presets(matching: "光明区").first)
        let data = try payload([sample(at: "2026-06-05T13:00+08:00", code: "304")])
        let forecast = try QWeatherClient.decodeForecast(data, city: city, fetchedAt: .distantPast)
        let hour = try XCTUnwrap(forecast.hours.first)
        XCTAssertEqual(forecast.provider, .qWeather)
        XCTAssertEqual(forecast.attributions, ["Synthetic forecast attribution"])
        XCTAssertEqual(forecast.timeZoneIdentifier, "Asia/Shanghai")
        XCTAssertEqual(hour.date, utc("2026-06-05T05:00:00Z"))
        XCTAssertEqual(hour.temperature, 23.5, accuracy: 0.001)
        XCTAssertEqual(hour.apparentTemperature, 23, accuracy: 0.001)
        XCTAssertEqual(hour.windSpeed, 28.8, accuracy: 0.001)
        XCTAssertEqual(hour.windGust, 43.2, accuracy: 0.001)
        XCTAssertEqual(hour.rainChance, 63)
        XCTAssertEqual(hour.rainAmount, 0.8)
        XCTAssertEqual(hour.uvIndex, 7)
        XCTAssertEqual(hour.condition, .storm)

        let outfit = OutfitRules.advice(for: hour, warmth: .balanced)
        XCTAssertTrue(outfit.windproof)
        XCTAssertEqual(outfit.precipitation, .rain)
        XCTAssertTrue(outfit.sunProtection)
    }

    func testConditionMappingAndMissingMeasurements() throws {
        let codes = ["100", "101", "104", "305", "404", "507", "999"]
        var rows = codes.enumerated().map { index, code in
            sample(at: "2026-06-05T1\(index):00Z", code: code)
        }
        rows[0].removeValue(forKey: "windGust")
        rows[0]["precipitation"] = ["probability": 63, "amount": ["value": 1, "unit": "mm/h"]]
        rows[0]["uvIndex"] = 16
        rows[6].removeValue(forKey: "precipitation")
        var invalid = sample(at: "2026-06-05T17:00Z", code: "100")
        invalid["wind"] = ["speed": ["value": 10, "unit": "km/h"]]
        rows.append(invalid)
        rows.append(rows[0])
        let city = WeatherCity(id: 1, name: "测试地点", region: nil, country: nil, latitude: 0, longitude: 0)
        let forecast = try QWeatherClient.decodeForecast(payload(Array(rows.reversed())), city: city, fetchedAt: .distantPast)
        XCTAssertEqual(forecast.hours.map(\.condition), [.clear, .partlyCloudy, .overcast, .rain, .snow, .fog, .unknown])
        let first = try XCTUnwrap(forecast.hours.first)
        XCTAssertEqual(first.windGust, first.windSpeed)
        XCTAssertNil(first.rainChance)
        XCTAssertNil(first.rainAmount)
        XCTAssertNil(first.uvIndex)
        XCTAssertThrowsError(try QWeatherClient.decodeForecast(payload([invalid]), city: city, fetchedAt: .distantPast))
    }

    func testAnOffsetFromTheForecastSurvivesWithoutAPlaceTimeZone() throws {
        let city = WeatherCity(id: 1, name: "测试地点", region: nil, country: nil, latitude: 0, longitude: 0)
        let rows = [
            sample(at: "2026-06-05T08:00:00.000+05:45", code: "100"),
            sample(at: "2026-06-05T07:00+05:45", code: "100")
        ]
        let forecast = try QWeatherClient.decodeForecast(payload(rows), city: city, fetchedAt: .distantPast)
        let zone = try XCTUnwrap(TimeZone(identifier: forecast.timeZoneIdentifier))
        XCTAssertEqual(forecast.hours.map(\.date), [utc("2026-06-05T01:15:00Z"), utc("2026-06-05T02:15:00Z")])
        XCTAssertEqual(forecast.hours.map { WeatherDisplay.clock($0.date, in: zone) }, ["07:00", "08:00"])
    }

    func testBothLocalOffsetsAreRespectedAtDaylightSavingTransition() throws {
        let city = WeatherCity(id: 1, name: "测试地点", region: nil, country: nil, latitude: 33, longitude: -118)
        let dates = ["2026-03-08T01:00-08:00", "2026-03-08T03:00-07:00"]
        let rows = dates.map { sample(at: $0, code: "100") }
        let forecast = try QWeatherClient.decodeForecast(payload(rows), city: city, fetchedAt: .distantPast)
        let zone = try XCTUnwrap(TimeZone(identifier: forecast.timeZoneIdentifier))
        XCTAssertEqual(forecast.hours.map(\.date), [utc("2026-03-08T09:00:00Z"), utc("2026-03-08T10:00:00Z")])
        XCTAssertEqual(forecast.hours.map { WeatherDisplay.clock($0.date, in: zone) }, ["01:00", "03:00"])
    }

    func testRollingHoursStillPlanAfternoonChangesWithoutADepartureForecast() throws {
        let city = try XCTUnwrap(ForecastLocation.presets(matching: "光明区").first)
        let now = utc("2026-06-05T03:20:00Z")
        let rows = [
            sample(at: "2026-06-05T12:00+08:00", code: "100", wet: false),
            sample(at: "2026-06-05T13:00+08:00", code: "100", wet: false),
            sample(at: "2026-06-05T14:00+08:00", code: "305"),
            sample(at: "2026-06-05T15:00+08:00", code: "305")
        ]
        let forecast = try QWeatherClient.decodeForecast(payload(rows), city: city, fetchedAt: now)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: now)
        let rain = try XCTUnwrap(plan.reminders.first { $0.kind == .rain })
        XCTAssertEqual(rain.triggerAt, utc("2026-06-05T05:30:00Z"))
        XCTAssertNil(plan.todaySummary)
        XCTAssertEqual(plan.todayPreparation, [
            .init(icon: .umbrella, title: "带伞哦", timing: "14:00 前后可能下雨")
        ])
        XCTAssertFalse(plan.reminders.contains { $0.kind == .morning })
        XCTAssertEqual(rain.watchCard?.qWeatherAttributions, forecast.attributions)
    }

    func testRollingForecastStartingWithRainStillWarnsWhenNoCurrentHourIsAvailable() throws {
        let city = try XCTUnwrap(ForecastLocation.presets(matching: "光明区").first)
        let now = utc("2026-06-05T03:45:00Z")
        let rows = [
            sample(at: "2026-06-05T12:00+08:00", code: "305"),
            sample(at: "2026-06-05T13:00+08:00", code: "305")
        ]
        let forecast = try QWeatherClient.decodeForecast(payload(rows), city: city, fetchedAt: now)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: now)
        XCTAssertEqual(plan.reminders.map(\.kind), [.rain])
        let noon = utc("2026-06-05T04:00:00Z")
        let zone = try XCTUnwrap(TimeZone(identifier: plan.timeZoneIdentifier ?? ""))
        let synced = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(plan))
        for minute in [0, 5, 10] {
            let time = now.addingTimeInterval(Double(minute * 60))
            XCTAssertNil(synced.snapshot(at: time))
            let display = try XCTUnwrap(synced.displaySnapshot(at: time))
            XCTAssertEqual(display.hour.date, noon)
            XCTAssertEqual(display.forecastLabel(at: time, in: zone), "12:00 预报")
            XCTAssertEqual(display.outfit.precipitation, .rain)
            let widget = WatchWidgetSnapshot(plan: synced, scheduled: []).card(at: time)
            XCTAssertEqual(widget.weatherLabel, "12:00 预报 · 和风天气")
        }
        XCTAssertEqual(synced.displaySnapshot(at: noon), synced.snapshot(at: noon))
        XCTAssertNil(synced.displaySnapshot(at: noon)?.forecastLabel(at: noon, in: zone))
        XCTAssertEqual(plan.reminders.first?.watchCard?.detail, "12:00 前后可能下雨")
        XCTAssertNil(plan.todaySummary)
        XCTAssertTrue(plan.pending(at: utc("2026-06-05T04:00:00Z")).isEmpty)
    }

    private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func payload(_ rows: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "metadata": ["attributions": ["Synthetic forecast attribution"]], "hours": rows
        ])
    }

    private func sample(at time: String, code: String, wet: Bool = true) -> [String: Any] {
        [
            "forecastTime": time, "condition": ["code": code, "text": "测试天气"],
            "temperature": ["value": 23.5, "unit": "°C"], "feelsLike": ["value": 23, "unit": "°C"],
            "wind": ["speed": ["value": 8, "unit": "m/s"]],
            "windGust": ["value": 12, "unit": "m/s"],
            "precipitation": [
                "type": wet ? "rain" : "none", "amount": ["value": wet ? 0.8 : 0, "unit": "mm"],
                "probability": wet ? 0.63 : 0
            ],
            "uvIndex": 7
        ]
    }
}
