import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class WatchNotifications {
    enum Access: Equatable {
        case undetermined, denied, quiet, allowed

        var canSchedule: Bool { self == .allowed || self == .quiet }
    }

    struct Status {
        var access: Access = .undetermined
        var scheduled: [WeatherReminder] = []
        var hadError = false
    }

    private struct Scheduled: Codable {
        let date: Date
        let actionIDs: [String]
    }

    private struct History: Codable {
        var scheduled: [String: Scheduled] = [:]
        var handled: [String: Date] = [:]

        mutating func recognizeDue(at now: Date) {
            let due = scheduled.filter { $0.value.date <= now }
            for (id, request) in due {
                for action in request.actionIDs { handled[action] = request.date }
                scheduled.removeValue(forKey: id)
            }
            let cutoff = now.addingTimeInterval(-3 * 24 * 3600)
            handled = handled.filter { $0.value >= cutoff }
        }
    }

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private let presentation = NotificationPresentation()
    private let historyKey = "weatherWear.watchScheduleHistory.v1"

    func installDelegate() {
        center.delegate = presentation
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: WatchNotificationPayload.category, actions: [], intentIdentifiers: [], options: []
            )
        ])
    }

    func requestPermission() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
    }

    func sendTest(using reminder: WeatherReminder?) async throws {
        let settings = await center.notificationSettings()
        guard Self.access(for: settings).canSchedule else { throw PreviewError.permissionNeeded }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let preview = content(
            title: "添衣通知测试",
            body: reminder?.body ?? "这条提醒由 Apple Watch 发出。",
            card: reminder?.watchCard
        )
        let request = UNNotificationRequest(
            identifier: "weatherWear.test", content: preview, trigger: trigger
        )
        try await center.add(request)
    }

    func update(_ plan: ReminderPlan) async -> Status {
        let settings = await center.notificationSettings()
        let access = Self.access(for: settings)
        let pending = await center.pendingNotificationRequests()
        let owned = pending.filter { $0.identifier.hasPrefix(ReminderPlan.notificationPrefix) }
        let byID = Dictionary(uniqueKeysWithValues: owned.map { ($0.identifier, $0) })

        var history = loadHistory()
        let now = Date.now
        history.recognizeDue(at: now)
        let desired = access.canSchedule ? plan.pending(at: now, handledIDs: Set(history.handled.keys)) : []
        let desiredIDs = Set(desired.map(\.id))
        let obsolete = owned.map(\.identifier).filter { !desiredIDs.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        history.scheduled = history.scheduled.filter { desiredIDs.contains($0.key) }

        var status = Status(access: access)
        for reminder in desired {
            guard reminder.triggerAt > .now else { continue }
            do {
                if !matches(byID[reminder.id], reminder: reminder) {
                    try await center.add(request(for: reminder))
                }
                history.scheduled[reminder.id] = Scheduled(date: reminder.triggerAt, actionIDs: reminder.actionIDs)
                status.scheduled.append(reminder)
            } catch {
                center.removePendingNotificationRequests(withIdentifiers: [reminder.id])
                history.scheduled.removeValue(forKey: reminder.id)
                status.hadError = true
            }
        }
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: historyKey) }
        return status
    }

    private func matches(_ request: UNNotificationRequest?, reminder: WeatherReminder) -> Bool {
        guard let request, let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let date = trigger.nextTriggerDate() else { return false }
        return abs(date.timeIntervalSince(reminder.triggerAt)) < 1
            && request.content.title == reminder.title && request.content.body == reminder.body
            && request.content.categoryIdentifier == (reminder.watchCard == nil ? "" : WatchNotificationPayload.category)
            && WatchNotificationPayload.card(from: request.content) == reminder.watchCard
    }

    private func request(for reminder: WeatherReminder) -> UNNotificationRequest {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var date = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.triggerAt)
        date.calendar = calendar
        date.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
        return UNNotificationRequest(
            identifier: reminder.id,
            content: content(title: reminder.title, body: reminder.body, card: reminder.watchCard),
            trigger: trigger
        )
    }

    private func content(title: String, body: String, card: WatchNotificationCard?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let card, let data = try? JSONEncoder().encode(card) {
            content.categoryIdentifier = WatchNotificationPayload.category
            content.userInfo[WatchNotificationPayload.cardKey] = data
        }
        return content
    }

    private func loadHistory() -> History {
        guard let data = defaults.data(forKey: historyKey),
              let history = try? JSONDecoder().decode(History.self, from: data) else { return History() }
        return history
    }

    private static func access(for settings: UNNotificationSettings) -> Access {
        switch settings.authorizationStatus {
        case .notDetermined: .undetermined
        case .authorized: settings.alertSetting == .enabled ? .allowed : .quiet
        case .provisional: .quiet
        default: .denied
        }
    }

    private enum PreviewError: LocalizedError {
        case permissionNeeded
        var errorDescription: String? { "请先在手表上允许通知。" }
    }
}

enum WatchNotificationPayload {
    static let category = "weatherWear.forecast.card"
    static let cardKey = "weatherWear.watchCard"

    static func card(from content: UNNotificationContent) -> WatchNotificationCard? {
        guard let data = content.userInfo[cardKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchNotificationCard.self, from: data)
    }
}

final class WatchNotificationController: WKUserNotificationHostingController<WatchNotificationCardView> {
    private var card: WatchNotificationCard?
    private var fallbackTitle = ""
    private var fallbackBody = ""

    override var body: WatchNotificationCardView {
        WatchNotificationCardView(card: card, fallbackTitle: fallbackTitle, fallbackBody: fallbackBody)
    }

    override func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        card = WatchNotificationPayload.card(from: content)
        fallbackTitle = content.title
        fallbackBody = content.body
    }
}

private final class NotificationPresentation: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
