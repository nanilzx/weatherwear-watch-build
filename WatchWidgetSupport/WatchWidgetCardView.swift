import SwiftUI
import WidgetKit

struct WatchWidgetCardView: View {
    let card: WatchWidgetCard
    let usesAppPalette: Bool

    static let mint = Color(red: 0.74, green: 0.94, blue: 0.77)
    static let pine = Color(red: 0.09, green: 0.22, blue: 0.17)
    static let spruce = Color(red: 0.15, green: 0.33, blue: 0.26)

    private var accent: Color { usesAppPalette ? Self.mint : .primary }
    private var detailInk: Color { usesAppPalette ? Color.white.opacity(0.83) : Color.primary.opacity(0.86) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: card.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                    .widgetAccentable()
                Text(card.title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            HStack(spacing: 5) {
                if let time = card.time {
                    Text(time)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accent)
                        .fixedSize()
                        .widgetAccentable()
                }
                Text(card.detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(detailInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityText)
    }
}
