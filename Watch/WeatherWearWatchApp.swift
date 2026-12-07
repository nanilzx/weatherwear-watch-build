import SwiftUI

@main
@MainActor
struct WeatherWearWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            WatchTodayView(store: store)
                .task { store.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.start() }
                }
        }
        .backgroundTask(.watchConnectivity) {
            await store.receiveInBackground()
        }

        WKNotificationScene(controller: WatchNotificationController.self, category: WatchNotificationPayload.category)
    }
}
