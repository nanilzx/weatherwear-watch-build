import SwiftUI

struct WatchNotificationCardView: View {
    let card: WatchNotificationCard?
    var fallbackTitle = ""
    var fallbackBody = ""

    @ScaledMetric(relativeTo: .title2) private var headlineSize: CGFloat = 21
    @ScaledMetric(relativeTo: .footnote) private var detailSize: CGFloat = 12

    private let coolInk = Color(red: 0.94, green: 0.98, blue: 0.95)
    private let coolDetail = Color(red: 0.77, green: 0.88, blue: 0.83)
    private let warmInk = Color(red: 1, green: 0.96, blue: 0.91)
    private let warmDetail = Color(red: 0.94, green: 0.86, blue: 0.78)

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
                    Text(fallbackTitle).font(.headline)
                    Text(fallbackBody).font(.footnote)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func panel(_ card: WatchNotificationCard) -> some View {
        let morning = card.style == .morning
        let ink = morning ? warmInk : coolInk
        let muted = morning ? warmDetail : coolDetail
        return VStack(alignment: .leading, spacing: morning ? 5 : 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    header(card, ink: ink, muted: muted)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    hero(for: card.style).icon(tinted: card.style == .cold)
                        .frame(width: morning ? 26 : 38, height: morning ? 24 : 32)
                        .foregroundStyle(ink)
                        .accessibilityHidden(true)
                }
                header(card, ink: ink, muted: muted)
            }
            if !morning || !card.actions.isEmpty {
                Rectangle()
                    .fill(ink.opacity(0.18))
                    .frame(height: 1)
            }
            if !morning {
                VStack(alignment: .leading, spacing: 5) {
                    Text(card.detail)
                        .font(.system(size: detailSize, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ink)
                    if let secondary = card.secondaryDetail {
                        Text(secondary)
                            .font(.system(size: detailSize).monospacedDigit())
                            .foregroundStyle(muted)
                    }
                }
                .padding(.bottom, card.actions.isEmpty ? 5 : 0)
            }
            ForEach(card.actions, id: \.icon) { action in
                actionRow(action, ink: ink, muted: muted)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, morning ? 9 : 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            panelBackground(morning: morning)
                .clipShape(RoundedRectangle(cornerRadius: 17))
        }
    }

    private func header(_ card: WatchNotificationCard, ink: Color, muted: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let heading = card.heading {
                Text(heading)
                    .font(.system(size: headlineSize * 0.67, weight: .bold))
                    .foregroundStyle(muted)
            }
            Text(card.title)
                .font(.system(size: headlineSize, weight: .bold))
                .foregroundStyle(ink)
                .accessibilityAddTraits(.isHeader)
            if card.style == .morning {
                Text(card.detail)
                    .font(.system(size: detailSize).monospacedDigit())
                    .foregroundStyle(muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func actionRow(_ action: WatchNotificationCard.Action, ink: Color, muted: Color) -> some View {
        let rain = action.icon == .umbrella
        let tint = rain ? Color(red: 1, green: 0.81, blue: 0.59) : Color(red: 0.79, green: 0.96, blue: 0.85)
        return HStack(spacing: 6) {
            actionIcon(action.icon)
                .frame(width: 13, height: 13)
                .foregroundStyle(tint)
                .frame(width: 23, height: 23)
                .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title)
                    .font(.system(size: detailSize, weight: .semibold))
                    .foregroundStyle(ink)
                Text(action.timing)
                    .font(.system(size: detailSize - 1).monospacedDigit())
                    .foregroundStyle(muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actionIcon(_ icon: WatchNotificationCard.Action.Icon) -> some View {
        switch icon {
        case .jacket: WatchArtwork.jacket.icon(tinted: true)
        case .umbrella: WatchArtwork.umbrella.icon(tinted: true)
        case .boots: Image(systemName: "shoe").resizable().scaledToFit()
        case .sun: Image(systemName: "sun.max").resizable().scaledToFit()
        }
    }

    private func hero(for style: WatchNotificationCard.Style) -> WatchArtwork {
        switch style {
        case .morning: .sunrise
        case .wind: .wind
        case .cold: .jacket
        case .rain: .rain
        case .snow: .snow
        case .sun: .clearDay
        }
    }

    private func panelBackground(morning: Bool) -> some View {
        let upper = morning ? Color(red: 0.24, green: 0.21, blue: 0.17) : Color(red: 0.15, green: 0.27, blue: 0.25)
        let lower = morning ? Color(red: 0.15, green: 0.17, blue: 0.14) : Color(red: 0.09, green: 0.17, blue: 0.16)
        let glow = morning ? Color(red: 0.46, green: 0.32, blue: 0.24) : Color(red: 0.29, green: 0.45, blue: 0.38)
        return ZStack {
            LinearGradient(colors: [upper, lower], startPoint: .topLeading, endPoint: .bottom)
            RadialGradient(colors: [glow.opacity(0.86), .clear], center: .topTrailing, startRadius: 0, endRadius: 160)
        }
    }
}
