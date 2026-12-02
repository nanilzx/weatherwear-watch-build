import Combine
import Foundation
import WatchConnectivity
import WidgetKit

@MainActor
final class WatchStore: ObservableObject {
    @Published private(set) var plan: ReminderPlan
    @Published private(set) var notificationStatus = WatchNotifications.Status()
    @Published private(set) var testMessage: String?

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
        self.latestData = data
        plan = data.flatMap { try? JSONDecoder().decode(ReminderPlan.self, from: $0) }
            ?? .empty(cityName: nil, at: .now)
        notifications.installDelegate()
    }

    func start() {
        if !started {
            started = true
            connection.start { [weak self] in self?.receiveNewestPlan() }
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
        let next = notificationStatus.scheduled.first { $0.triggerAt > .now && $0.watchCard != nil }
        do {
            try await notifications.sendTest(using: next)
            testMessage = "测试提醒已安排，约 5 秒后触发。"
        } catch {
            testMessage = "测试提醒未能安排，请确认手表通知权限。"
        }
    }

    private func receiveNewestPlan() {
        guard let data = connection.newestData, data != latestData,
              let plan = try? JSONDecoder().decode(ReminderPlan.self, from: data) else { return }
        latestData = data
        defaults.set(data, forKey: Self.cacheKey)
        self.plan = plan
        enqueueUpdate()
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
        return WCSession.default.receivedApplicationContext[ReminderPlan.contextKey] as? Data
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

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        notify()
    }

    private func notify() {
        Task { @MainActor [weak self] in self?.onUpdate?() }
    }
}
