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
            case .needsWatchApp: "请在手表上安装「带件衣」"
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
    @MainActor var onWeather: ((WeatherTransfer) -> Void)?
    @MainActor var credentials: ((UUID) -> Data?)?
    @MainActor private var latest: WeatherTransfer?
    @MainActor private var submitted = false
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
    func publish(_ transfer: WeatherTransfer) {
        if submitted, latest?.configuration == transfer.configuration, latest?.forecast == transfer.forecast { return }
        latest = transfer
        submitted = false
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
        guard let latest else {
            onStatus?(.ready)
            return
        }

        do {
            try session.updateApplicationContext([WeatherTransfer.contextKey: latest.encoded()])
            submitted = true
            onStatus?(.submitted)
        } catch {
            submitted = false
            onStatus?(.retry)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let failed = error != nil || state != .activated
        Task { @MainActor [weak self] in
            if failed {
                self?.started = false
                self?.onStatus?(.retry)
            } else {
                self?.readWeather()
                self?.sendLatest()
            }
        }
    }

    @MainActor
    private func readWeather() {
        guard let data = WCSession.default.receivedApplicationContext[WeatherTransfer.contextKey] as? Data,
              let transfer = WeatherTransfer.decode(data) else { return }
        onWeather?(transfer)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WeatherTransfer.contextKey] as? Data,
              let transfer = WeatherTransfer.decode(data) else { return }
        Task { @MainActor [weak self] in self?.onWeather?(transfer) }
    }

    // Credentials only travel in an interactive reply to this paired Watch, never in a cached context.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        guard let raw = message[WeatherTransfer.credentialRequest] as? String, let id = UUID(uuidString: raw) else {
            replyHandler([:])
            return
        }
        Task { @MainActor [weak self] in
            guard let data = self?.credentials?(id) else { replyHandler([:]); return }
            replyHandler([WeatherTransfer.credentialRequest: data])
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
