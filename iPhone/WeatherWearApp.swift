import SwiftUI

@main
@MainActor
struct WeatherWearApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = PhoneStore()

    var body: some Scene {
        WindowGroup {
            TodayView(store: store)
                .task { await store.foreground() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        Task { await store.foreground() }
                    case .background:
                        store.scheduleBackgroundRefresh()
                    default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(PhoneStore.refreshIdentifier)) {
            await store.runBackgroundRefresh()
        }
    }
}
