import Combine
import Foundation
import WatchConnectivity
import WidgetKit
import WatchKit

@MainActor
final class WatchStore: ObservableObject {
    @Published private(set) var plan: ReminderPlan
    @Published private(set) var notificationStatus = LocalNotificationStatus()
    @Published private(set) var testMessage: String?

    @Published private(set) var widgetWriteFailed = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshMessage: String?
    @Published private(set) var locationMessage: String?

    var phoneOnly: Bool { state?.configuration.preferences.device == .phone }
    var lastLocationAt: Date? { state?.configuration.locationFix?.timestamp }
    var watchLocationEnabled: Bool {
        state?.configuration.watchLocationSession != nil && state?.configuration.city?.isCurrentCoordinate == true
    }

    private var state: WeatherTransfer?
    private var active = false
    private var refreshAgain = false
    private var lastForecastRequestAt: Date?
    private static let policyKey = "weatherWear.watchRefresh.v1"
    private var policy: WatchRefreshPolicy {
        didSet {
            if policy != oldValue, let data = try? JSONEncoder().encode(policy) {
                defaults.set(data, forKey: Self.policyKey)
            }
        }
    }
    private var waitForPhoneUntil: Date?
    private let locator = PhoneLocation()
    private static let credentialKey = "watchCredentialID"
    private let defaults = UserDefaults.standard
    private static let cacheKey = "weatherWear.watchPlan.v1"
    private let notifications = LocalNotifications()
    private let connection = WatchPlanReceiver()
    private var latestData: Data?
    private var worker: Task<Void, Never>?
    private var needsUpdate = false
    private var started = false

    init() {
        policy = UserDefaults.standard.data(forKey: Self.policyKey)
            .flatMap { try? JSONDecoder().decode(WatchRefreshPolicy.self, from: $0) } ?? WatchRefreshPolicy()
        let data = UserDefaults.standard.data(forKey: Self.cacheKey)
        let saved = UserDefaults.standard.data(forKey: WeatherTransfer.contextKey).flatMap(WeatherTransfer.decode)
        state = saved
        plan = saved?.plan(at: .now) ?? data.flatMap { try? JSONDecoder().decode(ReminderPlan.self, from: $0) }
            ?? .empty(cityName: nil, at: .now)
        notifications.installDelegate()
    }

    func start() {
        clearRevokedCredential(state?.configuration.credentialID)
        if !started {
            started = true
            connection.start { [weak self] in
                guard let self else { return }
                self.receiveNewestPlan()
                self.retryPairingIfNeeded()
            }
        }
        receiveNewestPlan()
        enqueueUpdate()
    }

