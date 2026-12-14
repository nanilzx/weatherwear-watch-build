import Foundation
import XCTest
@testable import WeatherWearCore

final class CareReminderTests: XCTestCase {
    func testSunnyNoonToWindyDinnerSurvivesRefreshAndWatchDelivery() throws {
        let forecast = forecast(
            [26, 27, 26, 24, 23, 22, 18, 15, 14], start: 12,
            winds: [3, 4, 4, 6, 8, 11, 19, 20, 18]
        )
        let early = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(12))
        let pending = early.pending(at: local(12))
        XCTAssertEqual(pending.map(\.kind), [.layer])
        let alert = try XCTUnwrap(pending.first)
        XCTAssertEqual(alert.triggerAt, local(18).addingTimeInterval(-1800))
        XCTAssertEqual(alert.title, "晚上风大，有点冷")
        let card = try XCTUnwrap(alert.watchCard)
        XCTAssertEqual(card.careForecast, "18:00  体感 18°C")
        XCTAssertEqual(card.detail, "中午还暖洋洋的，\n晚上就凉下来啦，\n记得注意保暖哦。")
        XCTAssertEqual(card.qWeatherAttributions, [])
        XCTAssertEqual(WatchNotificationPayload.card(from: try WatchNotificationPayload.userInfo(for: card)), card)
        let late = local(18).addingTimeInterval(-300)
        let revised = ReminderPlanner.plan(for: forecast, preferences: .init(), now: late)
        XCTAssertTrue(revised.pending(at: late, handledIDs: Set(alert.actionIDs)).isEmpty)
        let ongoing = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(18))
        XCTAssertTrue(ongoing.pending(at: local(18)).isEmpty)
    }

    func testOneHourDropDoesNotRequireAClothingChangeAndRespectsWarmth() {
        XCTAssertEqual(care([16, 13]).first?.title, "一下子冷了好多")
        XCTAssertTrue(care([16, 13.1]).isEmpty)
        XCTAssertEqual(care([24, 21]).count, 1)
        XCTAssertTrue(care([25, 22]).isEmpty)
        XCTAssertTrue(care([35, 28, 27]).isEmpty)
        XCTAssertEqual(care([25, 23], warmth: .runsCold).count, 1)
        XCTAssertTrue(care([26, 24], warmth: .runsCold).isEmpty)
        XCTAssertTrue(care([22, 19], warmth: .runsWarm).isEmpty)
        XCTAssertEqual(care([23, 19], warmth: .runsWarm).count, 1)
    }

    func testThreeHourCoolingAndDaytimePeakAreIndependent() {
        XCTAssertEqual(care([21, 20, 19, 17, 17]).first?.changeAt, local(13))
        XCTAssertTrue(care([21, 20, 19, 17, 20]).isEmpty)
        XCTAssertTrue(care([21, 20, 19, 18, 18]).isEmpty)
        let gradual = care([26, 25, 24, 23, 22, 21, 20, 20], start: 12)
        XCTAssertEqual(gradual.map(\.title), ["晚上有点凉哦"])
        XCTAssertEqual(gradual.first?.changeAt, local(18))
        XCTAssertTrue(care([26, 25, 24, 23, 22, 21, 21], start: 12).isEmpty)
    }

    func testSustainedWindNeedsBothRiseAndColdOrCooling() {
        let steady = [5.0, 8, 10, 15, 15]
        let cooling = [22.0, 22, 21, 20, 20]
        XCTAssertEqual(care(cooling, winds: steady).first?.title, "外面起风啦")
        XCTAssertTrue(care(cooling, winds: [6, 8, 10, 15, 15]).isEmpty)
        XCTAssertTrue(care(cooling, winds: [4, 8, 10, 14, 14]).isEmpty)
        XCTAssertTrue(care(cooling, winds: [4, 8, 10, 16, 5]).isEmpty)
        XCTAssertTrue(care([21, 21, 21, 20, 20], winds: steady).isEmpty)
        let coldWind = [7.0, 8, 9, 15, 15]
        XCTAssertEqual(care([9, 9, 9, 9, 9], winds: coldWind).first?.title, "外面风有点大哦")
        XCTAssertTrue(care([15, 15, 15, 15, 15], winds: coldWind).isEmpty)
        XCTAssertTrue(care([9, 9, 9, 9, 9], winds: [8, 8, 9, 15, 15]).isEmpty)
    }

    func testGapsDoNotInventAnHourlyDropOrACalmWindBaseline() {
        let full = forecast([18, 18, 14], winds: [16, 16, 16])
        let data = WeatherForecast(
            city: full.city, timeZoneIdentifier: full.timeZoneIdentifier, fetchedAt: full.fetchedAt,
            hours: full.hours.filter { $0.date != local(11) }
        )
        let plan = ReminderPlanner.plan(for: data, preferences: .init(), now: local(9))
        XCTAssertTrue(plan.reminders.isEmpty)
        XCTAssertTrue(care([9, 9, 9], winds: [7, 16, 16]).isEmpty)
    }

    func testSameEpisodeCooldownEscalationAndTwoPerDayLimit() {
        XCTAssertEqual(care([23, 20, 18, 17, 16, 16, 16]).count, 1)
        XCTAssertEqual(care([23, 20, 22, 19, 19]).count, 1)
        XCTAssertEqual(care([23, 20, 20, 20, 20, 17]).compactMap(\.changeAt), [local(11), local(15)])
        let data = forecast([23, 20, 18, 15, 10, 5, 4])
        let day = ReminderPlanner.plan(for: data, preferences: .init(), now: local(9))
        let alerts = day.reminders.filter { $0.kind == .layer }
        XCTAssertEqual(alerts.compactMap(\.changeAt), [local(11), local(13)])
        XCTAssertEqual(Set(alerts.map(\.id)).count, 2)
        let refreshed = ReminderPlanner.plan(for: data, preferences: .init(), now: local(12))
        XCTAssertEqual(refreshed.reminders, Array(alerts.dropFirst()))
    }

    func testCareCoincidingWithMorningAppearsExactlyOnce() {
        let data = forecast([21, 21, 18, 18], start: 6)
        let plan = ReminderPlanner.plan(for: data, preferences: .init(), now: local(6))
        let pending = plan.pending(at: local(6))
        XCTAssertEqual(pending.map(\.kind), [.morning])
        XCTAssertEqual(pending.first?.watchCard?.actions.map(\.title), ["记得保暖哦"])
        XCTAssertEqual(plan.pending(at: local(8).addingTimeInterval(-900)).map(\.kind), [.layer])
    }

    private func care(
        _ values: [Double], start: Int = 10, winds: [Double] = [], warmth: WarmthPreference = .balanced
    ) -> [WeatherReminder] {
        let data = forecast(values, start: start, winds: winds)
        let plan = ReminderPlanner.plan(for: data, preferences: .init(warmth: warmth), now: local(6))
        return plan.reminders.filter { $0.kind == .layer }
    }

    private func forecast(_ values: [Double], start: Int = 10, winds: [Double] = []) -> WeatherForecast {
        let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
        let hours = values.enumerated().map { index, value in
            WeatherHour(
                date: local(start + index), temperature: value, apparentTemperature: value,
                windSpeed: winds.isEmpty ? 5 : winds[index], windGust: 25, rainChance: 0,
                rainAmount: 0, uvIndex: nil, conditionCode: 0
            )
        }
        return WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(6), hours: hours, source: .qWeather)
    }

    private func local(_ hour: Int) -> Date {
        ISO8601DateFormatter().date(from: "2026-06-01T16:00:00Z")!.addingTimeInterval(Double(hour) * 3600)
    }
}
