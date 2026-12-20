import SwiftUI
import WidgetKit

private struct WristOutfitEntry: TimelineEntry {
    let date: Date
    let card: WatchWidgetCard

    static func preview(at date: Date) -> Self {
        Self(
            date: date,
            card: WatchWidgetCard(
                symbol: "tshirt", title: "短袖", time: "13:30", detail: "加件防风衣哦",
                weather: .init(temperature: 26, condition: .clear),
                placeName: "光明区", sky: .day, advice: "穿短袖就好啦"
            )
        )
    }
}

private struct WristOutfitProvider: TimelineProvider {
    func placeholder(in context: Context) -> WristOutfitEntry { .preview(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping (WristOutfitEntry) -> Void) {
        let now = Date.now
        if context.isPreview {
            completion(.preview(at: now))
        } else {
            completion(WristOutfitEntry(date: now, card: snapshot().card(at: now)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WristOutfitEntry>) -> Void) {
        let now = Date.now
        let snapshot = snapshot()
        let entries = snapshot.timelineDates(startingAt: now).map { date in
            WristOutfitEntry(date: date, card: snapshot.card(at: date))
        }
        let policy: TimelineReloadPolicy = entries.count > 1 ? .atEnd : .after(now.addingTimeInterval(30 * 60))
        completion(Timeline(entries: entries, policy: policy))
    }

    private func snapshot() -> WatchWidgetSnapshot { WatchWidgetCache.read() ?? .unsynced }
}

private struct WristOutfitWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let card: WatchWidgetCard

    var body: some View {
        WatchWidgetCardView(card: card, usesAppPalette: showsBackground && renderingMode == .fullColor)
            .containerBackground(for: .widget) {
                WatchWidgetCardView.stackBackground(for: card.sky)
            }
    }
}

@main
struct WeatherWearWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchWidgetSnapshot.kind, provider: WristOutfitProvider()) { entry in
            WristOutfitWidgetView(card: entry.card)
        }
        .configurationDisplayName("带件衣")
        .description("查看当地天气和穿衣建议。")
        .supportedFamilies([.accessoryRectangular])
    }
}
