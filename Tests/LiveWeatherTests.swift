import Foundation
import XCTest
@testable import WeatherWearCore

final class LiveWeatherTests: XCTestCase {
    private let city = WeatherCity(id: 1, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
    private let now = ISO8601DateFormatter().date(from: "2026-12-20T04:00:00Z")!
    private func time(_ seconds: Double) -> Date { now.addingTimeInterval(seconds) }
    private func hour(_ seconds: Double, _ degrees: Double = 16, code: Int = 0) -> WeatherHour {
        WeatherHour(date: time(seconds), temperature: degrees, apparentTemperature: degrees, windSpeed: 4, windGust: 5,
                    rainChance: nil, rainAmount: nil, uvIndex: nil, conditionCode: code)
    }
    private func forecast(_ hours: [WeatherHour], fetched: Double = 0) -> WeatherForecast {
        WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: time(fetched), hours: hours)
    }
    private func plan(_ weather: WeatherForecast) -> ReminderPlan {
        ReminderPlanner.plan(for: weather, preferences: .init(), now: now)
    }

    func testCurrentExpiresWithoutChangingHourlyForecastOrAdvice() throws {
        var weather = forecast([hour(0), hour(3600)])
        let original = plan(weather)
        weather.observation = hour(-600, 3)
        let updated = plan(weather)
        XCTAssertEqual(original.reminders, updated.reminders)
        XCTAssertEqual(original.outlook, updated.outlook)
        XCTAssertEqual(updated.current?.outfit.layer, .downJacket)
        XCTAssertEqual(updated.freshness(at: now), "实况 · 10 分钟前")
        XCTAssertEqual(updated.displaySnapshot(at: time(1200))?.outfit.layer, .sweater)
        let watch = WatchWidgetSnapshot(plan: updated, scheduled: [])
        let cached = try JSONDecoder().decode(WatchWidgetSnapshot.self, from: JSONEncoder().encode(watch))
        XCTAssertEqual(cached.card(at: now).weather?.temperature, 3)
        XCTAssertTrue(cached.timelineDates(startingAt: now).contains(time(1200)))
        XCTAssertEqual(cached.card(at: time(1200)).weather?.temperature, 16)
    }

    func testMorningUsesObservationValidAtDeliveryAndMentionsShortRain() throws {
        let seven = -5.0 * 3600
        let refresh = time(seven + 1200)
        var data = forecast([hour(seven, 20), hour(seven + 3600, 18), hour(seven + 7200, 19)], fetched: seven + 1200)
        data.observation = hour(seven + 900, 3)
        data.nextRain = time(seven + 4200)
        let revised = ReminderPlanner.plan(for: data, preferences: .init(), now: refresh)
        let report = try XCTUnwrap(revised.reminders.first { $0.kind == .morning })
        XCTAssertTrue(report.body.contains("羽绒服"))
        XCTAssertTrue(report.body.contains("08:10"))
        XCTAssertFalse(report.body.contains("没什么雨雪"))
        XCTAssertTrue(revised.pending(at: refresh).contains { $0.kind == .rain })
        data.observation = hour(seven, 3)
        let fallback = ReminderPlanner.plan(for: data, preferences: .init(), now: refresh)
        XCTAssertFalse(try XCTUnwrap(fallback.reminders.first { $0.kind == .morning }).body.contains("羽绒服"))
    }

    func testFutureOnlyRefreshPreservesAgeOfCachedMorningForecast() throws {
        let seven = -5.0 * 3600
        let old = forecast([hour(seven), hour(seven + 3600)], fetched: seven - 7 * 3600)
        let first = forecast([hour(seven + 3600)], fetched: seven + 300).mergingHistory(from: old)
        let second = forecast([hour(seven + 3600)], fetched: seven + 600).mergingHistory(from: first)
        let result = ReminderPlanner.plan(for: second, preferences: .init(), now: second.fetchedAt)
        let morning = try XCTUnwrap(result.reminders.first { $0.kind == .morning })
        XCTAssertEqual(morning.departureForecastDate, old.fetchedAt)
        XCTAssertNotNil(morning.markingOldForecast(fetchedAt: second.fetchedAt).watchCard?.freshnessWarning)
    }

