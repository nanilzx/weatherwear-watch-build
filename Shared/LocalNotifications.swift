import Foundation

struct LocalNotificationStatus {
    enum Access: Equatable {
        case undetermined, denied, quiet, allowed

        var canSchedule: Bool { self == .allowed || self == .quiet }
    }

    var access: Access = .undetermined
    var scheduled: [WeatherReminder] = []
    var hadError = false
}

#if os(watchOS) || os(iOS)
import UserNotifications

@MainActor
final class LocalNotifications {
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
    #if os(watchOS)
    private let historyKey = "weatherWear.watchScheduleHistory.v1"
    #else
    private let historyKey = "weatherWear.phoneScheduleHistory.v1"
    #endif

    // A request may have fallen due while the app was asleep. Keep its original time
    // so the receiving device can apply the cutoff at the moment of handoff.
    var actionDates: [String: Date] {
        let history = loadHistory()
        var dates = history.handled
        for scheduled in history.scheduled.values {
            for action in scheduled.actionIDs { dates[action] = scheduled.date }
        }
        return dates
    }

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

    func sendTest() async throws {
        let settings = await center.notificationSettings()
        guard Self.access(for: settings).canSchedule else { throw PreviewError.permissionNeeded }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let card = WatchNotificationCard.testMorning
        let lines = [card.title, card.detail] + card.actions.map { "\($0.title) · \($0.timing)" }
        let preview = content(title: "带件衣通知测试", body: lines.joined(separator: "\n"), card: card)
        let request = UNNotificationRequest(
            identifier: "weatherWear.test", content: preview, trigger: trigger
        )
        try await center.add(request)
    }

    func update(_ plan: ReminderPlan, enabled: Bool = true) async -> LocalNotificationStatus {
        let settings = await center.notificationSettings()
        let access = Self.access(for: settings)
        let pending = await center.pendingNotificationRequests()
        let byID = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })

        var history = loadHistory()
        let now = Date.now
        history.recognizeDue(at: now)
        let desired = enabled && access.canSchedule ? plan.pending(at: now, handledIDs: Set(history.handled.keys))
            .map { $0.markingOldForecast(fetchedAt: plan.fetchedAt) } : []
        let desiredIDs = Set(desired.map(\.id))
        let obsolete = ReminderPlan.obsoleteNotificationIDs(pending.map(\.identifier), keeping: desiredIDs)
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        history.scheduled = history.scheduled.filter { desiredIDs.contains($0.key) }

        var status = LocalNotificationStatus(access: access)
        for scheduled in desired {
            #if os(iOS)
            let reminder = scheduled.phoneCopy
            #else
            let reminder = scheduled
            #endif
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
            && WatchNotificationPayload.card(from: request.content.userInfo) == reminder.watchCard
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
        if let card, let userInfo = try? WatchNotificationPayload.userInfo(for: card) {
            content.categoryIdentifier = WatchNotificationPayload.category
            content.userInfo = userInfo
        }
        return content
    }

    private func loadHistory() -> History {
        guard let data = defaults.data(forKey: historyKey),
              let history = try? JSONDecoder().decode(History.self, from: data) else { return History() }
        return history
    }

    private static func access(for settings: UNNotificationSettings) -> LocalNotificationStatus.Access {
        switch settings.authorizationStatus {
        case .notDetermined: .undetermined
        case .authorized: settings.alertSetting == .enabled ? .allowed : .quiet
        case .provisional: .quiet
        default: .denied
        }
    }

    private enum PreviewError: LocalizedError {
        case permissionNeeded
        var errorDescription: String? { "请先允许「带件衣」发送通知。" }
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
#endif
