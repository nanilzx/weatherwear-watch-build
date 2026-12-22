import AppIntents
import Foundation
import WidgetKit

struct WidgetCity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "城市"
    static let defaultQuery = WidgetCityQuery()

    let city: WeatherCity
    var id: String { city.widgetIdentifier }
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(city.displayName)", subtitle: "\(city.subtitle)")
    }
}

struct WidgetCityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetCity] {
        identifiers.compactMap { WeatherCity.widgetCity(id: $0) }.map(WidgetCity.init)
    }

    func suggestedEntities() async throws -> [WidgetCity] {
        ForecastLocation.presets.map(WidgetCity.init)
    }

    func entities(matching string: String) async throws -> [WidgetCity] {
        let term = string.trimmingCharacters(in: .whitespacesAndNewlines)
        var cities = ForecastLocation.presets(matching: term)
        if !term.isEmpty {
            do {
                let results = try await OpenMeteoClient().searchCities(for: term)
                var ids = Set(cities.map(\.id))
                cities += results.filter { ids.insert($0.id).inserted }
            } catch {
                if cities.isEmpty { throw error }
            }
        }
        return cities.map(WidgetCity.init)
    }
}

struct IndependentWeatherIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "独立天气"
    static let description = IntentDescription("为这个小组件单独选城市，通过 Open-Meteo 查询天气。")

    @Parameter(title: "城市")
    var city: WidgetCity?
}

struct IndependentWidgetProvider: AppIntentTimelineProvider {
    #if os(iOS)
    typealias Entry = OutfitEntry
    #else
    typealias Entry = WristOutfitEntry
    #endif

    #if os(watchOS)
    // watchOS 10 and 11 have no city editor. Offer usable configurations in
    // the gallery instead of installing a widget that cannot be configured.
    func recommendations() -> [AppIntentRecommendation<IndependentWeatherIntent>] {
        if #available(watchOS 26.0, *) { return [] }
        return ForecastLocation.presets.map { city in
            var intent = IndependentWeatherIntent()
            intent.city = WidgetCity(city: city)
            return AppIntentRecommendation(intent: intent, description: city.displayName)
        }
    }
    #endif

    func placeholder(in context: Context) -> Entry {
        .preview(at: .now)
    }

    func snapshot(for configuration: IndependentWeatherIntent, in context: Context) async -> Entry {
        if context.isPreview { return .preview(at: .now) }
        let result = await load(configuration)
        return Entry.independent(result, at: .now)
    }

    func timeline(for configuration: IndependentWeatherIntent, in context: Context) async -> Timeline<Entry> {
        let result = await load(configuration)
        let now = Date.now
        guard case .success(let weather) = result else {
            let policy: TimelineReloadPolicy = configuration.city == nil
                ? .never : .after(now.addingTimeInterval(IndependentWeather.retryInterval))
            return Timeline(entries: [.independent(result, at: now)], policy: policy)
        }
        #if os(iOS)
        let dates = PhoneWidgetSnapshot(plan: weather.plan, state: .forecast).timelineDates(from: now)
        #else
        let dates = WatchWidgetSnapshot(plan: weather.plan, scheduled: []).timelineDates(startingAt: now)
        #endif
        let entries = dates.map { Entry.independent(result, at: $0) }
        let interval = weather.cached ? IndependentWeather.retryInterval : IndependentWeather.refreshInterval
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(interval)))
    }

    private func load(_ configuration: IndependentWeatherIntent) async -> Result<IndependentWeather, WidgetNotice> {
        await IndependentWeather.load(city: configuration.city?.city, now: .now, directory: .cachesDirectory) {
            try await OpenMeteoClient().forecast(for: $0)
        }
    }
}
