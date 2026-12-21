import SwiftUI
import UserNotifications
import WatchKit

final class WatchNotificationController: WKUserNotificationHostingController<WatchNotificationCardView> {
    private var card: WatchNotificationCard?
    private var fallbackTitle = ""
    private var fallbackBody = ""

    override var body: WatchNotificationCardView {
        WatchNotificationCardView(card: card, fallbackTitle: fallbackTitle, fallbackBody: fallbackBody)
    }

    override func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        card = WatchNotificationPayload.card(from: content.userInfo)
        fallbackTitle = content.title
        fallbackBody = content.body
    }
}
