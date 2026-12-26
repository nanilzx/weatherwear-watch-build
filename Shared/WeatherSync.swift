import Foundation

struct LocationFix: Codable, Equatable, Sendable {
    static let movementThreshold: Double = 3_000
    static let maximumAccuracy: Double = 1_000

    let timestamp: Date
    let horizontalAccuracy: Double

    func isValid(at now: Date) -> Bool {
        (0...Self.maximumAccuracy).contains(horizontalAccuracy)
            && timestamp <= now.addingTimeInterval(5)
    }

    func isReliable(at now: Date) -> Bool {
        isValid(at: now) && now.timeIntervalSince(timestamp) < WeatherForecast.refreshInterval
    }
}

extension WeatherCity {
    func matches(_ other: Self, provider: WeatherSource) -> Bool {
        id == other.id && displayName == other.displayName
            && (provider != .qWeather || QWeatherClient.grid(for: self) == QWeatherClient.grid(for: other))
    }

    var isCurrentCoordinate: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
            && id == Self.coordinateID(latitude: latitude, longitude: longitude, isCurrent: true)
    }

    func distance(to other: Self) -> Double {
        let radians = Double.pi / 180
        let lat = sin((other.latitude - latitude) * radians / 2)
        let lon = sin((other.longitude - longitude) * radians / 2)
        let arc = lat * lat + cos(latitude * radians) * cos(other.latitude * radians) * lon * lon
        return 2 * 6_371_000 * asin(min(1, sqrt(arc)))
    }
}

// Only the phone creates a session, and only for an opted-in automatic location.
// Ending or replacing the session invalidates any Watch fixes still in transit.
struct WeatherConfiguration: Codable, Equatable, Sendable {
    var city: WeatherCity?
    var source: WeatherSource
    var preferences: ReminderPreferences
    var credentialID: UUID?
    var watchLocationSession: UUID?
    var locationFix: LocationFix?

    var watchCanQuery: Bool { source == .openMeteo || credentialID != nil }

    func accepts(_ forecast: WeatherForecast) -> Bool {
        source == forecast.provider && city?.matches(forecast.city, provider: source) == true
    }

    @discardableResult
    mutating func useLocation(_ place: WeatherCity, fix: LocationFix, at now: Date) -> Bool {
        guard place.isCurrentCoordinate, fix.isReliable(at: now),
              fix.timestamp > (locationFix?.timestamp ?? .distantPast) else { return false }
        // Measure from the forecast anchor, so small steps can accumulate into a move.
        if let current = city, current.isCurrentCoordinate {
            let resolvedName = current.id == place.id && current.name == "当前位置" && place.name != current.name
            if resolvedName || current.distance(to: place) >= LocationFix.movementThreshold {
                city = place
            }
        } else {
            city = place
        }
        locationFix = fix
        return true
    }
}

struct WeatherTransfer: Codable, Equatable, Sendable {
    // A moved device sends the new location before its weather, to retire old reminders.
    static let peerRefreshGrace: TimeInterval = 3
    static let contextKey = "weatherWear.weather.v2"
    static let credentialRequest = "weatherWear.credential.v1"
    var configuration: WeatherConfiguration
    var issuedAt: Date
    var forecast: WeatherForecast?
    // Watch-to-phone only. The phone uses these dates only when changing the scheduling device.
    var watchActionDates: [String: Date]?

