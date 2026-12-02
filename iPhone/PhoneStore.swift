import BackgroundTasks
import Combine
import Foundation

@MainActor
final class PhoneStore: ObservableObject {
    static let refreshIdentifier =
        (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?
            .first { $0.hasSuffix(".forecast-refresh") }
        ?? (Bundle.main.bundleIdentifier ?? "org.example.weatherwear") + ".forecast-refresh"

    @Published private(set) var city: WeatherCity?
    @Published private(set) var plan: ReminderPlan
    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshError: String?
    @Published private(set) var watchStatus: PhoneConnection.Status = .connecting
    @Published var preferences: ReminderPreferences {
        didSet {
            guard preferences != oldValue else { return }
            save(preferences, key: "reminderPreferences")
            rebuildPlan()
            scheduleBackgroundRefresh()
        }
    }

    let client = OpenMeteoClient()
    private let defaults = UserDefaults.standard
    private let connection = PhoneConnection()
    private var forecast: WeatherForecast?
    private var activeRequestID: UUID?

    init() {
        let defaults = UserDefaults.standard
        let city = Self.read(WeatherCity.self, key: "selectedCity", from: defaults)
        let cached = Self.read(WeatherForecast.self, key: "latestForecast", from: defaults)
        let preferences = Self.read(ReminderPreferences.self, key: "reminderPreferences", from: defaults) ?? .init()
        self.city = city
        self.forecast = cached?.city.id == city?.id ? cached : nil
        self.preferences = preferences
        plan = .empty(cityName: city?.name, at: .now)
        connection.onStatus = { [weak self] in self?.watchStatus = $0 }
        rebuildPlan()
    }

    func foreground() async {
        connection.start()
        await refresh()
    }

    func select(_ city: WeatherCity) {
        guard self.city?.id != city.id else { return }
        self.city = city
        save(city, key: "selectedCity")
        forecast = nil
        defaults.removeObject(forKey: "latestForecast")
        refreshError = nil
        activeRequestID = nil
        isRefreshing = false
        rebuildPlan()
        Task { await refresh(force: true) }
    }

    func refresh(force: Bool = false) async {
        guard let city else { return }
        if activeRequestID != nil { return }
        if !force, let forecast, Date.now.timeIntervalSince(forecast.fetchedAt) < 20 * 60 {
            rebuildPlan()
            return
        }

        let requestID = UUID()
        activeRequestID = requestID
        isRefreshing = true
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                isRefreshing = false
            }
        }

        do {
            let updated = try await client.forecast(for: city)
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            forecast = updated
            save(updated, key: "latestForecast")
            refreshError = nil
            rebuildPlan()
        } catch {
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            rebuildPlan()
            let hasFreshCache = plan.validUntil.map { Date.now < $0 } ?? false
            refreshError = hasFreshCache
                ? "更新失败，正在使用上次的预报。"
                : "天气暂时无法更新，请检查网络后重试。"
        }
    }

    func runBackgroundRefresh() async {
        scheduleBackgroundRefresh()
        connection.start()
        await refresh(force: true)
    }

    func scheduleBackgroundRefresh() {
        guard city != nil, preferences.hasReminders else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = Date.now.addingTimeInterval(60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Foreground refresh still updates and submits the reminder plan.
        }
    }

    private func rebuildPlan() {
        let now = Date.now
        plan = forecast.map { ReminderPlanner.plan(for: $0, preferences: preferences, now: now) }
            ?? .empty(cityName: city?.name, at: now)
        connection.publish(plan)
    }

    private func save<Value: Encodable>(_ value: Value, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func read<Value: Decodable>(_ type: Value.Type, key: String, from defaults: UserDefaults) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