    func testObservedCoolingCancelsFalseDropButKeepsHourlyForecast() throws {
        var data = forecast([hour(0, 20), hour(3600, 15)], fetched: 1200)
        let original = ReminderPlanner.plan(for: data, preferences: .init(), now: time(1200))
        let cooling = try XCTUnwrap(original.reminders.first { $0.kind == .layer })
        data.observation = hour(900, 13)
        let revised = ReminderPlanner.plan(for: data, preferences: .init(), now: time(1200))
        XCTAssertEqual(original.outlook, revised.outlook)
        XCTAssertFalse(revised.reminders.contains { $0.kind == .layer })
        XCTAssertEqual(ReminderPlan.obsoleteNotificationIDs([cooling.id], keeping: Set(revised.reminders.map(\.id))), [cooling.id])
    }

    func testChangingMorningTimeAfterDeliveryDoesNotRepeatItForNewRain() throws {
        let seven = -5.0 * 3600
        let data = forecast([hour(seven), hour(seven + 3600), hour(seven + 7200, code: 61)], fetched: seven)
        let first = ReminderPlanner.plan(for: data, preferences: .init(), now: time(seven))
        let delivered = try XCTUnwrap(first.reminders.first { $0.kind == .morning })
        var changed = ReminderPreferences()
        changed.morningHour = 8
        let revised = ReminderPlanner.plan(for: data, preferences: changed, now: time(seven + 3000))
        let pending = revised.pending(at: time(seven + 3000), handledIDs: Set(delivered.actionIDs))
        XCTAssertEqual(pending.map(\.kind), [.rain])

        let scheduled = Dictionary(uniqueKeysWithValues: delivered.actionIDs.map { ($0, delivered.triggerAt) })
        changed.device = .phone
        changed.switchDevice(to: .watch, at: time(seven + 3000), previousSchedule: scheduled)
        let transferred = ReminderPlanner.plan(for: data, preferences: changed.forWatch, now: time(seven + 3000))
        XCTAssertEqual(transferred.pending(at: time(seven + 3000)).map(\.kind), [.rain])
    }

    func testNeverPromotesAnOldPredictionIntoCurrentHourOnRefresh() {
        let old = forecast([hour(-3600), hour(0, 24), hour(3600)], fetched: -7200)
        let merged = forecast([hour(3600, 7)], fetched: 1).mergingHistory(from: old)
        XCTAssertEqual(merged.hours.map(\.date), [time(-3600), time(3600)])
        let result = plan(merged)
        XCTAssertNil(result.current)
        XCTAssertEqual(result.displaySnapshot(at: now)?.hour.date, time(3600))
        XCTAssertEqual(WatchWidgetSnapshot(plan: result, scheduled: []).card(at: now).forecastLabel, "13:00 预报")
    }

    func testPhonePreferencesWinEvenWhenWatchWeatherIsNewer() throws {
        let config = WeatherConfiguration(city: city, source: .openMeteo, preferences: .init())
        let recent = forecast([hour(0, 8)])
        var watch = WeatherTransfer(configuration: config, issuedAt: time(-30), forecast: recent)
        var incoming = WeatherTransfer(configuration: config, issuedAt: now, forecast: forecast([hour(0, 30)], fetched: -20))
        incoming.configuration.preferences.warmth = .runsCold
        watch.applyPhone(incoming)
        XCTAssertEqual(watch.plan(at: now).current?.outfit.layer, .downJacket)
        XCTAssertEqual(watch.forecast?.fetchedAt, now)
        XCTAssertEqual(WeatherTransfer.decode(try watch.encoded()), watch)
        var cleared = incoming
        cleared.configuration.city = nil
        cleared.issuedAt = time(1)
        watch.applyPhone(cleared)
        watch.applyPhone(incoming)
        XCTAssertNil(watch.forecast)
        XCTAssertFalse(watch.accept(recent))
        XCTAssertNil(watch.plan(at: now).current)
    }

    func testWatchContextSizeAndNoOlderObservationRollback() throws {
        let config = WeatherConfiguration(city: city, source: .openMeteo, preferences: .init())
        let hours = (0..<72).map { hour(Double($0) * 3600) }
        var initial = forecast(hours)
        initial.observation = hour(-100, 2)
        var watch = WeatherTransfer(configuration: config, issuedAt: now, forecast: initial)
        var next = forecast(hours, fetched: 60)
        next.observation = hour(-200, 5)
        XCTAssertTrue(watch.accept(next))
        XCTAssertEqual(watch.forecast?.observation?.temperature, 2)
        XCTAssertFalse(watch.accept(initial))
        XCTAssertLessThan(try watch.encoded().count, 60 * 1024)
    }

