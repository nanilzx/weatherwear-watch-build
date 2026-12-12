import Foundation
import XCTest
@testable import WeatherWearCore

#if canImport(UserNotifications)
import UserNotifications
#endif

final class WatchNotificationPayloadTests: XCTestCase {
    func testManualTestUsesALabeledMorningCardWithBothTimedItems() throws {
        let card = WatchNotificationCard.testMorning
        let userInfo = try WatchNotificationPayload.userInfo(for: card)

        XCTAssertEqual(card.style, .morning)
        XCTAssertEqual(card.heading, "测试示例")
        XCTAssertEqual(card.title, "穿短袖就好啦")
        XCTAssertEqual(card.detail, "上午 23°C")
        XCTAssertEqual(card.actions, [
            .init(icon: .jacket, title: "带件外套哦", timing: "14:00 风会大起来"),
            .init(icon: .umbrella, title: "伞也带上吧", timing: "16:00 前后可能下雨")
        ])
        XCTAssertEqual(WatchNotificationPayload.card(from: userInfo), card)
    }

    func testAnOlderCardWithNoItemsIsDistinctFromAnIncompletePayload() throws {
        let emptyCard = Data("""
        {"style":"morning","title":"短袖出门","detail":"上午 22°C","actions":[]}
        """.utf8)
        let missingActions = Data("""
        {"style":"morning","title":"短袖出门","detail":"上午 22°C"}
        """.utf8)
        let key = "weatherWear.watchCard"

        let decoded = try XCTUnwrap(WatchNotificationPayload.card(from: [key: emptyCard]))
        XCTAssertEqual(decoded.actions, [])
        XCTAssertNil(WatchNotificationPayload.card(from: [key: missingActions]))
        XCTAssertNil(WatchNotificationPayload.card(from: [:]))
    }

    #if canImport(UserNotifications)
    func testLocalNotificationRequestRetainsTheFullCard() throws {
        let card = WatchNotificationCard.testMorning
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = WatchNotificationPayload.category
        content.userInfo = try WatchNotificationPayload.userInfo(for: card)
        let request = UNNotificationRequest(identifier: "weatherWear.test", content: content, trigger: nil)

        XCTAssertEqual(request.content.categoryIdentifier, "weatherWear.forecast.card")
        XCTAssertEqual(WatchNotificationPayload.card(from: request.content.userInfo), card)
    }
    #endif
}
