import Foundation
import XCTest
@testable import WeatherWearCore

final class ForecastRulesTests: XCTestCase {
    func testSustainedWindRequiresAnOuterLayerEvenAtUnchangedTemperature() throws {
        let forecast = makeForecast(windyHours: 14...16)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))

        let change = try XCTUnwrap(plan.reminders.first { $0.kind == .layer })
        XCTAssertEqual(change.triggerAt, instant("2026-06-02T05:30:00Z"))
        XCTAssertTrue(change.body.contains("防风"))
        let card = try XCTUnwrap(change.watchCard)
        XCTAssertEqual(card.style, .wind)
        XCTAssertEqual(card.heading, "添衣")
        XCTAssertEqual(card.title, "防风外套")
        XCTAssertEqual(card.detail, "14:00 起风变大")
        XCTAssertEqual(card.secondaryDetail, "体感 23°C")
        let morning = try XCTUnwrap(plan.reminders.first { $0.kind == .morning })
        XCTAssertTrue(morning.body.contains("短袖"))
        XCTAssertTrue(morning.body.contains("防风"))
    }

    func testAnIsolatedGustDoesNotScheduleAnOuterLayerReminder() {
        let forecast = makeForecast(windyHours: 14...14)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        XCTAssertFalse(plan.reminders.contains { $0.kind == .layer })
    }

    func testAColderAfternoonCanRequireMoreLayersWithCalmWind() throws {
        let forecast = makeForecast(coldHours: 15...17)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))

        let change = try XCTUnwrap(plan.reminders.first { $0.kind == .layer })
        XCTAssertEqual(change.triggerAt, instant("2026-06-02T06:30:00Z"))
        XCTAssertTrue(change.body.contains("外套"))
        XCTAssertEqual(change.watchCard?.style, .cold)
        XCTAssertEqual(change.watchCard?.detail, "15:00 体感转凉")
        XCTAssertEqual(change.watchCard?.secondaryDetail, "体感 10°C")
    }

    func testRainAndUVCanBothAffectTheOutfit() {
        let condition = WeatherHour(
            date: local(12), temperature: 28, apparentTemperature: 28, windSpeed: 8,
            windGust: 15, rainChance: 75, rainAmount: 0.6, uvIndex: 7, conditionCode: 80
        )
        let advice = OutfitRules.advice(for: condition, warmth: .balanced)
        XCTAssertEqual(advice.layer, .shortSleeves)
        XCTAssertEqual(advice.precipitation, .rain)
        XCTAssertTrue(advice.sunProtection)
    }

    func testSnowyConditionsSuggestSnowGearEvenWithHighPrecipitationChance() {
        let condition = WeatherHour(
            date: local(12), temperature: -2, apparentTemperature: -3, windSpeed: 12,
            windGust: 18, rainChance: 95, rainAmount: 0, uvIndex: 1, conditionCode: 73
        )
        XCTAssertEqual(OutfitRules.advice(for: condition, warmth: .balanced).precipitation, .snow)
    }

    func testMorningUsesTheForecastCityTimeZone() throws {
        let plan = ReminderPlanner.plan(for: makeForecast(), preferences: .init(), now: local(6))
        let morning = try XCTUnwrap(plan.reminders.first { $0.kind == .morning })
        XCTAssertEqual(morning.triggerAt, instant("2026-06-01T23:30:00Z"))
    }

    func testMorningCardUsesDepartureWeatherAndTimedCarryItems() throws {
        let forecast = makeForecast(windyHours: 14...16, rainHours: 16...17)
        var preferences = ReminderPreferences()
        preferences.changesEnabled = false
        let plan = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(6))
        let morning = try XCTUnwrap(plan.reminders.first)
        let decoded = try JSONDecoder().decode(WeatherReminder.self, from: JSONEncoder().encode(morning))
        let card = try XCTUnwrap(decoded.watchCard)

        XCTAssertEqual(plan.reminders.map(\.kind), [.morning])
        XCTAssertEqual(card.title, "短袖出门")
        XCTAssertEqual(card.detail, "上午 23°C")
        XCTAssertEqual(card.actions, [
            .init(icon: .jacket, title: "带防风外套", timing: "14:00 起风大"),
            .init(icon: .umbrella, title: "带伞", timing: "16:00 前后可能下雨")
        ])
    }

    func testMorningPreparationItemsSurvivePlanSyncAndNotificationPayload() throws {
        let jacket = WatchNotificationCard.Action(icon: .jacket, title: "带防风外套", timing: "14:00 起风大")
        let umbrella = WatchNotificationCard.Action(icon: .umbrella, title: "带伞", timing: "16:00 前后可能下雨")
        let cases: [(forecast: WeatherForecast, actions: [WatchNotificationCard.Action])] = [
            (makeForecast(), []),
            (makeForecast(windyHours: 14...16), [jacket]),
            (makeForecast(rainHours: 16...17), [umbrella]),
            (makeForecast(windyHours: 14...16, rainHours: 16...17), [jacket, umbrella])
        ]

        for (forecast, actions) in cases {
            let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
            let original = try XCTUnwrap(plan.reminders.first { $0.kind == .morning }?.watchCard)
            XCTAssertEqual(original.actions, actions)

            let synced = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(plan))
            XCTAssertEqual(synced.todayPreparation, actions)
            let card = try XCTUnwrap(synced.reminders.first { $0.kind == .morning }?.watchCard)
            XCTAssertEqual(card, original)

            let userInfo = try WatchNotificationPayload.userInfo(for: card)
            let data = try PropertyListSerialization.data(fromPropertyList: userInfo, format: .binary, options: 0)
            let restored = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            let delivered = try XCTUnwrap(restored as? [AnyHashable: Any])
            XCTAssertEqual(WatchNotificationPayload.card(from: delivered), original)
        }
    }

    func testARevisedForecastMovesTheSamePendingReminderAndKeepsItsIdentity() throws {
        let before = ReminderPlanner.plan(
            for: makeForecast(windyHours: 14...16), preferences: .init(), now: local(6)
        )
        let revision = ReminderPlanner.plan(
            for: makeForecast(windyHours: 16...18), preferences: .init(), now: local(8)
        )
        let previous = try XCTUnwrap(before.reminders.first { $0.kind == .layer })
        let replacement = try XCTUnwrap(revision.reminders.first { $0.kind == .layer })
        XCTAssertEqual(previous.id, replacement.id)
        XCTAssertEqual(replacement.triggerAt, instant("2026-06-02T07:30:00Z"))
        XCTAssertEqual(replacement.watchCard?.detail, "16:00 起风变大")
        XCTAssertFalse(revision.pending(at: local(8), handledIDs: Set(previous.actionIDs)).contains(replacement))
    }

    func testExpiredForecastProducesNoSchedulingInstructions() {
        let forecast = makeForecast(windyHours: 14...16)
        let stale = ReminderPlanner.plan(
            for: forecast, preferences: .init(), now: local(6).addingTimeInterval(40 * 3600)
        )
        XCTAssertTrue(stale.reminders.isEmpty)
        XCTAssertNil(stale.current)
    }

    func testDifferentActionsAtTheSameHourShareOneNotification() throws {
        let forecast = makeForecast(windyHours: 14...16, rainHours: 14...15)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        let afternoon = plan.reminders.filter { $0.kind != .morning }
        XCTAssertEqual(afternoon.count, 1)
        let notification = try XCTUnwrap(afternoon.first)
        XCTAssertEqual(notification.actionIDs.count, 2)
        XCTAssertTrue(notification.body.contains("雨具"))
        XCTAssertEqual(notification.watchCard?.actions, [
            .init(icon: .umbrella, title: "带伞", timing: "14:00 前后可能下雨")
        ])
    }

    func testDecoderSkipsRowsWithMissingEssentialMeasurements() throws {
        let payload = Data("""
        {
          "timezone": "Asia/Shanghai",
          "hourly": {
            "time": [1780358400, 1780362000, 1780365600],
            "temperature_2m": [25, 26, 27],
            "apparent_temperature": [24, null, 26],
            "wind_speed_10m": [12, 14, 16],
            "precipitation_probability": [55, 5],
            "uv_index": [6],
            "weather_code": [80, 1, 2]
          }
        }
        """.utf8)
        let decoded = try OpenMeteoClient.decodeForecast(payload, city: city, fetchedAt: local(6))
        XCTAssertEqual(decoded.hours.map(\.apparentTemperature), [24, 26])
        XCTAssertEqual(decoded.hours.first?.rainChance, 55)
        XCTAssertNil(decoded.hours.last?.rainChance)
        XCTAssertEqual(decoded.hours.last?.windGust, 16)
    }

    private var city: WeatherCity {
        WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
    }

    private func makeForecast(
        windyHours: ClosedRange<Int>? = nil,
        coldHours: ClosedRange<Int>? = nil,
        rainHours: ClosedRange<Int>? = nil
    ) -> WeatherForecast {
        let hours = (6...21).map { hour in
            let windy = windyHours?.contains(hour) == true
            let cold = coldHours?.contains(hour) == true
            let rainy = rainHours?.contains(hour) == true
            return WeatherHour(
                date: local(hour), temperature: cold ? 11 : 23, apparentTemperature: cold ? 10 : 23,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: rainy ? 80 : 10, rainAmount: rainy ? 0.8 : 0,
                uvIndex: 2, conditionCode: rainy ? 80 : 2
            )
        }
        return WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(6), hours: hours)
    }

    private func local(_ hour: Int) -> Date {
        instant("2026-06-01T16:00:00Z").addingTimeInterval(Double(hour) * 3600)
    }

    private func instant(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}