    func receiveInBackground() async {
        let previousData = latestData
        let previousCity = state?.configuration.city
        start()
        // The SwiftUI background callback can precede WCSession's delegate.
        for attempt in 0..<32 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
            receiveNewestPlan()
            if connection.finishedDelivering && (latestData != previousData || attempt >= 5) { break }
        }
        if state?.configuration.city != previousCity, !active {
            await refresh(inBackground: true)
        }
        await worker?.value
    }

    func enableNotifications() async {
        do {
            try await notifications.requestPermission()
            testMessage = nil
        } catch {
            testMessage = "暂时无法开启通知，请稍后重试。"
        }
        enqueueUpdate()
        await worker?.value
    }

    func testNotification() async {
        do {
            try await notifications.sendTest()
            testMessage = "测试示例已安排，约 5 秒后触发。"
        } catch {
            testMessage = "测试提醒未能安排，请确认手表通知权限。"
        }
    }

    func foreground() async {
        active = true
        start()
        scheduleRefresh()
        await refresh()
    }

    func runForegroundRefresh() async {
        while !Task.isCancelled {
            let now = Date.now
            // A fetch can finish a few seconds after this loop starts. Align the next
            // check with expiry instead of skipping an entire cycle for those seconds.
            let next = WeatherForecast.nextRefreshDate(
                after: now, forecast: state?.forecast, lastRequestAt: lastForecastRequestAt
            )
            // A weather outage must not delay foreground location or plan checks.
            let delay = next?.timeIntervalSince(now) ?? WeatherForecast.refreshInterval
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard active else { return }
            await refresh()
        }
    }

    func leaveForeground() {
        active = false
        locator.cancel()
        scheduleRefresh()
    }

    func resignActive() {
        // The permission sheet itself can make the scene inactive. Let that request finish.
        active = false
    }

    func backgroundRefresh() async {
        start()
        defer { scheduleRefresh() }
        await refresh(inBackground: true)
        await worker?.value
    }

    private func scheduleRefresh() {
        guard let config = state?.configuration, config.city != nil,
              let date = policy.backgroundDate(at: .now, canQuery: config.watchCanQuery,
                                               canLocate: watchLocationEnabled && locator.canLocateInBackground)
        else { return }
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: date, userInfo: nil
        ) { _ in }
    }

    func refresh(force: Bool = false, inBackground: Bool = false) async {
        guard !Task.isCancelled, !isRefreshing else { return }
        guard state?.configuration.city != nil else {
            if force { refreshMessage = "请先在 iPhone 上选择地点并同步。" }
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshAgain {
                refreshAgain = false
                if !Task.isCancelled { Task { await self.refresh(inBackground: !self.active) } }
            }
        }
        receiveNewestPlan()
        await updateLocation(force: force, inBackground: inBackground)
        if !force, let deadline = waitForPhoneUntil, deadline > .now {
            do { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) }
            catch { return }
        }
        guard !Task.isCancelled, let current = state, let city = current.configuration.city else { return }
        let config = current.configuration
        let now = Date.now
        let reuse = inBackground ? WatchRefreshPolicy.backgroundInterval : WeatherForecast.refreshInterval
        if !force, current.forecast?.isRecent(at: now, within: reuse) == true {
            plan = current.plan(at: now)
            enqueueUpdate()
            // The first interactive Keychain transfer must still work with cached weather.
            guard active, !inBackground, let id = config.credentialID,
                  defaults.string(forKey: Self.credentialKey) != id.uuidString else { return }
        }
        if !config.watchCanQuery {
            refreshMessage = "独立查询需在 iPhone 的和风天气设置中授权。"
            return
        }
        if !force, policy.retryDeadline(at: now) != nil { return }
        if !force, let lastForecastRequestAt,
           (0..<WeatherForecast.refreshInterval).contains(now.timeIntervalSince(lastForecastRequestAt)) {
            return
        }
        refreshMessage = nil
        var previousFetch = current.forecast?.fetchedAt
        do {
            let credentials: QWeatherCredentials?
            if config.source == .qWeather, let id = config.credentialID {
                credentials = try await watchCredentials(id: id)
            } else {
                credentials = nil
            }
            try Task.checkCancellation()
            receiveNewestPlan()
            guard let latest = state, latest.configuration.matchesRequest(config) else { return }
            if !force, latest.forecast?.isRecent(at: .now, within: reuse) == true { return }
            previousFetch = latest.forecast?.fetchedAt
            lastForecastRequestAt = .now
            let incoming: WeatherForecast
            if let credentials {
                incoming = try await QWeatherClient().forecast(for: city, credentials: credentials)
            } else {
                incoming = try await OpenMeteoClient().forecast(for: city)
            }
            try Task.checkCancellation()
            guard var newest = state, newest.configuration.matchesRequest(config), newest.accept(incoming) else { return }
            install(newest)
            connection.publish(newest)
        } catch {
            guard state?.configuration.matchesRequest(config) == true,
                  !Task.isCancelled, !(error is CancellationError) else { return }
            if error is PairingError {
                refreshMessage = "首次授权请靠近 iPhone，打开两端 App 后重试。"
                return
            }
            // Only a newer phone forecast supersedes a failed request, even on manual refresh.
            guard !WatchRefreshPolicy.receivedNewWeather(state?.forecast, since: previousFetch, at: .now) else { return }
            policy.recordFailure(at: .now)
            refreshMessage = (error as? QWeatherError)?.errorDescription ?? "更新失败，请检查网络后重试。"
        }
    }

    private func updateLocation(force: Bool, inBackground: Bool) async {
        guard watchLocationEnabled, let config = state?.configuration else { return }
        if locator.permissionDenied {
            locationMessage = "手表未获定位权限，沿用上次地点。可在系统设置中授权。"
            return
        }
        guard inBackground ? locator.canLocateInBackground : active else { return }
        guard locator.needsAuthorization || policy.shouldLocate(at: .now, fix: config.locationFix, force: force) else { return }
        let previousAttempt = policy.lastLocationAttempt
        policy.recordLocationAttempt(at: .now)
        do {
            let result = try await locator.resolve(userInitiated: !inBackground && active, previous: config.city)
            try Task.checkCancellation()
            guard var latest = state,
                  latest.configuration.watchLocationSession == config.watchLocationSession else { return }
            locationMessage = nil
            let previousCity = latest.configuration.city
            guard latest.configuration.useLocation(result.place, fix: result.fix, at: .now) else { return }
            if let forecast = latest.forecast, !latest.configuration.accepts(forecast) { latest.forecast = nil }
            install(latest)
            // Keep a stationary fix locally. The next forecast can carry it to the phone.
            if latest.configuration.city != previousCity { connection.publish(latest) }
        } catch {
            guard state?.configuration.watchLocationSession == config.watchLocationSession else { return }
            if Task.isCancelled || error is CancellationError {
                policy.recordLocationAttempt(at: previousAttempt)
                return
            }
            locationMessage = (error as? PhoneLocationError) == .permission
                ? "手表未获定位权限，沿用上次地点。可在系统设置中授权。"
                : "手表暂时无法定位，沿用上次地点。"
        }
    }

    private enum PairingError: Error { case unavailable }

    private func watchCredentials(id: UUID) async throws -> QWeatherCredentials {
        if defaults.string(forKey: Self.credentialKey) == id.uuidString,
           let saved = try QWeatherKeychain.load() { return saved }
        guard let data = await connection.requestCredentials(id),
              state?.configuration.credentialID == id,
              let saved = try? JSONDecoder().decode(QWeatherCredentials.self, from: data) else {
            throw PairingError.unavailable
        }
        let checked = try QWeatherCredentials(host: saved.host, key: saved.key)
        try QWeatherKeychain.save(checked)
        defaults.set(id.uuidString, forKey: Self.credentialKey)
        return checked
    }

    private func retryPairingIfNeeded() {
        guard active, !isRefreshing, let id = state?.configuration.credentialID,
              defaults.string(forKey: Self.credentialKey) != id.uuidString else { return }
        Task { await self.refresh() }
    }

    private func clearRevokedCredential(_ id: UUID?) {
        guard let saved = defaults.string(forKey: Self.credentialKey), saved != id?.uuidString else { return }
        do {
            try QWeatherKeychain.remove()
            defaults.removeObject(forKey: Self.credentialKey)
        } catch {
            // Never use a mismatched key. Retry deletion on the next wake.
        }
    }

    private func install(_ transfer: WeatherTransfer) {
        if state?.configuration.matchesRequest(transfer.configuration) != true {
            policy.resetWeather()
            lastForecastRequestAt = nil
            waitForPhoneUntil = nil
        }
        if WatchRefreshPolicy.receivedNewWeather(transfer.forecast, since: state?.forecast?.fetchedAt, at: .now) {
            policy.resetWeather()
        }
        if state?.configuration.watchLocationSession != transfer.configuration.watchLocationSession {
            policy.recordLocationAttempt(at: nil)
            locator.cancel()
            locationMessage = nil
        }
        connection.discardObsoleteUpdate(for: transfer.configuration)
        clearRevokedCredential(transfer.configuration.credentialID)
        state = transfer
        if let data = try? transfer.encoded() { defaults.set(data, forKey: WeatherTransfer.contextKey) }
        plan = transfer.plan(at: .now)
        refreshMessage = nil
        enqueueUpdate()
    }

    private func receiveNewestPlan() {
        guard let data = connection.newestData, data != latestData,
              let incoming = WeatherTransfer.decode(data) else { return }
        latestData = data
        let previous = state?.configuration
        if var current = state {
            guard incoming.issuedAt > current.issuedAt else { return }
            current.applyPhone(incoming)
            install(current)
        } else {
            install(incoming)
        }
        if let current = state, current.configuration.city != previous?.city,
           current.configuration.watchCanQuery, current.forecast == nil {
            waitForPhoneUntil = Date.now.addingTimeInterval(WeatherTransfer.peerRefreshGrace)
        }
        if let config = state?.configuration,
           previous?.matchesRequest(config) != true || previous?.watchLocationSession != config.watchLocationSession {
            scheduleRefresh()
            if isRefreshing { refreshAgain = true }
            else if active { Task { await self.refresh() } }
        }
    }

    private func enqueueUpdate() {
        needsUpdate = true
        guard worker == nil else { return }
        worker = Task {
            while needsUpdate {
                needsUpdate = false
                let currentPlan = plan
                let status = await notifications.update(currentPlan)
                guard currentPlan == plan else { continue }
                notificationStatus = status
                if let state {
                    connection.publishSchedule(notifications.actionDates, with: state)
                }
                let snapshot = WatchWidgetSnapshot(plan: currentPlan, scheduled: status.scheduled)
                do {
                    if try WatchWidgetCache.write(snapshot) || widgetWriteFailed {
                        WidgetCenter.shared.reloadTimelines(ofKind: WatchWidgetSnapshot.kind)
                    }
                    widgetWriteFailed = false
                } catch {
                    widgetWriteFailed = true
                }
            }
            worker = nil
        }
    }
}

