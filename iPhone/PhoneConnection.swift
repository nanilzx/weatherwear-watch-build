import Foundation
import WatchConnectivity

// The newest-snapshot WCSession pattern also appears in Cumulus (MIT).
// See ThirdPartyNotices/Cumulus-LICENSE.txt.
final class PhoneConnection: NSObject, WCSessionDelegate {
    enum Status {
        case connecting, unpaired, needsWatchApp, ready, submitted, retry

        var message: String {
            switch self {
            case .connecting: "正在连接 Apple Watch"
            case .unpaired: "等待配对 Apple Watch"
            case .needsWatchApp: "请在手表上安装「看天穿衣」"
            case .ready: "手表已连接"
            case .submitted: "计划已提交给手表同步"
            case .retry: "暂时未能同步，稍后会重试"
            }
        }

        var symbol: String {
            switch self {
            case .ready, .submitted: "applewatch"
            case .connecting: "arrow.triangle.2.circlepath"
            case .unpaired, .needsWatchApp, .retry: "applewatch.slash"
            }
        }
    }

    @MainActor var onStatus: ((Status) -> Void)?
    @MainActor private var latestPlan: ReminderPlan?
    @MainActor private var started = false

    @MainActor
    func start() {
        guard WCSession.isSupported() else {
            onStatus?(.unpaired)
            return
        }
        guard !started else { return }
        started = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    @MainActor
    func publish(_ plan: ReminderPlan) {
        latestPlan = plan
        sendLatest()
    }

    @MainActor
    func sendLatest() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            onStatus?(.connecting)
            return
        }
        guard session.isPaired else {
            onStatus?(.unpaired)
            return
        }
        guard session.isWatchAppInstalled else {
            onStatus?(.needsWatchApp)
            return
        }
        guard let latestPlan else {
            onStatus?(.ready)
            return
        }

        do {
            let data = try JSONEncoder().encode(latestPlan)
            try session.updateApplicationContext([ReminderPlan.contextKey: data])
            onStatus?(.submitted)
        } catch {
            onStatus?(.retry)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let failed = error != nil
        Task { @MainActor [weak self] in
            if failed { self?.onStatus?(.retry) }
            else { self?.sendLatest() }
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.sendLatest() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
