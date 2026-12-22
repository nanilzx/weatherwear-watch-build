import SwiftUI
import WidgetKit

struct WristOutfitEntry: TimelineEntry {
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

extension WristOutfitEntry {
    static func notice(_ issue: WidgetNotice, at date: Date) -> Self {
        var detail = issue.detail
        if #unavailable(watchOS 26.0), issue == .chooseCity {
            detail = "请添加带城市的卡片"
        }
        let card = WatchWidgetCard(symbol: "info.circle", title: issue.title, time: nil,
                                   detail: detail, weather: nil)
        return Self(date: date, card: card)
    }

    static func independent(_ result: Result<IndependentWeather, WidgetNotice>, at date: Date) -> Self {
        switch result {
        case .failure(let issue): return .notice(issue, at: date)
        case .success(let weather):
            var card = WatchWidgetSnapshot(plan: weather.plan, scheduled: []).card(at: date)
            guard card.weather != nil else { return .notice(.expired, at: date) }
            card.detail = [card.placeName, weather.updateLabel(at: date)].compactMap { $0 }.joined(separator: " · ")
            if weather.cached {
                card.forecastLabel = ["缓存", card.forecastLabel].compactMap { $0 }.joined(separator: " · ")
            } else if card.forecastLabel == nil {
                card.forecastLabel = weather.updateLabel(at: date)
            }
            return Self(date: date, card: card)
        }
    }
}

private struct WristOutfitProvider: TimelineProvider {
    func placeholder(in context: Context) -> WristOutfitEntry { .preview(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping (WristOutfitEntry) -> Void) {
        let now = Date.now
        if context.isPreview {
            completion(.preview(at: now))
            return
        }
        switch snapshot() {
        case .success(let value): completion(WristOutfitEntry(date: now, card: value.card(at: now)))
        case .failure(let issue): completion(.notice(issue, at: now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WristOutfitEntry>) -> Void) {
        let now = Date.now
        let retry = now.addingTimeInterval(30 * 60)
        switch snapshot() {
        case .failure(let issue):
            completion(Timeline(entries: [.notice(issue, at: now)], policy: .after(retry)))
        case .success(let value):
            let entries = value.timelineDates(startingAt: now).map { date in
                WristOutfitEntry(date: date, card: value.card(at: date))
            }
            let policy: TimelineReloadPolicy = entries.count > 1 ? .atEnd : .after(retry)
            completion(Timeline(entries: entries, policy: policy))
        }
    }

    private func snapshot() -> Result<WatchWidgetSnapshot, WidgetNotice> {
        WidgetNotice.read(from: WatchWidgetCache.location)
    }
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
struct WeatherWearWidgetBundle: WidgetBundle {
    var body: some Widget {
        WeatherWearWidget()
        IndependentWeatherWidget()
    }
}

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

private struct IndependentWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "org.weatherwear.wrist-independent",
                               intent: IndependentWeatherIntent.self,
                               provider: IndependentWidgetProvider()) { entry in
            WristOutfitWidgetView(card: entry.card)
        }
        .configurationDisplayName("独立天气")
        .description("选择城市，单独查询 Open-Meteo，不跟随 App。")
        .supportedFamilies([.accessoryRectangular])
    }
}
