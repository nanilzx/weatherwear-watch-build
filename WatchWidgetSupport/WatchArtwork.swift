import Foundation
import ImageIO
import SwiftUI

enum WatchArtwork: String {
    case shirt, jacket, umbrella
    case clearDay = "clear-day"
    case partlyCloudyDay = "partly-cloudy-day"
    case overcast, fog, rain, snow, thunderstorms, sunrise, wind

    init?(condition: WeatherCondition) {
        switch condition {
        case .clear: self = .clearDay
        case .partlyCloudy: self = .partlyCloudyDay
        case .overcast: self = .overcast
        case .fog: self = .fog
        case .rain: self = .rain
        case .snow: self = .snow
        case .storm: self = .thunderstorms
        case .unknown: return nil
        }
    }

    func icon(tinted: Bool = false) -> some View {
        let image = bundledImage ?? Image(systemName: fallback)
        return image
            .renderingMode(tinted ? .template : .original)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }

    private var bundledImage: Image? {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "png", subdirectory: "WatchArtwork"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return Image(decorative: image, scale: 3, orientation: .up)
    }

    private var fallback: String {
        switch self {
        case .shirt, .jacket: "tshirt"
        case .umbrella: "umbrella"
        case .clearDay: "sun.max.fill"
        case .partlyCloudyDay: "cloud.sun.fill"
        case .overcast: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .thunderstorms: "cloud.bolt.rain.fill"
        case .sunrise: "sunrise.fill"
        case .wind: "wind"
        }
    }
}
