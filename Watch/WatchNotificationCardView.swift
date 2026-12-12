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
            Text(displayTitle(card))
                .font(.system(size: headlineSize * textScale, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(card.detail.previewCopy)
                .font(.system(size: detailSize * textScale, weight: .semibold).monospacedDigit())
            if let secondary = secondaryLine(card) {
                Text(secondary)
                    .font(.system(size: labelSize * textScale).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
            }
            if !card.actions.isEmpty {
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1)
                    .padding(.vertical, 2)
                ForEach(Array(card.actions.enumerated()), id: \.offset) { index, action in
                    actionRow(action, tint: palette.iconTint, afterAnotherItem: index > 0 || card.style != .morning)
                }
            }
        }
        .watchCardSurface(palette.background)
    }

    private func heading(for card: WatchNotificationCard, label: String) -> String {
        #if os(macOS)
        if card.style != .morning && !card.actions.isEmpty { return "待会儿有风又有雨" }
        switch card.style {
        case .morning: return card.heading ?? "早呀"
        case .wind: return "风要大啦"
        case .cold: return "要降温啦"
        case .warm: return "要暖和啦"
        case .rain: return "可能要下雨啦"
        case .storm: return "可能有雷雨哦"
        case .snow: return "可能要下雪啦"
        case .sun: return "待会儿有点晒"
        }
        #else
        if card.style == .morning { return card.heading ?? label }
        return card.actions.isEmpty ? label : "天气变化"
        #endif
    }

    private func displayTitle(_ card: WatchNotificationCard) -> String {
        #if os(macOS)
        switch card.style {
        case .morning: return card.title.previewCopy
        case .wind: return card.actions.isEmpty ? "加件防风外套吧" : "带件外套哦"
        case .cold: return card.title == "薄外套" ? "添件薄外套吧" : card.title.previewCopy
        case .warm: return "热了就脱一件哦"
        case .rain: return "记得带伞哦"
        case .storm: return "尽量在室内避雨"
        case .snow, .sun: return card.title.previewCopy
        }
        #else
        return card.title
        #endif
    }

    private func secondaryLine(_ card: WatchNotificationCard) -> String? {
        #if os(macOS)
        if card.style == .storm { return "出门注意安全呀" }
        if card.style == .snow { return "路上慢点走哦" }
        #endif
        return card.secondaryDetail
    }

    private func actionRow(_ action: WatchNotificationCard.Action, tint: Color, afterAnotherItem: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            WatchCardIcon(tint: action.icon == .sun ? WatchCardPalette.sun.iconTint : tint, size: 19) {
                actionIcon(action.icon)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(action.previewTitle(afterAnotherItem: afterAnotherItem)).font(.system(size: detailSize * textScale, weight: .semibold))
                Text(action.timing.previewCopy)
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
