import SwiftUI

struct WatchNotificationCardView: View {
    let card: WatchNotificationCard?
    var fallbackTitle = ""
    var fallbackBody = ""
    var textScale: CGFloat = 1

    @ScaledMetric(relativeTo: .title2) private var headlineSize: CGFloat = 22
    @ScaledMetric(relativeTo: .footnote) private var detailSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    var body: some View {
        Group {
            if let card {
                VStack(alignment: .leading, spacing: 4) {
                    panel(card)
                    if let attributions = card.qWeatherAttributions {
                        Text("天气数据 · 和风天气")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach(Array(attributions.enumerated()), id: \.offset) { _, attribution in
                            Text(attribution)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(fallbackTitle)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(fallbackBody).font(.footnote)
                }
                .watchCardSurface(WatchCardPalette.unavailable.background)
            }
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func panel(_ card: WatchNotificationCard) -> some View {
        let (label, symbol, palette) = card.style.presentation
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 5) {
                Text(heading(for: card, label: label))
                    .font(.system(size: labelSize * textScale, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if card.style != .snow, let snow = card.snowAlertSymbol {
                    WatchCardIcon(tint: WatchCardPalette.snow.iconTint, size: 19) {
                        Image(systemName: snow)
                    }
                }
                WatchCardIcon(tint: palette.iconTint, size: 19) {
                    Image(systemName: symbol)
                }
            }
            Text(card.title)
                .font(.system(size: headlineSize * textScale, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(card.detail)
                .font(.system(size: detailSize * textScale, weight: .semibold).monospacedDigit())
            if let secondary = card.secondaryDetail {
                Text(secondary)
                    .font(.system(size: labelSize * textScale).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
            }
            if !card.actions.isEmpty {
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1)
                    .padding(.vertical, 2)
                ForEach(Array(card.actions.enumerated()), id: \.offset) { _, action in
                    actionRow(action, tint: palette.iconTint)
                }
            }
        }
        .watchCardSurface(palette.background)
    }

    private func heading(for card: WatchNotificationCard, label: String) -> String {
        if card.style == .morning { return card.heading ?? label }
        return card.actions.isEmpty ? label : "天气变化"
    }

    private func actionRow(_ action: WatchNotificationCard.Action, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            WatchCardIcon(tint: action.icon == .sun ? WatchCardPalette.sun.iconTint : tint, size: 19) {
                actionIcon(action.icon)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title).font(.system(size: detailSize * textScale, weight: .semibold))
                Text(action.timing)
                    .font(.system(size: labelSize * textScale).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actionIcon(_ icon: WatchNotificationCard.Action.Icon) -> some View {
        switch icon {
        case .jacket: WatchArtwork.jacket.icon(tinted: true).frame(width: 12, height: 12)
        case .umbrella: WatchArtwork.umbrella.icon(tinted: true).frame(width: 12, height: 12)
        case .boots: Image(systemName: "shoe")
        case .sun: Image(systemName: "sun.max")
        }
    }
}

private extension WatchNotificationCard.Style {
    var presentation: (label: String, symbol: String, palette: WatchCardPalette) {
        switch self {
        case .morning: ("晨报", "sunrise", .day)
        case .wind: ("大风加衣", "wind", .wind)
        case .cold: ("降温加衣", "thermometer.low", .cold)
        case .warm: ("升温提醒", "thermometer.high", .dusk)
        case .rain: ("降雨提醒", "cloud.rain", .rain)
        case .storm: ("雷雨提醒", "cloud.bolt.rain", .rain)
        case .snow: ("降雪提醒", "snowflake", .snow)
        case .sun: ("防晒提醒", "sun.max", .sun)
        }
    }
}
