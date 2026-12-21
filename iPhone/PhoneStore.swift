import BackgroundTasks
import Combine
import WidgetKit
import Foundation

@MainActor
final class PhoneStore: ObservableObject {
    static let refreshIdentifier =
        (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?
            .first { $0.hasSuffix(".forecast-refresh") }
        ?? (Bundle.main.bundleIdentifier ?? "org.example.weatherwear") + ".forecast-refresh"
    @Published private(set) var location: ForecastLocation
    @Published private var locationFix: LocationFix?
    @Published private var watchLocationSession: UUID? {
        didSet { defaults.set(watchLocationSession?.uuidString, forKey: "watchLocationSession") }
    }
    @Published private(set) var plan: ReminderPlan
    @Published private(set) var isRefreshing = false
    @Published private(set) var isLocating = false
    @Published private(set) var locationError: PhoneLocationError?
    @Published private(set) var refreshError: String?
    @Published private(set) var qWeatherHost: String?
    @Published private(set) var watchCredentialID: UUID?
    @Published private(set) var keychainUnavailable = false
    @Published private(set) var watchStatus: PhoneConnection.Status = .connecting
    @Published private(set) var notificationStatus = LocalNotificationStatus()
    @Published private(set) var notificationMessage: String?
    @Published private(set) var widgetWriteFailed = false
    @Published var preferences: ReminderPreferences {
        didSet {
            guard preferences != oldValue else { return }
            notificationMessage = nil
            save(preferences, key: "reminderPreferences")
            rebuildPlan()
            scheduleBackgroundRefresh()
        }
    }

    var reminderDevice: ReminderDevice {
        get { preferences.device ?? .phone }
        set {
            let previous = reminderDevice == .watch ? watchActionDates : notifications.actionDates
            preferences.switchDevice(to: newValue, at: .now, previousSchedule: previous)
        }
    }
    var city: WeatherCity? { location.city }
    var lastLocationAt: Date? { locationFix?.timestamp }
    var watchLocationEnabled: Bool {
        get { watchLocationSession != nil && location.usesCurrentLocation }
        set {
            guard location.usesCurrentLocation, newValue != watchLocationEnabled else { return }
            watchLocationSession = newValue ? UUID() : nil
            rebuildPlan()
        }
    }

    let client = OpenMeteoClient()
    private let qWeather = QWeatherClient()
    private let locator = PhoneLocation()
    private let defaults = UserDefaults.standard
    private let connection = PhoneConnection()
    private let notifications = LocalNotifications()
    private var watchActionDates: [String: Date] = [:]
    private var schedulingTask: Task<Void, Never>?
    private var needsSchedule = false
    private var widgetInput: (forecast: WeatherForecast, warmth: WarmthPreference)?
    private var forecast: WeatherForecast?
    private var lastForecastRequestAt: Date?
    private var waitForWatchUntil: Date?
    private var activeRequestID: UUID?
    private var activeInBackground = false

    private enum LocationRequest {
        case none, automatic, explicit
    }

    init() {
        let defaults = UserDefaults.standard
        let manualCity = Self.read(WeatherCity.self, key: "selectedCity", from: defaults)
        let location = Self.read(ForecastLocation.self, key: "forecastLocation", from: defaults)
            ?? ForecastLocation(manualCity: manualCity)
        let cached = Self.read(WeatherForecast.self, key: "latestForecast", from: defaults)
        let saved = Self.read(ReminderPreferences.self, key: "reminderPreferences", from: defaults)
        var preferences = saved ?? ReminderPreferences()
        if preferences.device == nil {
            preferences.device = saved != nil || location.city != nil || cached != nil ? .watch : .phone
        }
        self.location = location
        self.preferences = preferences
        if location.usesCurrentLocation {
            locationFix = Self.read(LocationFix.self, key: "lastLocationFix", from: defaults)
            watchLocationSession = defaults.string(forKey: "watchLocationSession").flatMap(UUID.init(uuidString:))
        }
        watchCredentialID = defaults.string(forKey: "watchCredentialID").flatMap(UUID.init(uuidString:))
        plan = .empty(cityName: location.city?.displayName, at: .now)
        let source: WeatherSource?
        do {
            qWeatherHost = try QWeatherKeychain.load()?.host
            source = qWeatherHost == nil ? .openMeteo : .qWeather
        } catch {
            keychainUnavailable = true
            source = nil
        }
        if let city = location.city, let cached,
           city.matches(cached.city, provider: cached.provider), source == nil || cached.provider == source {
            forecast = cached
        }
        save(preferences, key: "reminderPreferences")
        notifications.installDelegate()
        connection.onWeather = { [weak self] in self?.acceptWatch($0) }
        connection.credentials = { [weak self] id in
            guard let self, self.watchCredentialID == id, let credentials = try? QWeatherKeychain.load(),
                  self.qWeatherHost == credentials.host else { return nil }
            return try? JSONEncoder().encode(credentials)
        }
        connection.onStatus = { [weak self] in self?.watchStatus = $0 }
        rebuildPlan()
        // A WatchConnectivity wake can arrive before the first foreground scene.
        connection.start()
    }

    #if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
    init(preview: PhonePreview) {
        let forecast = preview.forecast
        let preferences = ReminderPreferences()
        location = ForecastLocation(manualCity: forecast?.city)
        self.preferences = preferences
        plan = forecast.map { ReminderPlanner.plan(for: $0, preferences: preferences, now: preview.now) }
            ?? .empty(cityName: nil, at: preview.now)
        if forecast != nil { qWeatherHost = "preview.qweatherapi.com" }
        watchStatus = forecast == nil ? .unpaired : .submitted
    }
    #endif

    func requestPhoneNotifications() async {
        do {
            try await notifications.requestPermission()
            notificationMessage = nil
        } catch {
            notificationMessage = error.localizedDescription
        }
        enqueueSchedule()
        await schedulingTask?.value
    }

    func testPhoneNotification() async {
        do {
            try await notifications.sendTest()
            notificationMessage = "测试提醒已安排，约 5 秒后显示。"
        } catch {
            notificationMessage = error.localizedDescription
        }
    }

    func foreground() async {
        connection.start()
        enqueueSchedule()
        await refresh()
    }

    func runForegroundRefresh() async {
        while !Task.isCancelled {
            let now = Date.now
            let delay = nextAutomaticRefreshDate(after: now)?.timeIntervalSince(now) ?? WeatherForecast.refreshInterval
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            await refresh()
        }
    }

    func select(_ city: WeatherCity) {
        var next = location
        next.selectManual(city)
        guard next != location || isLocating || locationError != nil else { return }
        cancelRefresh()
        locationError = nil
        refreshError = nil
        adopt(next)
        rebuildPlan()
        scheduleBackgroundRefresh()
        Task { await refresh(force: true) }
    }

    func useCurrentLocation() async {
        guard !isLocating else { return }
        cancelRefresh()
        await performRefresh(force: true, locationRequest: .explicit)
    }

    func refresh(force: Bool = false) async {
        if activeInBackground, force { cancelRefresh() }
        await performRefresh(force: force, locationRequest: location.usesCurrentLocation ? .automatic : .none)
    }

    private func performRefresh(force: Bool, locationRequest: LocationRequest, inBackground: Bool = false) async {
        guard !Task.isCancelled, activeRequestID == nil, city != nil || locationRequest != .none else { return }
        let requestID = UUID()
        activeRequestID = requestID
        activeInBackground = inBackground
        isRefreshing = true
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                activeInBackground = false
                isRefreshing = false
                isLocating = false
            }
        }

