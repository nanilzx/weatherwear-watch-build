import SwiftUI

@main
@MainActor
struct WeatherWearWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            WatchTodayView(store: store)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Task { await store.foreground() } }
                    else if phase == .background { store.leaveForeground() }
                }
        }
        .backgroundTask(.appRefresh) { _ in
            await store.backgroundRefresh()
        }
        .backgroundTask(.watchConnectivity) {
            await store.receiveInBackground()
        }

        WKNotificationScene(controller: WatchNotificationController.self, category: WatchNotificationPayload.category)
    }
}