private extension WeatherConfiguration {
    func matchesRequest(_ other: WeatherConfiguration) -> Bool {
        city == other.city && source == other.source && credentialID == other.credentialID
    }
}

private final class WatchPlanReceiver: NSObject, WCSessionDelegate {
    @MainActor private var pending: WeatherTransfer?
    @MainActor private var actionDates: [String: Date]?

    @MainActor
    func publishSchedule(_ dates: [String: Date], with state: WeatherTransfer) {
        guard dates != actionDates else { return }
        actionDates = dates
        publish(state)
    }

    @MainActor
    func discardObsoleteUpdate(for config: WeatherConfiguration) {
        guard let old = pending?.configuration else { return }
        if old.watchLocationSession != config.watchLocationSession || !old.matchesRequest(config) {
            pending = nil
        }
    }

    @MainActor
    func publish(_ value: WeatherTransfer) {
        var update = value
        update.watchActionDates = actionDates
        pending = update
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = try? update.encoded() else { return }
        do {
            try WCSession.default.updateApplicationContext([WeatherTransfer.contextKey: data])
            pending = nil
        } catch {
            // Retry on the next activation, or replace with a newer fetch.
        }
    }

    @MainActor
    func requestCredentials(_ id: UUID) async -> Data? {
        guard WCSession.isSupported() else { return nil }
        for _ in 0..<20 {
            if WCSession.default.activationState == .activated && WCSession.default.isReachable { break }
            if Task.isCancelled { return nil }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([WeatherTransfer.credentialRequest: id.uuidString], replyHandler: { reply in
                continuation.resume(returning: reply[WeatherTransfer.credentialRequest] as? Data)
            }, errorHandler: { _ in continuation.resume(returning: nil) })
        }
    }

    @MainActor private var onUpdate: (() -> Void)?

    @MainActor
    func start(onUpdate: @escaping () -> Void) {
        self.onUpdate = onUpdate
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    @MainActor
    var newestData: Data? {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return nil }
        return WCSession.default.receivedApplicationContext[WeatherTransfer.contextKey] as? Data
    }

    @MainActor
    var finishedDelivering: Bool {
        guard WCSession.isSupported() else { return true }
        let session = WCSession.default
        return session.activationState == .activated && !session.hasContentPending
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        notify()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { notify() }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        notify()
    }

    private func notify() {
        Task { @MainActor [weak self] in
            self?.onUpdate?()
            if let pending = self?.pending { self?.publish(pending) }
        }
    }
}