        if location.usesCurrentLocation, locator.permissionDenied {
            locationError = .permission
            if !watchLocationEnabled {
                var next = location
                next.fallBackToManual()
                adopt(next)
                rebuildPlan()
                scheduleBackgroundRefresh()
            }
        } else if locationRequest != .none, force || locationFix?.isReliable(at: .now) != true {
            isLocating = true
            locationError = nil
            do {
                let result = try await locator.resolve(
                    userInitiated: locationRequest == .explicit, previous: location.currentCity
                )
                guard activeRequestID == requestID, !Task.isCancelled else { return }
                var updated = configuration
                if updated.useLocation(result.place, fix: result.fix, at: .now), let place = updated.city {
                    var next = location
                    next.setCurrent(place)
                    adopt(next, fix: result.fix)
                    rebuildPlan()
                }
            } catch {
                guard activeRequestID == requestID, !Task.isCancelled, !(error is CancellationError) else { return }
                locationError = (error as? PhoneLocationError) ?? .noFix
                updateWidget()
                // A failed one-shot request still permits refreshing the last usable place.
            }
            isLocating = false
            scheduleBackgroundRefresh()
        }

        if !force, let deadline = waitForWatchUntil, deadline > .now {
            do { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) }
            catch { return }
            guard activeRequestID == requestID else { return }
        }
        guard let city else { return }
        let credentials: QWeatherCredentials?
        do {
            credentials = try QWeatherKeychain.load()
            qWeatherHost = credentials?.host
            keychainUnavailable = false
        } catch {
            keychainUnavailable = true
            refreshError = error.localizedDescription
            rebuildPlan()
            return
        }
        let provider: WeatherSource = credentials == nil ? .openMeteo : .qWeather
        if let forecast, forecast.provider != provider {
            clearForecast()
            rebuildPlan()
        }
        if !force, nextAutomaticRefreshDate(after: .now) != nil {
            rebuildPlan()
            return
        }

        refreshError = nil
        lastForecastRequestAt = .now
        do {
            let incoming: WeatherForecast
            if let credentials {
                incoming = try await qWeather.forecast(for: city, credentials: credentials)
            } else {
                incoming = try await client.forecast(for: city)
            }
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            guard incoming.fetchedAt > (forecast?.fetchedAt ?? .distantPast) else { return }
            let updated = incoming.mergingHistory(from: forecast)
            forecast = updated
            save(updated, key: "latestForecast")
            rebuildPlan()
        } catch {
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            let hasFreshCache = plan.validUntil.map { Date.now < $0 } ?? false
            let message = (error as? QWeatherError)?.errorDescription ?? "天气暂时无法更新，请检查网络后重试。"
            refreshError = hasFreshCache ? "\(message) 当前显示上次的预报。" : message
            rebuildPlan()
        }
    }

    func runBackgroundRefresh() async {
        defer { scheduleBackgroundRefresh() }
        connection.start()
        let locate = location.usesCurrentLocation && locator.canLocateInBackground
        await performRefresh(force: false, locationRequest: locate ? .automatic : .none, inBackground: true)
        await schedulingTask?.value
    }

    private func nextAutomaticRefreshDate(after now: Date) -> Date? {
        WeatherForecast.nextRefreshDate(after: now, forecast: forecast, lastRequestAt: lastForecastRequestAt)
    }

    func scheduleBackgroundRefresh() {
        guard city != nil else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        let now = Date.now
        request.earliestBeginDate = nextAutomaticRefreshDate(after: now) ?? now.addingTimeInterval(WeatherForecast.refreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Foreground refresh still updates and submits the reminder plan.
        }
    }

    func saveQWeather(host: String, key: String) throws {
        let credentials = try QWeatherCredentials(host: host, key: key)
        try QWeatherKeychain.save(credentials)
        configurationChanged(host: credentials.host)
    }

    func removeQWeather() throws {
        try QWeatherKeychain.remove()
        configurationChanged(host: nil)
    }

    func shareWeatherWithWatch(_ enabled: Bool) {
        watchCredentialID = enabled && qWeatherHost != nil ? UUID() : nil
        defaults.set(watchCredentialID?.uuidString, forKey: "watchCredentialID")
        rebuildPlan()
    }

    private func configurationChanged(host: String?) {
        watchCredentialID = nil
        defaults.removeObject(forKey: "watchCredentialID")
        cancelRefresh()
        qWeatherHost = host
        keychainUnavailable = false
        refreshError = nil
        clearForecast()
        rebuildPlan()
        scheduleBackgroundRefresh()
        Task { await refresh(force: true) }
    }

    private func adopt(_ next: ForecastLocation, fix: LocationFix? = nil) {
        location = next
        locationFix = fix
        save(next, key: "forecastLocation")
        if let fix { save(fix, key: "lastLocationFix") }
        else { defaults.removeObject(forKey: "lastLocationFix") }
        if !next.usesCurrentLocation { watchLocationSession = nil }
        if let forecast, let city = next.city, city.matches(forecast.city, provider: forecast.provider) { return }
        clearForecast()
    }

    private var configuration: WeatherConfiguration {
        WeatherConfiguration(city: city, source: qWeatherHost == nil ? .openMeteo : .qWeather,
                             preferences: preferences.forWatch, credentialID: watchCredentialID,
                             watchLocationSession: watchLocationSession, locationFix: locationFix)
    }

    private func acceptWatch(_ transfer: WeatherTransfer) {
        if let dates = transfer.watchActionDates { watchActionDates = dates }
        guard !keychainUnavailable else { return }
        let now = Date.now
        var latest = WeatherTransfer(configuration: configuration, issuedAt: now, forecast: forecast)
        guard latest.applyWatch(transfer, at: now) else { return }
        let moved = latest.configuration.city != city
        if moved && !isLocating { cancelRefresh() }
        if let fix = latest.configuration.locationFix, fix != locationFix, let place = latest.configuration.city {
            var next = location
            next.setCurrent(place)
            adopt(next, fix: fix)
            if !locator.permissionDenied { locationError = nil }
        }
        if let updated = latest.forecast, updated != forecast {
            forecast = updated
            save(updated, key: "latestForecast")
            refreshError = nil
        }
        rebuildPlan()
        if moved {
            scheduleBackgroundRefresh()
            if forecast?.isRecent(at: now) != true {
                let sender = transfer.configuration
                if transfer.forecast == nil, sender.watchCanQuery,
                   sender.source == configuration.source, sender.credentialID == watchCredentialID {
                    waitForWatchUntil = now.addingTimeInterval(WeatherTransfer.peerRefreshGrace)
                }
                Task { await performRefresh(force: false, locationRequest: .none) }
            }
        }
    }

    private func cancelRefresh() {
        activeRequestID = nil
        activeInBackground = false
        locator.cancel()
        isLocating = false
        isRefreshing = false
    }

    private func clearForecast() {
        forecast = nil
        waitForWatchUntil = nil
        lastForecastRequestAt = nil
        defaults.removeObject(forKey: "latestForecast")
    }

    private func rebuildPlan() {
        let now = Date.now
        plan = forecast.map { ReminderPlanner.plan(for: $0, preferences: preferences, now: now) }
            ?? .empty(cityName: city?.displayName, at: now)
        updateWidget()
        enqueueSchedule()
        if !keychainUnavailable {
            connection.publish(WeatherTransfer(configuration: configuration, issuedAt: now, forecast: forecast))
        }
    }

    // Serialize notification-center updates so a slow, older plan cannot win a settings change.
    private func enqueueSchedule() {
        needsSchedule = true
        guard schedulingTask == nil else { return }
        schedulingTask = Task {
            while needsSchedule {
                needsSchedule = false
                let status = await notifications.update(plan, enabled: reminderDevice != .watch)
                if !needsSchedule { notificationStatus = status }
            }
            schedulingTask = nil
        }
    }

    private func updateWidget() {
        let snapshot: PhoneWidgetSnapshot
        if let forecast {
            guard widgetInput?.forecast != forecast || widgetInput?.warmth != preferences.warmth else { return }
            snapshot = .make(forecast: forecast, warmth: preferences.warmth, now: .now)
        } else {
            let state: PhoneWidgetSnapshot.State
            if city == nil {
                state = locationError == nil ? .selectCity : .locationFailed
            } else {
                state = refreshError == nil ? .loading : .unavailable
            }
            snapshot = PhoneWidgetSnapshot(plan: plan, state: state)
        }
        do {
            try PhoneWidgetCache.write(snapshot)
            widgetInput = forecast.map { ($0, preferences.warmth) }
            widgetWriteFailed = false
            WidgetCenter.shared.reloadTimelines(ofKind: PhoneWidgetSnapshot.kind)
        } catch {
            widgetInput = nil
            widgetWriteFailed = true
        }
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
