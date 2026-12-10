import SwiftUI

@main
@MainActor
struct WeatherWearApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = PhoneStore()

    var body: some Scene {
        WindowGroup {
            #if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
            if let preview = PhonePreview.requested {
                PhonePreviewView(preview: preview)
            } else {
                liveView
            }
            #else
            liveView
            #endif
        }
        .backgroundTask(.appRefresh(PhoneStore.refreshIdentifier)) {
            await store.runBackgroundRefresh()
        }
    }

    private var liveView: some View {
        TodayView(store: store)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await store.runForegroundRefresh()
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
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
}
