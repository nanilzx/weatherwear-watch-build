import Combine
import Foundation
import WatchConnectivity
import WidgetKit
import WatchKit

@MainActor
final class WatchStore: ObservableObject {
    @Published private(set) var plan: ReminderPlan
    @Published private(set) var notificationStatus = WatchNotificationStatus()
    @Published private(set) var testMessage: String?

    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshMessage: String?
    private var state: WeatherTransfer?
    private var active = false
    private static let credentialKey = "watchCredentialID"
    private let defaults = UserDefaults.standard
    private static let cacheKey = "weatherWear.watchPlan.v1"
    private let notifications = WatchNotifications()
    private let connection = WatchPlanReceiver()
    private var latestData: Data?
    private var worker: Task<Void, Never>?
    private var needsUpdate = false
    private var started = false

    init() {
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
        start()
        // The SwiftUI background callback can precede WCSession's delegate.
        for attempt in 0..<32 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
            receiveNewestPlan()
            if connection.finishedDelivering && (latestData != previousData || attempt >= 5) { break }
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

    func leaveForeground() {
        active = false
        scheduleRefresh()
    }

    func backgroundRefresh() async {
        start()
        scheduleRefresh()
        await refresh()
        await worker?.value
    }

    private func scheduleRefresh() {
        guard state?.configuration.city != nil else { return }
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date.now.addingTimeInterval(30 * 60), userInfo: nil
        ) { _ in }
    }

    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        guard let state, let city = state.configuration.city else {
            if force { refreshMessage = "请先在 iPhone 上选择地点并同步。" }
            return
        }
        let config = state.configuration
        if config.source == .qWeather && config.credentialID == nil {
            refreshMessage = "独立查询需在 iPhone 的和风天气设置中授权。"
            return
        }
        isRefreshing = true
        refreshMessage = nil
        defer {
            isRefreshing = false
            if active, self.state?.configuration != config {
                Task { await self.refresh() }
            }
        }
        do {
            let credentials: QWeatherCredentials?
            if config.source == .qWeather, let id = config.credentialID {
                credentials = try await watchCredentials(id: id)
            } else {
                credentials = nil
            }
            try Task.checkCancellation()
            guard self.state?.configuration == config else { return }
            if !force, let date = self.state?.forecast?.fetchedAt,
               (0..<300).contains(Date.now.timeIntervalSince(date)), plan.observation?.live(at: .now, validUntil: plan.validUntil) != nil {
                return
            }
            let incoming: WeatherForecast
            if let credentials {
                incoming = try await QWeatherClient().forecast(for: city, credentials: credentials)
            } else {
                incoming = try await OpenMeteoClient().forecast(for: city)
            }
            try Task.checkCancellation()
            guard var newest = self.state, newest.configuration == config, newest.accept(incoming) else { return }
            install(newest)
            connection.publish(newest)
        } catch {
            guard self.state?.configuration == config, !Task.isCancelled else { return }
            if error is PairingError { refreshMessage = "首次授权请靠近 iPhone，打开两端 App 后重试。" }
            else { refreshMessage = (error as? QWeatherError)?.errorDescription ?? "更新失败，请检查网络后重试。" }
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
        let changed = state?.configuration != incoming.configuration
        if var current = state {
            guard incoming.issuedAt > current.issuedAt else { return }
            current.applyPhone(incoming)
            install(current)
        } else {
            install(incoming)
        }
        if changed {
            scheduleRefresh()
            if active { Task { await self.refresh() } }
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
                let snapshot = WatchWidgetSnapshot(plan: currentPlan, scheduled: status.scheduled)
                if WatchWidgetCache.write(snapshot) {
                    WidgetCenter.shared.reloadTimelines(ofKind: WatchWidgetSnapshot.kind)
                }
            }
            worker = nil
        }
    }
}

private final class WatchPlanReceiver: NSObject, WCSessionDelegate {
    @MainActor private var pending: WeatherTransfer?

    @MainActor
    func publish(_ value: WeatherTransfer) {
        pending = value
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = try? value.encoded() else { return }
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