    func testOpenMeteoCurrentAndShortRainFailIndependently() throws {
        let base = Int(now.timeIntervalSince1970)
        let data = """
        {"timezone":"Asia/Shanghai","current":{"time":\(base),"temperature_2m":7,"apparent_temperature":3,
        "wind_speed_10m":9,"weather_code":2,"uv_index":null},"minutely_15":{"time":[\(base+1800)],"rain":[0.4]},
        "hourly":{"time":[\(base),\(base+3600)],"temperature_2m":[12,12],"apparent_temperature":[11,11],"wind_speed_10m":[9,9]}}
        """
        let sample = try OpenMeteoClient.decodeForecast(Data(data.utf8), city: city, fetchedAt: now)
        XCTAssertEqual(sample.observation?.apparentTemperature, 3)
        XCTAssertEqual(sample.nextRain, time(900))
        let result = plan(sample)
        XCTAssertEqual(result.rainHint(at: now), "约 15 分钟后可能下雨")
        XCTAssertEqual(result.reminders.first?.changeAt, time(900))
        XCTAssertNil(result.rainHint(at: time(900)))
        let bad = data.replacingOccurrences(of: "\"apparent_temperature\":3", with: "\"apparent_temperature\":null")
        let partial = try OpenMeteoClient.decodeForecast(Data(bad.utf8), city: city, fetchedAt: now)
        XCTAssertNil(partial.observation)
        XCTAssertEqual(partial.hours.count, 2)
    }

    func testQWeatherCurrentUsesValidTimeAndCorrectWindUnits() throws {
        let host = "test.qweatherapi.com"
        let grid = try XCTUnwrap(QWeatherClient.grid(for: city))
        XCTAssertEqual(QWeatherClient.currentURL(host: host, city: city)?.path, "/weather/v1/current/\(grid)")
        let location = grid.split(separator: "/").reversed().joined(separator: ",")
        XCTAssertTrue(QWeatherClient.rainURL(host: host, city: city)?.query?.contains("location=\(location)") == true)
        let current = Data("""
        {"validTime":"2026-12-20T11:55+08:00","condition":{"code":"104"},"temperature":{"value":8,"unit":"°C"},
        "feelsLike":{"value":4,"unit":"°C"},"wind":{"speed":{"value":10,"unit":"m/s"}}}
        """.utf8)
        let live = try XCTUnwrap(QWeatherClient.decodeCurrent(current, at: now))
        XCTAssertEqual(live.date, time(-300))
        XCTAssertEqual(live.windSpeed, 36)
        XCTAssertNil(QWeatherClient.decodeCurrent(current, at: time(1500)))
        let rain = Data("""
        {"code":"200","updateTime":"2026-12-20T11:55+08:00","minutely":[
        {"fxTime":"2026-12-20T12:05+08:00","precip":"0.0","type":"rain"},
        {"fxTime":"2026-12-20T12:10+08:00","precip":"0.2","type":"rain"}]}
        """.utf8)
        XCTAssertEqual(QWeatherClient.decodeRain(rain, at: now), time(600))
        XCTAssertNil(QWeatherClient.decodeRain(rain, at: time(1800)))
    }

    func testStaleDataWarningsRespectAgeAndExpiry() throws {
        let result = plan(forecast([hour(0), hour(7 * 3600), hour(8 * 3600, 2)]))
        XCTAssertTrue(result.freshness(at: time(3600))?.contains("可能有变") == true)
        XCTAssertTrue(result.freshness(at: time(10800))?.contains("请刷新") == true)
        XCTAssertTrue(result.freshness(at: time(21600))?.contains("数据过旧") == true)
        XCTAssertEqual(result.freshness(at: time(9 * 3600)), "预报已过期")
        let alert = try XCTUnwrap(result.reminders.first)
        XCTAssertNotNil(alert.markingOldForecast(fetchedAt: now).watchCard?.freshnessWarning)
        XCTAssertNil(alert.markingOldForecast(fetchedAt: time(3 * 3600)).watchCard?.freshnessWarning)
    }

    func testSmallGPSDriftDoesNotClearWatchWeather() {
        let shifted = WeatherCity(id: city.id, name: city.name, region: nil, country: city.country,
                                  latitude: 31.230001, longitude: 121.47)
        for provider in [WeatherSource.openMeteo, .qWeather] {
            var data = forecast([hour(0)])
            data.source = provider
            let config = WeatherConfiguration(city: city, source: provider, preferences: .init())
            var watch = WeatherTransfer(configuration: config, issuedAt: now, forecast: data)
            var update = watch
            update.configuration.city = shifted
            update.issuedAt = time(10)
            watch.applyPhone(update)
            XCTAssertEqual(watch.configuration.city, shifted)
            XCTAssertEqual(watch.plan(at: now).current?.hour.date, now)
            XCTAssertTrue(watch.configuration.accepts(data))
        }
    }

