import SwiftUI
import WidgetKit

struct WatchWidgetCardView: View {
    let card: WatchWidgetCard
    let usesAppPalette: Bool

    private static let ink = Color(red: 0.94, green: 0.97, blue: 0.93)
    private static let muted = Color(red: 0.76, green: 0.85, blue: 0.79)
    private static let mint = Color(red: 0.78, green: 0.95, blue: 0.84)

    static var stackBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.17, green: 0.29, blue: 0.25),
                    Color(red: 0.10, green: 0.18, blue: 0.17)
                ],
                startPoint: .topLeading, endPoint: .bottom
            )
            RadialGradient(
                colors: [Color(red: 0.36, green: 0.46, blue: 0.36).opacity(0.78), .clear],
                center: .init(x: 0.9, y: 0.09), startRadius: 0, endRadius: 145
            )
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 55
            if usesAppPalette {
                stack(compact: compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                complication(compact: compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityText)
    }

    private func stack(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    if card.weather != nil {
                        Text(card.weatherLabel)
                            .font(.system(size: compact ? 9 : 10))
                            .foregroundStyle(Self.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    clothingTitle(size: compact ? 20 : 25)
                        .foregroundStyle(Self.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let weather = card.weather {
                    HStack(spacing: 3) {
                        if let artwork = WatchArtwork(condition: weather.condition) {
                            artwork.icon()
                                .frame(width: compact ? 29 : 35, height: compact ? 23 : 27)
                        }
                        Text(WeatherDisplay.degrees(weather.temperature))
                            .font(.system(size: compact ? 11 : 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(Self.ink)
                    }
                    .fixedSize()
                } else {
                    Image(systemName: card.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Self.mint)
                }
            }
            Rectangle()
                .fill(Self.ink.opacity(0.17))
                .frame(height: 1)
            reminderLine(compact: compact)
        }
    }

    private func complication(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 1 : 2) {
            if card.weather != nil {
                HStack(spacing: 4) {
                    WatchArtwork.shirt.icon(tinted: true)
                        .frame(width: 12, height: 11)
                        .widgetAccentable()
                    Text(card.weatherLabel)
                        .font(.system(size: compact ? 9 : 10))
                        .foregroundStyle(Color.primary.opacity(0.82))
                        .lineLimit(1)
                }
            }
            clothingTitle(size: compact ? 19 : 24)
            reminderLine(compact: compact)
        }
        .padding(.leading, 8)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.8))
                .frame(width: 1)
                .widgetAccentable()
        }
    }

    private func clothingTitle(size: CGFloat) -> some View {
        Text(card.title)
            .font(.system(size: size, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.62)
    }

    private func reminderLine(compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 7) {
            if let time = card.time {
                Text(time)
                    .font(.system(size: compact ? 9 : 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(usesAppPalette ? Self.mint : .primary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, usesAppPalette ? 6 : 0)
                    .padding(.vertical, usesAppPalette && !compact ? 1 : 0)
                    .background {
                        if usesAppPalette {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Self.mint.opacity(0.20))
                        }
                    }
                    .widgetAccentable()
            }
            ViewThatFits(in: .horizontal) {
                Text(card.detail).fixedSize()
                Text(card.narrowDetail)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .font(.system(size: compact ? 10 : 12, weight: card.time == nil ? .medium : .semibold))
            .foregroundStyle(usesAppPalette ? Self.ink : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
