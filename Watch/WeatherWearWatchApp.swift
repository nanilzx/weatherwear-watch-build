import SwiftUI

@main
@MainActor
struct WeatherWearWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            WatchTodayView(store: store)
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await store.runForegroundRefresh()
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Task { await store.foreground() } }
                    else if phase == .inactive { store.resignActive() }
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
