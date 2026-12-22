import Foundation
import XCTest
@testable import WeatherWearCore

final class WidgetWeatherTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let city = ForecastLocation.presets[4]

    private func cacheDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testSharedReadFailuresDoNotAskUserToSelectCity() throws {
        let file = try cacheDirectory().appendingPathComponent("shared.json")
        func read(_ url: URL?) -> Result<WatchWidgetSnapshot, WidgetNotice> {
            WidgetNotice.read(from: url)
        }
        XCTAssertEqual(read(nil), .failure(.noGroup))
        XCTAssertEqual(read(file), .failure(.missing))
        try Data("{}".utf8).write(to: file)
        XCTAssertEqual(read(file), .failure(.invalid))
        try JSONEncoder().encode(WatchWidgetSnapshot.unsynced).write(to: file)
        XCTAssertEqual(read(file), .success(.unsynced))
    }

    func testWidgetCityRestoresWithoutNetwork() {
        XCTAssertEqual(WeatherCity.widgetCity(id: city.widgetIdentifier), city)
        XCTAssertNil(WeatherCity.widgetCity(id: "invalid"))
    }

    func testCacheReuseAndOfflineExpiryDoNotLeakBetweenCities() async throws {
        let directory = try cacheDirectory()
        let hour = WeatherHour(date: now, temperature: 20, apparentTemperature: 19, windSpeed: 5,
                               windGust: 6, rainChance: nil, rainAmount: nil, uvIndex: nil, conditionCode: 1)
        let forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: now, hours: [hour])
        let first = await IndependentWeather.load(city: city, now: now, directory: directory) { _ in forecast }
        XCTAssertEqual(try first.get().plan.cityName, city.displayName)

        let recent = await IndependentWeather.load(city: city, now: now.addingTimeInterval(300), directory: directory) { _ in
            XCTFail("A recent entry must not trigger another fetch")
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertFalse(try recent.get().cached)
        let offline = await IndependentWeather.load(city: city, now: now.addingTimeInterval(1800), directory: directory) { _ in
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertTrue(try offline.get().cached)

        for (place, age, expected) in [
            (nil, 0, WidgetNotice.chooseCity),
            (ForecastLocation.presets[0], 60, .unavailable),
            (city, 3600, .expired)
        ] {
            let result = await IndependentWeather.load(city: place, now: now.addingTimeInterval(TimeInterval(age)), directory: directory) { _ in
                if place == nil { XCTFail("An unconfigured widget must not send a request") }
                throw URLError(.notConnectedToInternet)
            }
            guard case .failure(let issue) = result else { return XCTFail("Unexpected weather") }
            XCTAssertEqual(issue, expected)
        }
    }
}
