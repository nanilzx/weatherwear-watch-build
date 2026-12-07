import Foundation
import XCTest
@testable import WeatherWearCore

final class WatchWidgetSnapshotTests: XCTestCase {
    func testWatchAndWidgetResolveTheSameGroupAfterWatchBridgeSigning() {
        let host = "org.example.weatherwear"
        let configured = "group.\(host)"
        let signedHost = "\(host).ABCDE12345"
        let signed = "group.\(signedHost)"

        for suffix in [".watchkitapp", ".watchkitapp.widget"] {
            XCTAssertEqual(
                WatchWidgetSnapshot.sharedGroupIdentifiers(configured: configured, bundleIdentifier: host + suffix),
                [configured]
            )
            XCTAssertEqual(
                WatchWidgetSnapshot.sharedGroupIdentifiers(configured: configured, bundleIdentifier: signedHost + suffix),
                [signed, configured]
            )
        }
    }

    func testShowsTheNextScheduledActionInTheForecastCityTimeZone() {
        let next = reminder(at: local(13, 30), action: "加防风外套")
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [next]), scheduled: [next])

        let card = widget.card(at: local(12, 20))
        XCTAssertEqual(card.title, "短袖")
        XCTAssertEqual(card.time, "13:30")
        XCTAssertEqual(card.detail, "加防风外套")
        XCTAssertEqual(card.weather, .init(temperature: 23, condition: .partlyCloudy))
    }

    func testAnAlreadyTriggeredReminderIsReplacedByTheNextOne() {
        let first = reminder(at: local(13, 30), action: "加防风外套")
        let second = reminder(at: local(14, 30), action: "带雨具")
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [first, second]), scheduled: [first, second])

        let card = widget.card(at: local(13, 30))
        XCTAssertEqual(card.time, "14:30")
        XCTAssertEqual(card.detail, "带雨具")
    }

    func testFreshOutfitRemainsVisibleWhenNoReminderCouldBeScheduled() {
        let intended = reminder(at: local(13, 30), action: "加防风外套")
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [intended]), scheduled: [])

        let card = widget.card(at: local(12, 20))
        XCTAssertEqual(card.title, "短袖")
        XCTAssertNil(card.time)
        XCTAssertEqual(card.detail, "暂无待发提醒")
    }

    func testWidgetUsesTheRevisedScheduleAndLocalDayBoundary() {
        let beforeMidnight = local(23, 50)
        let old = reminder(at: local(24, 25), action: "加防风外套")
        let revised = reminder(at: local(24, 45), action: "加防风外套、带雨具")
        let plan = ReminderPlan(
            cityName: "上海", timeZoneIdentifier: "Asia/Shanghai", generatedAt: beforeMidnight, fetchedAt: local(23),
            validUntil: local(26), todaySummary: nil, outlook: [], reminders: [old, revised]
        )
        let first = WatchWidgetSnapshot(plan: plan, scheduled: [old])
        let updated = WatchWidgetSnapshot(plan: plan, scheduled: [revised])

        XCTAssertEqual(first.card(at: beforeMidnight).time, "明天 00:25")
        XCTAssertEqual(updated.card(at: beforeMidnight).time, "明天 00:45")
        XCTAssertEqual(updated.card(at: beforeMidnight).narrowDetail, "加防风外套等")
        XCTAssertEqual(updated.card(at: local(24)).time, "00:45")
        XCTAssertEqual(updated.timelineDates(startingAt: beforeMidnight), [
            beforeMidnight, local(24), local(24, 45), local(26)
        ])
    }

    func testUnsyncedWidgetGuidesTheUserToSelectACity() {
        let card = WatchWidgetSnapshot.unsynced.card(at: local(12))

        XCTAssertEqual(card.title, "等待同步")
        XCTAssertEqual(card.detail, "在 iPhone 选择城市")
        XCTAssertNil(card.time)
    }

    func testExpiredForecastHidesAdviceAndOldRemindersAtTheExpiryTime() {
        let next = reminder(at: local(17), action: "加防风外套")
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [next]), scheduled: [next])

        let card = widget.card(at: local(16))
        XCTAssertEqual(card.title, "预报已过期")
        XCTAssertNil(card.time)
        XCTAssertEqual(card.detail, "在 iPhone 刷新天气")
    }

    func testTimelineIncludesHourBoundariesReminderCompletionAndExpiry() {
        let next = reminder(at: local(13, 30), action: "加防风外套")
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [next]), scheduled: [next])

        XCTAssertEqual(
            widget.timelineDates(startingAt: local(12, 20)),
            [local(12, 20), local(13), local(13, 30), local(14), local(15), local(16)]
        )
    }

    func testRebuildingAnExpiredPlanRetainsItsExpiryForTheWidget() {
        let city = WeatherCity(id: 1, name: "上海", region: nil, country: nil, latitude: 31.23, longitude: 121.47)
        let forecast = WeatherForecast(
            city: city, timeZoneIdentifier: "Asia/Shanghai",
            fetchedAt: local(12).addingTimeInterval(-40 * 3600), hours: [hour(at: local(12))]
        )
        let expired = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(12))
        let widget = WatchWidgetSnapshot(plan: expired, scheduled: [])

        XCTAssertEqual(widget.card(at: local(12)).title, "预报已过期")
        XCTAssertTrue(expired.reminders.isEmpty)
    }

    func testExistingReminderWithoutCompactActionStillDecodesAndUsesItsTitle() throws {
        let reminder = reminder(at: local(13, 30), action: "加防风外套")
        let data = try JSONEncoder().encode(reminder)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields.removeValue(forKey: "compactAction")
        let legacyData = try JSONSerialization.data(withJSONObject: fields)
        let legacy = try JSONDecoder().decode(WeatherReminder.self, from: legacyData)
        let widget = WatchWidgetSnapshot(plan: plan(reminders: [legacy]), scheduled: [legacy])

        XCTAssertNil(legacy.compactAction)
        XCTAssertNil(legacy.watchCard)
        XCTAssertEqual(widget.card(at: local(12, 20)).detail, "出门前加件外套")
    }

    private func plan(reminders: [WeatherReminder]) -> ReminderPlan {
        let outfit = OutfitAdvice(layer: .shortSleeves, windproof: false, precipitation: .none, sunProtection: false)
        return ReminderPlan(
            cityName: "上海", timeZoneIdentifier: "Asia/Shanghai", generatedAt: local(12), fetchedAt: local(12),
            validUntil: local(16), todaySummary: nil,
            outlook: [local(12), local(14)].map { OutfitSnapshot(hour: hour(at: $0), outfit: outfit) },
            reminders: reminders
        )
    }

    private func reminder(at trigger: Date, action: String) -> WeatherReminder {
        WeatherReminder(
            id: "\(trigger.timeIntervalSince1970)", kind: .layer, actionIDs: [], triggerAt: trigger,
            title: "出门前加件外套", body: "示例", compactAction: action
        )
    }

    private func hour(at date: Date) -> WeatherHour {
        WeatherHour(
            date: date, temperature: 23, apparentTemperature: 23, windSpeed: 8, windGust: 12,
            rainChance: 10, rainAmount: 0, uvIndex: 2, conditionCode: 2
        )
    }

    private func local(_ hour: Int, _ minute: Int = 0) -> Date {
        ISO8601DateFormatter().date(from: "2026-06-01T16:00:00Z")!
            .addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
}
