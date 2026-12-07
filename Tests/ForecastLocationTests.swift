import Foundation
import XCTest
@testable import WeatherWearCore

final class ForecastLocationTests: XCTestCase {
    func testFirstUsePromptsOnlyFromTheLocationPickerAndPersistsTheChoice() throws {
        var location = ForecastLocation()
        XCTAssertNil(location.city)
        XCTAssertEqual(LocationAuthorization.undetermined.action(userInitiated: false), .unavailable)
        XCTAssertEqual(LocationAuthorization.undetermined.action(userInitiated: true), .askPermission)
        XCTAssertEqual(LocationAuthorization.allowed.action(userInitiated: true), .locate)

        let fix = currentCity(latitude: 22.767, longitude: 113.931, district: "光明区")
        location.setCurrent(fix)
        let reopened = try JSONDecoder().decode(ForecastLocation.self, from: JSONEncoder().encode(location))
        XCTAssertTrue(reopened.usesCurrentLocation)
        XCTAssertEqual(reopened.city?.displayName, "深圳 · 光明区")
        XCTAssertEqual(LocationAuthorization.allowed.action(userInitiated: false), .locate)
    }

    func testDenialPreservesManualSelectionAndAllowsChoosingADistrict() throws {
        XCTAssertEqual(LocationAuthorization.denied.action(userInitiated: true), .unavailable)
        XCTAssertEqual(LocationAuthorization.denied.action(userInitiated: false), .unavailable)
        let shenzhen = try XCTUnwrap(ForecastLocation.presets.first { $0.name == "深圳" })
        var location = ForecastLocation(manualCity: shenzhen)
        location.setCurrent(currentCity(latitude: 22.53, longitude: 113.92, district: "南山区"))
        location.fallBackToManual()
        XCTAssertEqual(location.city, shenzhen)

        let district = try XCTUnwrap(ForecastLocation.presets(matching: "深圳 光明区").first)
        location.selectManual(district)
        XCTAssertFalse(location.usesCurrentLocation)
        XCTAssertEqual(location.city?.displayName, "深圳 · 光明区")
        XCTAssertNotEqual(location.city?.latitude, shenzhen.latitude)
    }

    func testMovingReplacesWatchRemindersAndWidgetData() throws {
        let now = ISO8601DateFormatter().date(from: "2026-06-04T22:20:00Z")!
        let oldCity = currentCity(latitude: 22.53, longitude: 113.92, district: "南山区")
        let newCity = currentCity(latitude: 22.767, longitude: 113.931, district: "光明区")
        var location = ForecastLocation()
        location.setCurrent(oldCity)
        let oldPlan = plan(in: oldCity, temperature: 25, now: now)
        let oldIDs = oldPlan.pending(at: now).map(\.id)
        XCTAssertEqual(oldIDs.count, 1)

        location.setCurrent(newCity)
        let place = try XCTUnwrap(location.city)
        let emptyDuringRefresh = ReminderPlan.empty(cityName: place.displayName, at: now)
        XCTAssertTrue(emptyDuringRefresh.pending(at: now).isEmpty)
        let replacement = plan(in: place, temperature: 15, now: now)
        let synced = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(replacement))
        let stillPending = synced.pending(at: now, handledIDs: Set(oldIDs))
        XCTAssertEqual(stillPending.count, 1)
        XCTAssertEqual(synced.cityName, "深圳 · 光明区")
        XCTAssertEqual(
            ReminderPlan.obsoleteNotificationIDs(oldIDs + ["weatherWear.test"], keeping: Set(stillPending.map(\.id))),
            oldIDs
        )
        let widget = WatchWidgetSnapshot(plan: synced, scheduled: stillPending).card(at: now)
        XCTAssertEqual(widget.weather?.temperature, 15)
        XCTAssertEqual(widget.time, "07:30")
        XCTAssertEqual(widget.weatherLabel, "现在穿 · 和风天气")
    }

    func testOldStoredCityStillDecodes() throws {
        let data = Data(#"{"id":1795565,"name":"深圳","admin1":"广东","country":"中国","latitude":22.5431,"longitude":114.0579}"#.utf8)
        let city = try JSONDecoder().decode(WeatherCity.self, from: data)
        let location = ForecastLocation(manualCity: city)
        XCTAssertEqual(location.city?.displayName, "深圳")
        XCTAssertFalse(location.usesCurrentLocation)
        XCTAssertTrue(city.isInMainlandChina)
    }

    private func currentCity(latitude: Double, longitude: Double, district: String) -> WeatherCity {
        WeatherCity(
            id: WeatherCity.coordinateID(latitude: latitude, longitude: longitude, isCurrent: true),
            name: district, region: "广东", country: "中国", latitude: latitude, longitude: longitude,
            parentCity: "深圳", countryCode: "CN", timeZoneIdentifier: "Asia/Shanghai"
        )
    }

    private func plan(in city: WeatherCity, temperature: Double, now: Date) -> ReminderPlan {
        let beforeDeparture = ISO8601DateFormatter().date(from: "2026-06-04T22:00:00Z")!
        let hours = (0..<5).map { index in
            WeatherHour(
                date: beforeDeparture.addingTimeInterval(Double(index) * 3600),
                temperature: temperature, apparentTemperature: temperature, windSpeed: 0, windGust: 0,
                rainChance: 0, rainAmount: 0, uvIndex: 0, conditionCode: 0
            )
        }
        let forecast = WeatherForecast(
            city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: now, hours: hours, source: .qWeather
        )
        return ReminderPlanner.plan(for: forecast, preferences: .init(), now: now)
    }
}
