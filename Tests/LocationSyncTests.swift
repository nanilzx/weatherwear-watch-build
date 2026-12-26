import Foundation
import XCTest
@testable import WeatherWearCore

final class LocationSyncTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func city(_ latitude: Double) -> WeatherCity {
        let longitude = 113.93
        let id = WeatherCity.coordinateID(latitude: latitude, longitude: longitude, isCurrent: true)
        return WeatherCity(id: id, name: "深圳", region: nil, country: "中国", latitude: latitude, longitude: longitude)
    }

    private func fix(_ secondsAgo: Double, accuracy: Double = 50) -> LocationFix {
        LocationFix(timestamp: now.addingTimeInterval(-secondsAgo), horizontalAccuracy: accuracy)
    }

    private func data(_ city: WeatherCity, age: Double) -> WeatherForecast {
        let hour = WeatherHour(date: now, temperature: 10, apparentTemperature: 9, windSpeed: 3, windGust: 4,
                               rainChance: nil, rainAmount: nil, uvIndex: nil, conditionCode: 0)
        return WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai",
                               fetchedAt: now.addingTimeInterval(-age), hours: [hour])
    }

    func testWatchBackgroundWorkAndPhoneReuse() {
        let policy = WatchRefreshPolicy()
        XCTAssertNil(policy.backgroundDate(at: now, canQuery: false, canLocate: false))
        for (query, locate) in [(true, false), (false, true), (true, true)] {
            XCTAssertEqual(policy.backgroundDate(at: now, canQuery: query, canLocate: locate),
                           now.addingTimeInterval(1800))
        }
        let reuse = WatchRefreshPolicy.backgroundInterval
        XCTAssertTrue(data(city(22.5), age: 1799).isRecent(at: now, within: reuse))
        XCTAssertFalse(data(city(22.5), age: 1800).isRecent(at: now, within: reuse))
        XCTAssertFalse(data(city(22.5), age: -60).isRecent(at: now, within: reuse))
        XCTAssertFalse(data(city(22.5), age: 900).isRecent(at: now))
    }

    func testWatchLocationThrottlesAttemptsAndHonoursManualRefresh() {
        var policy = WatchRefreshPolicy()
        XCTAssertFalse(policy.shouldLocate(at: now, fix: fix(1799), force: false))
        XCTAssertTrue(policy.shouldLocate(at: now, fix: fix(1800), force: false))
        XCTAssertTrue(policy.shouldLocate(at: now, fix: fix(30, accuracy: 1500), force: false))
        policy.recordLocationAttempt(at: now)
        XCTAssertFalse(policy.shouldLocate(at: now.addingTimeInterval(1799), fix: nil, force: false))
        XCTAssertTrue(policy.shouldLocate(at: now.addingTimeInterval(1800), fix: nil, force: false))
        XCTAssertTrue(policy.shouldLocate(at: now, fix: fix(1), force: true))
        policy.recordLocationAttempt(at: nil)
        XCTAssertTrue(policy.shouldLocate(at: now, fix: nil, force: false))
    }

    func testOnlyNewPhoneWeatherSupersedesManualFailure() {
        let cached = data(city(22.5), age: 240)
        let previous = cached.fetchedAt
        XCTAssertFalse(WatchRefreshPolicy.receivedNewWeather(cached, since: previous, at: now))
        XCTAssertFalse(WatchRefreshPolicy.receivedNewWeather(nil, since: previous, at: now))
        XCTAssertFalse(WatchRefreshPolicy.receivedNewWeather(data(city(22.5), age: 1800), since: nil, at: now))
        XCTAssertTrue(WatchRefreshPolicy.receivedNewWeather(data(city(22.5), age: 10), since: previous, at: now))
    }

    func testWatchRetrySurvivesRelaunchAndResets() throws {
        var policy = WatchRefreshPolicy()
        policy.recordLocationAttempt(at: now)
        var time = now
        for wait: TimeInterval in [900, 1800, 3600, 3600] {
            policy.recordFailure(at: time)
            policy = try JSONDecoder().decode(WatchRefreshPolicy.self, from: JSONEncoder().encode(policy))
            let retry = time.addingTimeInterval(wait)
            XCTAssertEqual(policy.retryDeadline(at: time), retry)
            XCTAssertNil(policy.retryDeadline(at: retry))
            XCTAssertEqual(policy.backgroundDate(at: time, canQuery: true, canLocate: false),
                           time.addingTimeInterval(max(1800, wait)))
            XCTAssertEqual(policy.backgroundDate(at: time, canQuery: true, canLocate: true),
                           time.addingTimeInterval(1800))
            time = retry
        }
        policy.resetWeather()
        XCTAssertNil(policy.retryAfter)
        XCTAssertEqual(policy.lastLocationAttempt, now)
        policy.recordFailure(at: time)
        XCTAssertEqual(policy.retryDeadline(at: time), time.addingTimeInterval(900))
    }

    func testFiveMinuteReuseAndFixQuality() {
        XCTAssertEqual(WeatherForecast.refreshInterval, 300)
        XCTAssertTrue(data(city(22.5), age: 299).isRecent(at: now))
        XCTAssertFalse(data(city(22.5), age: 300).isRecent(at: now))
        let recentlySynced = data(city(22.5), age: 295)
        let next = WeatherForecast.nextRefreshDate(after: now, forecast: recentlySynced, lastRequestAt: nil)
        XCTAssertEqual(next, now.addingTimeInterval(5))
        XCTAssertFalse(fix(300).isReliable(at: now))
        XCTAssertFalse(fix(-60).isReliable(at: now))
        XCTAssertFalse(fix(10, accuracy: 1_001).isReliable(at: now))
        XCTAssertTrue(fix(10, accuracy: 1_000).isReliable(at: now))
    }

    func testOfflineWatchAcceptsNewerPhoneLocationEvenIfDeliveryWasDelayed() {
        let start = city(22.50)
        let end = city(22.61)
        let config = WeatherConfiguration(city: start, source: .openMeteo, preferences: .init(),
                                          watchLocationSession: UUID(), locationFix: fix(1200))
        var watch = WeatherTransfer(configuration: config, issuedAt: now.addingTimeInterval(-900), forecast: nil)
        var phone = watch
        phone.configuration.city = end
        phone.configuration.locationFix = fix(480)
        phone.issuedAt = now.addingTimeInterval(-120)
        phone.forecast = data(end, age: 120)
        watch.applyPhone(phone, at: now)
        XCTAssertEqual(watch.configuration.city, end)
        XCTAssertEqual(watch.forecast?.city, end)
    }

    func testPhoneAcceptsDelayedWatchLocationWithRecentWeatherOnlyOnce() {
        let start = city(22.50)
        let end = city(22.61)
        let config = WeatherConfiguration(city: start, source: .openMeteo, preferences: .init(),
                                          watchLocationSession: UUID(), locationFix: fix(1200))
        var phone = WeatherTransfer(configuration: config, issuedAt: now.addingTimeInterval(-900), forecast: nil)
        var watch = phone
        watch.configuration.city = end
        watch.configuration.locationFix = fix(480)
        watch.forecast = data(end, age: 60)
        XCTAssertTrue(phone.applyWatch(watch, at: now))
        XCTAssertEqual(phone.forecast?.city, end)
        XCTAssertEqual(phone.configuration.locationFix, fix(480))
        XCTAssertFalse(phone.applyWatch(watch, at: now))
        watch.configuration.city = start
        watch.configuration.locationFix = fix(1, accuracy: 1_500)
        watch.forecast = data(start, age: 1)
        XCTAssertFalse(phone.applyWatch(watch, at: now))
        XCTAssertEqual(phone.configuration.city, end)
    }

    func testSmallMovesAccumulateFromForecastAnchorAndRejectLateFix() {
        var config = WeatherConfiguration(city: city(22.50), source: .openMeteo, preferences: .init())
        XCTAssertTrue(config.useLocation(city(22.52), fix: fix(90), at: now))
        XCTAssertEqual(config.city, city(22.50))
        XCTAssertEqual(config.locationFix, fix(90))
        XCTAssertTrue(config.useLocation(city(22.54), fix: fix(60), at: now))
        XCTAssertFalse(config.useLocation(city(22.50), fix: fix(80), at: now))
        XCTAssertFalse(config.useLocation(city(22.60), fix: fix(30, accuracy: 5_000), at: now))
        XCTAssertEqual(config.city, city(22.54))
    }

    func testWatchMoveWinsAgainstDelayedPhoneSettingsButCannotChangePreferences() throws {
        let start = city(22.50)
        let end = city(22.61)
        let config = WeatherConfiguration(city: start, source: .openMeteo, preferences: .init(),
                                          watchLocationSession: UUID(), locationFix: fix(120))
        var phone = WeatherTransfer(configuration: config, issuedAt: now.addingTimeInterval(-40), forecast: data(start, age: 40))
        var watch = phone
        watch.configuration.useLocation(end, fix: fix(5), at: now)
        watch.forecast = data(end, age: 3)
        phone.issuedAt = now
        phone.configuration.preferences.warmth = .runsCold
        watch.applyPhone(phone, at: now)
        XCTAssertEqual(watch.forecast?.city, end)
        XCTAssertEqual(watch.configuration.preferences.warmth, .runsCold)
        watch.configuration.preferences.warmth = .runsWarm
        let received = try XCTUnwrap(WeatherTransfer.decode(try watch.encoded()))
        XCTAssertTrue(phone.applyWatch(received, at: now))
        XCTAssertEqual(phone.configuration.city, end)
        XCTAssertEqual(phone.forecast?.city, end)
        XCTAssertEqual(phone.configuration.preferences.warmth, .runsCold)
        XCTAssertFalse(phone.applyWatch(received, at: now))
    }

    func testManualSelectionAndNewSessionRejectOldWatchUpdates() {
        let config = WeatherConfiguration(city: city(22.55), source: .openMeteo, preferences: .init(),
                                          watchLocationSession: UUID(), locationFix: fix(1))
        let watch = WeatherTransfer(configuration: config, issuedAt: now, forecast: data(city(22.55), age: 1))
        let selected = ForecastLocation.presets[0]
        let manual = WeatherConfiguration(city: selected, source: .openMeteo, preferences: .init())
        var phone = WeatherTransfer(configuration: manual, issuedAt: now, forecast: data(selected, age: 120))
        XCTAssertFalse(phone.applyWatch(watch, at: now))
        XCTAssertEqual(phone.forecast?.city, selected)
        phone.configuration = config
        phone.configuration.watchLocationSession = UUID()
        phone.forecast = nil
        XCTAssertFalse(phone.applyWatch(watch, at: now))
        XCTAssertNil(phone.forecast)
    }
}
