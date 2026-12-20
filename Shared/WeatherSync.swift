import Foundation

extension WeatherCity {
    func matches(_ other: Self, provider: WeatherSource) -> Bool {
        id == other.id && displayName == other.displayName
            && (provider != .qWeather || QWeatherClient.grid(for: self) == QWeatherClient.grid(for: other))
    }
}

// Only the phone controls location, provider and preferences. A Watch refresh can
// update weather but cannot restore a removed city, provider or older preferences.
struct WeatherConfiguration: Codable, Equatable, Sendable {
    var city: WeatherCity?
    var source: WeatherSource
    var preferences: ReminderPreferences
    var credentialID: UUID?

    func accepts(_ forecast: WeatherForecast) -> Bool {
        source == forecast.provider && city?.matches(forecast.city, provider: source) == true
    }
}

struct WeatherTransfer: Codable, Equatable, Sendable {
    static let contextKey = "weatherWear.weather.v2"
    static let credentialRequest = "weatherWear.credential.v1"
    var configuration: WeatherConfiguration
    var issuedAt: Date
    var forecast: WeatherForecast?

    func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) -> Self? {
        try? PropertyListDecoder().decode(Self.self, from: data)
    }

    mutating func applyPhone(_ incoming: Self) {
        guard incoming.issuedAt > issuedAt else { return }
        if let forecast, !incoming.configuration.accepts(forecast) {
            self.forecast = nil
        }
        configuration = incoming.configuration
        issuedAt = incoming.issuedAt
        if let weather = incoming.forecast { accept(weather) }
    }

    @discardableResult
    mutating func accept(_ incoming: WeatherForecast) -> Bool {
        guard configuration.accepts(incoming), incoming.fetchedAt > (forecast?.fetchedAt ?? .distantPast) else { return false }
        forecast = incoming.mergingHistory(from: forecast)
        return true
    }

    func plan(at date: Date) -> ReminderPlan {
        guard let forecast, configuration.accepts(forecast) else {
            return .empty(cityName: configuration.city?.displayName, at: date)
        }
        return ReminderPlanner.plan(for: forecast, preferences: configuration.preferences, now: date)
    }
}

extension WeatherForecast {
    func mergingHistory(from previous: Self?) -> Self {
        guard let previous, previous.city.matches(city, provider: provider), previous.provider == provider,
              previous.timeZoneIdentifier == timeZoneIdentifier,
              previous.freshUntil > fetchedAt, let first = hours.first,
              let zone = TimeZone(identifier: timeZoneIdentifier) else { return self }
        var result = self
        let today = WeatherDisplay.calendar(in: zone).startOfDay(for: fetchedAt)
        // Keep a missing current hour for scheduling only, never for display.
        // Once complete, it can join the rest of today's cooling history.
        let history = (previous.hours + [previous.ruleBaseline].compactMap { $0 })
            .filter { $0.date >= today && $0.date < first.date && $0.date <= fetchedAt }
            .sorted { $0.date < $1.date }
        result.hours = history.filter { $0.date.addingTimeInterval(3600) <= fetchedAt } + hours
        if result.ruleBaseline == nil {
            result.ruleBaseline = history.last { $0.date.addingTimeInterval(3600) > fetchedAt }
        }
        if let old = previous.observation, old.date > (observation?.date ?? .distantPast),
           (0..<OutfitSnapshot.observationLifetime).contains(fetchedAt.timeIntervalSince(old.date)) {
            result.observation = old
        }
        return result
    }
}