    func testMorningSurvivesRollingHourlyGapWithoutRelabelingCache() throws {
        // Local 07:05 refresh with the first QWeather prediction at 08:00.
        let seven: TimeInterval = -5 * 3600
        var next = forecast([hour(seven + 3600, 10)], fetched: seven + 300)
        next.source = .qWeather
        next.observation = hour(seven + 240, 2)
        let report = ReminderPlanner.plan(for: next, preferences: .init(), now: next.fetchedAt)
        XCTAssertEqual(report.reminders.first { $0.kind == .morning }?.triggerAt, time(seven + 1800))
        XCTAssertEqual(report.current?.hour.temperature, 2)
        var prior = forecast([hour(seven), hour(seven + 3600)], fetched: seven - 1200)
        prior.source = .qWeather
        next.observation = nil
        let merged = next.mergingHistory(from: prior)
        XCTAssertEqual(merged.ruleBaseline?.date, time(seven))
        XCTAssertEqual(merged.hours.map(\.date), [time(seven + 3600)])
        let gap = ReminderPlanner.plan(for: merged, preferences: .init(), now: merged.fetchedAt)
        XCTAssertNil(gap.current)
        XCTAssertTrue(gap.reminders.contains { $0.kind == .morning })
        var later = forecast([hour(seven + 7200)], fetched: seven + 3900)
        later.source = .qWeather
        let rolled = later.mergingHistory(from: merged)
        XCTAssertEqual(rolled.hours.first?.date, time(seven))
        XCTAssertEqual(rolled.ruleBaseline?.date, time(seven + 3600))
    }

    func testOngoingRainIsNotANewShower() throws {
        let rows = [(time(-60), true), (time(240), true), (time(540), false), (time(840), true)]
        XCTAssertEqual(WeatherForecast.upcomingRain(in: rows, duration: 300, now: now, alreadyWet: false), time(840))
        XCTAssertNil(WeatherForecast.upcomingRain(in: [(time(600), true)], duration: 900, now: now, alreadyWet: true))
        var weather = forecast([hour(0), hour(3600, code: 61)])
        weather.observation = hour(-60, code: 61)
        XCTAssertFalse(plan(weather).reminders.contains { $0.kind == .rain })
    }

    func testOngoingRainKeepsTheCoolingReminder() throws {
        var weather = forecast([hour(0, 16), hour(3600, 10, code: 61)])
        weather.observation = hour(-60, 16, code: 61)
        let reminders = plan(weather).reminders
        XCTAssertEqual(reminders.map(\.kind), [.layer])
        XCTAssertEqual(reminders.first?.changeAt, time(3600))
        XCTAssertEqual(reminders.first?.actionIDs.count, 1)
    }

    func testMinuteRainCrossingHourBoundaryDoesNotAlertTwice() throws {
        var weather = forecast([hour(0), hour(3600), hour(7200)])
        weather.nextRain = time(3300)
        let first = try XCTUnwrap(plan(weather).reminders.first { $0.kind == .rain })
        weather.nextRain = time(3900)
        let shifted = try XCTUnwrap(plan(weather).reminders.first { $0.kind == .rain })
        XCTAssertNotEqual(first.id, shifted.id)
        XCTAssertFalse(shifted.hasUnhandledAction(in: Set(first.actionIDs)))
        XCTAssertFalse(first.hasUnhandledAction(in: Set(shifted.actionIDs)))
    }

    func testWidgetKeepsFutureTimeAndChangesAgeBetweenForecastBoundaries() {
        let data = forecast([hour(3600), hour(7200)], fetched: -4500)
        let widget = WatchWidgetSnapshot(plan: plan(data), scheduled: [])
        let label = widget.card(at: now).forecastLabel ?? ""
        XCTAssertTrue(label.contains("13:00 预报"))
        XCTAssertTrue(label.contains("1小时前"))
        XCTAssertTrue(widget.timelineDates(startingAt: now).contains(time(2700)))
        XCTAssertTrue(widget.card(at: time(2700)).forecastLabel?.contains("2小时前") == true)
    }
}
