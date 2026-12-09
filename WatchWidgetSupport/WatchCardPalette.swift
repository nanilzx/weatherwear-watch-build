import SwiftUI

enum WatchCardPalette {
    case day, dusk, night, rain, unavailable, wind, cold, snow, sun

    init(sky: WatchWidgetCard.Sky) {
        switch sky {
        case .day: self = .day
        case .dusk: self = .dusk
        case .night: self = .night
        case .rain: self = .rain
        case .unavailable: self = .unavailable
        }
    }

    var background: LinearGradient {
        let colors: [UInt32] = switch self {
        case .day: [0x2B4887, 0x326092, 0x47718C]
        case .dusk: [0x574F74, 0x796785, 0x856157]
        case .night: [0x070629, 0x04183D, 0x314B6D]
        case .rain: [0x1F2A3F, 0x2D3F55, 0x4A5B6F]
        case .unavailable: [0x202A38, 0x334355]
        case .wind: [0x19394F, 0x2C5065, 0x41676D]
        case .cold: [0x1D2E56, 0x324B73, 0x476581]
        case .snow: [0x263A51, 0x3D5369, 0x506878]
        case .sun: [0x3E343E, 0x5F4841, 0x795B3F]
        }
        return LinearGradient(
            colors: colors.map { rgb in
                Color(red: Double((rgb >> 16) & 255) / 255,
                      green: Double((rgb >> 8) & 255) / 255,
                      blue: Double(rgb & 255) / 255)
            },
            startPoint: .top, endPoint: .bottom
        )
    }

    var iconTint: Color {
        switch self {
        case .day, .sun: Color(red: 1, green: 0.89, blue: 0.60)
        case .dusk: Color(red: 1, green: 0.79, blue: 0.61)
        case .night, .rain, .cold, .snow: Color(red: 0.82, green: 0.91, blue: 1)
        case .wind: Color(red: 0.76, green: 0.92, blue: 0.88)
        case .unavailable: .white
        }
    }
}

struct WatchCardIcon<Content: View>: View {
    let tint: Color
    var size: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(.system(size: size * 2 / 3, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(.black.opacity(0.28), in: Circle())
            .accessibilityHidden(true)
    }
}

extension View {
    func watchCardSurface(_ background: some ShapeStyle) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15)
        return self
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.1)).allowsHitTesting(false) }
    }
}
