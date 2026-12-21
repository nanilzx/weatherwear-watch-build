import SwiftUI
import WidgetKit

#if os(iOS)
private struct OutfitEntry: TimelineEntry {
    let date: Date
    let card: PhoneWidgetCard

    static func preview(at date: Date) -> Self {
        let hour = WeatherHour(date: date, temperature: 22, apparentTemperature: 20, windSpeed: 5, windGust: 7,
                               rainChance: 10, rainAmount: 0, uvIndex: 2, conditionCode: 2)
        let sample = OutfitSnapshot(hour: hour, outfit: OutfitRules.advice(for: hour, warmth: .balanced))
        let tips: [PhoneWidgetCard.Tip] = [
            .init(symbol: "umbrella", text: "可能下雨，记得带伞", time: "16:00"),
            .init(symbol: "wind", text: "体感 14°，带件薄外套", time: "19:00")
        ]
        return Self(date: date, card: PhoneWidgetCard(place: "深圳 · 光明区", title: sample.outfit.recommendation,
                                                    tips: tips, sample: sample, sky: .day))
    }
}

private struct OutfitProvider: TimelineProvider {
    func placeholder(in context: Context) -> OutfitEntry { .preview(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping (OutfitEntry) -> Void) {
        let now = Date.now
        completion(context.isPreview ? .preview(at: now) : OutfitEntry(date: now, card: snapshot(at: now).card(at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OutfitEntry>) -> Void) {
        let now = Date.now
        let snapshot = snapshot(at: now)
        let entries = snapshot.timelineDates(from: now).map { OutfitEntry(date: $0, card: snapshot.card(at: $0)) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    private func snapshot(at date: Date) -> PhoneWidgetSnapshot {
        PhoneWidgetCache.read() ?? PhoneWidgetSnapshot(plan: .empty(cityName: nil, at: date), state: .selectCity)
    }
}

private struct PhoneOutfitView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let card: PhoneWidgetCard

    var body: some View {
        PhoneOutfitContent(card: card, family: family, color: showsBackground && renderingMode == .fullColor)
            .containerBackground(for: .widget) { card.palette.background }
            .widgetURL(URL(string: card.link))
            .accessibilityElement(children: .combine)
    }
}
#endif

extension PhoneWidgetCard {
    var palette: WatchCardPalette {
        if sample?.hour.condition == .snow { return .snow }
        if let sample, sample.outfit.layer >= .warmCoat && sky == .day { return .cold }
        return WatchCardPalette(sky: sky)
    }
}

struct PhoneOutfitContent: View {
    let card: PhoneWidgetCard
    let family: WidgetFamily
    let color: Bool

    var body: some View {
        content.foregroundStyle(color ? Color.white : Color.primary)
    }

    private var lockDetail: String {
        if let label = card.label { return label }
        guard let tip = card.tips.first else { return card.place }
        return [tip.time, tip.text].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder private var content: some View {
        switch family {
        #if os(iOS)
        case .accessoryInline:
            Text("\(card.compactTitle) · \(lockDetail)")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let sample = card.sample, card.label == nil {
                    VStack(spacing: 1) {
                        Image(systemName: sample.outfit.layer >= .lightJacket ? "tshirt.fill" : "tshirt")
                        Text(WeatherDisplay.degrees(sample.hour.apparentTemperature)).font(.headline)
                    }
                    .accessibilityLabel(card.compactTitle)
                } else {
                    Image(systemName: "arrow.clockwise")
                    .accessibilityLabel(lockDetail)
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Text(card.compactTitle).font(.headline)
                Text(lockDetail).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        #endif
        case .systemSmall:
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    weatherIcon.frame(width: 22, height: 22)
                    Text(card.place).font(.caption.weight(.medium)).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                title
                if let sample = card.sample {
                    Text("体感 \(WeatherDisplay.degrees(sample.hour.apparentTemperature))")
                        .font(.subheadline)
                }
                Spacer(minLength: 0)
                divider
                tips(limit: 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .minimumScaleFactor(0.72)
            .lineLimit(1)
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.place).font(.caption.weight(.medium)).truncationMode(.middle)
                        title
                    }
                    Spacer(minLength: 0)
                    if let sample = card.sample {
                        weatherIcon.frame(width: 36, height: 36)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(WeatherDisplay.degrees(sample.hour.temperature)).font(.title)
                            Text("\(sample.hour.condition.name) · 体感 \(WeatherDisplay.degrees(sample.hour.apparentTemperature))")
                                .font(.caption)
                        }
                    }
                }
                Spacer(minLength: 0)
                divider
                tips(limit: 2)
                if family == .systemLarge && !card.hourly.isEmpty {
                    Spacer(minLength: 4)
                    divider
                    hourly
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(card.title).font(.title2.bold()).lineLimit(2)
            if let label = card.label { Text(label).font(.caption2.bold()) }
        }
    }

    private var divider: some View {
        Rectangle().fill(.primary.opacity(0.25)).frame(height: 1)
    }

    @ViewBuilder private var weatherIcon: some View {
        if let sample = card.sample {
            if color, card.sky != .night, let art = WatchArtwork(condition: sample.hour.condition) {
                art.icon()
            } else {
                Image(systemName: card.sky.symbol(for: sample.hour.condition)).resizable().scaledToFit()
            }
        } else {
            Image(systemName: "cloud")
        }
    }

    private func tips(limit: Int) -> some View {
        ForEach(Array(card.tips.prefix(limit).indices), id: \.self) { index in
            let tip = card.tips[index]
            HStack(spacing: 5) {
                Image(systemName: tip.symbol).frame(width: 16)
                if let time = tip.time {
                    Text(time).monospacedDigit().bold()
                        .foregroundStyle(color ? card.palette.iconTint : Color.primary)
                        .widgetAccentable()
                }
                Text(tip.text).lineLimit(limit == 1 ? 2 : 1)
            }
            .font(.caption.weight(.medium))
        }
    }

    private var hourly: some View {
        HStack(spacing: 6) {
            ForEach(card.hourly) { sample in
                VStack(spacing: 8) {
                    Text(WeatherDisplay.upcoming(sample.hour.date, in: card.zone, now: card.sample?.hour.date ?? .now))
                    Image(systemName: sample.hour.condition.symbol).font(.title3)
                    Text("体感 \(WeatherDisplay.degrees(sample.hour.apparentTemperature))")
                    Text(sample.outfit.compactClothing)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .font(.caption)
    }
}

#if os(iOS)
@main
struct WeatherWearPhoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PhoneWidgetSnapshot.kind, provider: OutfitProvider()) { entry in
            PhoneOutfitView(card: entry.card)
        }
        .configurationDisplayName("带件衣")
        .description("现在穿什么，出门还要带什么。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
#endif