    func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) -> Self? {
        try? PropertyListDecoder().decode(Self.self, from: data)
    }

    mutating func applyPhone(_ incoming: Self, at now: Date = .now) {
        guard incoming.issuedAt > issuedAt else { return }
        var next = incoming.configuration
        // A newer settings message may have been sent before the phone received our fix.
        if let session = configuration.watchLocationSession, next.watchLocationSession == session {
            // The phone already validated this fix. Settings and delivery can lag behind it.
            // For equal fixes, both devices use the phone's chosen forecast anchor.
            let acceptsFix = next.locationFix.map { fix in
                fix.isValid(at: min(incoming.issuedAt, now))
                    && fix.timestamp >= (configuration.locationFix?.timestamp ?? .distantPast)
            } ?? false
            if next.city?.isCurrentCoordinate != true || !acceptsFix {
                next.city = configuration.city
                next.locationFix = configuration.locationFix
            }
        }
        configuration = next
        issuedAt = incoming.issuedAt
        if let forecast, !configuration.accepts(forecast) { self.forecast = nil }
        if let weather = incoming.forecast { accept(weather) }
    }

    @discardableResult
    mutating func applyWatch(_ incoming: Self, at now: Date) -> Bool {
        let update = incoming.configuration
        guard configuration.watchLocationSession == update.watchLocationSession else { return false }
        var changed = false
        // This is a forecast location already accepted on the Watch. A delayed
        // transfer can still be newer than the phone's last confirmed location.
        if configuration.watchLocationSession != nil, configuration.city?.isCurrentCoordinate == true,
           let place = update.city, place.isCurrentCoordinate,
           let fix = update.locationFix, fix.isValid(at: now),
           fix.timestamp > (configuration.locationFix?.timestamp ?? .distantPast) {
            configuration.city = place
            configuration.locationFix = fix
            changed = true
            if let forecast, !configuration.accepts(forecast) { self.forecast = nil }
        }
        guard configuration.credentialID == update.credentialID, update.source == configuration.source,
              let weather = incoming.forecast, update.accepts(weather),
              weather.fetchedAt <= now.addingTimeInterval(60), weather.freshUntil > now else { return changed }
        return accept(weather) || changed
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
    static let refreshInterval: TimeInterval = 5 * 60

    func isRecent(at now: Date, within interval: TimeInterval = Self.refreshInterval) -> Bool {
        (0..<interval).contains(now.timeIntervalSince(fetchedAt))
            && TimeZone(identifier: timeZoneIdentifier) != nil
            && hours.contains { $0.date.addingTimeInterval(3600) > now }
    }

    static func nextRefreshDate(after now: Date, forecast: WeatherForecast?, lastRequestAt: Date?) -> Date? {
        // Throttle failed attempts, and honour newer weather received from the other device.
        var latest = Date.distantPast
        if let lastRequestAt, lastRequestAt <= now { latest = lastRequestAt }
        if let forecast, forecast.isRecent(at: now) { latest = max(latest, forecast.fetchedAt) }
        let next = latest.addingTimeInterval(refreshInterval)
        return next > now ? next : nil
    }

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
        if result.ruleBaseline == nil, let baseline = history.last(where: { $0.date.addingTimeInterval(3600) > fetchedAt }) {
            result.ruleBaseline = baseline
            // Repeated downloads of future hours must not reset the age of a cached departure hour.
            result.ruleBaselineFetchedAt = baseline.date == previous.ruleBaseline?.date
                ? previous.ruleBaselineFetchedAt ?? previous.fetchedAt : previous.fetchedAt
        }
        if let old = previous.observation, old.date > (observation?.date ?? .distantPast),
           (0..<OutfitSnapshot.observationLifetime).contains(fetchedAt.timeIntervalSince(old.date)) {
            result.observation = old
        }
        return result
    }
}

// Watch-only scheduling. Keep the phone's cache and fix validation windows unchanged.
struct WatchRefreshPolicy: Codable, Equatable, Sendable {
    static let backgroundInterval: TimeInterval = 30 * 60
    static let locationInterval: TimeInterval = 30 * 60
    private(set) var lastLocationAttempt: Date?
    private(set) var failures = 0
    private(set) var retryAfter: Date?

    func backgroundDate(at now: Date, canQuery: Bool, canLocate: Bool) -> Date? {
        guard canQuery || canLocate else { return nil }
        let regular = now.addingTimeInterval(Self.backgroundInterval)
        // Location remains independent of weather outages.
        return canLocate ? regular : max(regular, retryDeadline(at: now) ?? regular)
    }

    func shouldLocate(at now: Date, fix: LocationFix?, force: Bool) -> Bool {
        if force { return true }
        if let fix, fix.isValid(at: now), now.timeIntervalSince(fix.timestamp) < Self.locationInterval {
            return false
        }
        guard let lastLocationAttempt else { return true }
        return !(0..<Self.locationInterval).contains(now.timeIntervalSince(lastLocationAttempt))
    }

    mutating func recordLocationAttempt(at date: Date?) {
        lastLocationAttempt = date
    }

    static func receivedNewWeather(_ forecast: WeatherForecast?, since previous: Date?, at now: Date) -> Bool {
        guard let forecast, forecast.fetchedAt > (previous ?? .distantPast) else { return false }
        return forecast.isRecent(at: now, within: backgroundInterval)
    }

    mutating func recordFailure(at now: Date) {
        failures = min(failures + 1, 3)
        let minutes: TimeInterval = failures == 1 ? 15 : (failures == 2 ? 30 : 60)
        retryAfter = now.addingTimeInterval(minutes * 60)
    }

    func retryDeadline(at now: Date) -> Date? {
        guard let retryAfter, retryAfter > now, retryAfter.timeIntervalSince(now) <= 3600 else { return nil }
        return retryAfter
    }

    mutating func resetWeather() {
        failures = 0
        retryAfter = nil
    }
}
