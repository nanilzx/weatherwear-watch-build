import SwiftUI
import WidgetKit

struct WatchWidgetCardView: View {
    let card: WatchWidgetCard
    let usesAppPalette: Bool

    static func stackBackground(for sky: WatchWidgetCard.Sky) -> some View {
        WatchCardPalette(sky: sky).background
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 55
            Group {
                if usesAppPalette {
                    stack(scale: min(1, geometry.size.height / 68))
                        .foregroundStyle(.white)
                } else {
                    complication(compact: compact)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(usesAppPalette ? card.stackAccessibilityText : card.accessibilityText)
    }

    @ViewBuilder
    private func stack(scale: CGFloat) -> some View {
        if let weather = card.weather {
            VStack(alignment: .leading, spacing: scale) {
                HStack(spacing: 5) {
                    stackHeading(weather.condition.name, scale: scale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    stackIcon(scale: scale)
                }
                Text(WeatherDisplay.degrees(weather.temperature))
                    .font(.system(size: 27 * scale, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    stackAdvice(card.advice ?? card.title, scale: scale)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    if card.qWeatherAttributions != nil {
                        Text("和风天气")
                            .font(.system(size: max(8, 9 * scale)))
                            .foregroundStyle(.white.opacity(0.88))
                            .fixedSize()
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4 * scale) {
                HStack(spacing: 5) {
                    clothingTitle(size: 19 * scale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    stackIcon(scale: scale)
                }
                stackAdvice(card.advice ?? card.detail, scale: scale)
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private func stackHeading(_ condition: String, scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            if let label = card.forecastLabel {
                Text("\(label) · \(condition)").minimumScaleFactor(0.75).layoutPriority(1)
            } else {
                Text(condition).fixedSize()
            }
            if let place = card.placeName {
                Text(" · ")
                Text(place)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.85)
            }
        }
        .font(.system(size: 11 * scale, weight: .medium))
        .lineLimit(1)
        .foregroundStyle(.white.opacity(0.92))
    }

    private func stackIcon(scale: CGFloat) -> some View {
        WatchCardIcon(tint: WatchCardPalette(sky: card.sky).iconTint, size: 18 * scale) {
            Image(systemName: card.stackSymbol)
        }
    }

    private func stackAdvice(_ advice: String, scale: CGFloat) -> some View {
        Text(advice.previewCopy)
            .font(.system(size: 13 * scale, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
                        .minimumScaleFactor(0.7)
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
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .widgetAccentable()
            }
            ViewThatFits(in: .horizontal) {
                Text(card.detail.previewCopy).fixedSize()
                Text(card.narrowDetail)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .font(.system(size: compact ? 10 : 12, weight: card.time == nil ? .medium : .semibold))
            .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
