import ImageIO
import SwiftUI

struct PhoneTheme {
    let scheme: ColorScheme

    var background: Color { color(light: 0xEEF3FB, dark: 0x0B1321) }
    var surface: Color { color(light: 0xFFFFFF, dark: 0x142034) }
    var search: Color { color(light: 0xE5EDF9, dark: 0x1B2A41) }
    var selection: Color { color(light: 0xD9E8FB, dark: 0x223A5B) }
    var primary: Color { color(light: 0x14233A, dark: 0xF5F8FE) }
    var secondary: Color { color(light: 0x465A76, dark: 0xAEBFD8) }
    var accent: Color { color(light: 0x214E91, dark: 0xA9D0FF) }
    var tint: Color { color(light: 0x315EA6, dark: 0x5584D4) }
    var buttonFill: Color { color(light: 0x315EA6, dark: 0x6494E3) }
    var buttonInk: Color { color(light: 0xFFFFFF, dark: 0x09172B) }
    var aqua: Color { color(light: 0x176A64, dark: 0xA3E1D7) }
    var warm: Color { color(light: 0x8A570D, dark: 0xF5D18C) }
    var border: Color { accent.opacity(0.17) }

    private func color(light: UInt32, dark: UInt32) -> Color {
        let rgb = scheme == .dark ? dark : light
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}

struct PhoneGlyph: View {
    let name: String
    var size: CGFloat = 18

    private static let artwork: [String: Image] = {
        let urls = Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: "PhoneArtwork") ?? []
        return urls.reduce(into: [:]) { images, url in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
            images[url.deletingPathExtension().lastPathComponent] = Image(decorative: image, scale: 4, orientation: .up)
        }
    }()

    var body: some View {
        (Self.artwork[name] ?? Image(systemName: name))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    static func weather(_ condition: WeatherCondition, sky: WeatherSky, windproof: Bool = false) -> String {
        switch sky.symbol(for: condition, windproof: windproof) {
        case "sun.max": "sun"
        case "moon.stars": "moon-stars"
        case "cloud.rain": "cloud-rain"
        case let symbol: symbol
        }
    }
}

struct PhoneBadge: View {
    let icon: String
    let tint: Color
    var size: CGFloat = 32
    var background: Color?

    var body: some View {
        PhoneGlyph(name: icon, size: size * 0.56)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(background ?? tint.opacity(0.15), in: Circle())
    }
}

struct PhoneRowLabel: View {
    let title: String
    let icon: String
    let theme: PhoneTheme
    var detail: String?
    var tint: Color?

    var body: some View {
        HStack(spacing: 10) {
            PhoneBadge(icon: icon, tint: tint ?? theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PhoneSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PhonePrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    let theme: PhoneTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(enabled ? theme.buttonInk : theme.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(enabled ? theme.buttonFill : theme.selection, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

extension View {
    func phonePanel(_ theme: PhoneTheme, fill: Color? = nil, radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return self
            .background(fill ?? theme.surface, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(theme.border).allowsHitTesting(false) }
    }

    func phoneRow() -> some View {
        self
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
            .contentShape(Rectangle())
    }

    func phoneCanvas(_ theme: PhoneTheme) -> some View {
        self
            .foregroundStyle(theme.primary)
            .tint(theme.tint)
            .background(theme.background.ignoresSafeArea())
    }
}
