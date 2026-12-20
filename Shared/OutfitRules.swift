import Foundation

// Temperature bands adapted from Cumulus's OutfitClassifier (MIT).
// See ThirdPartyNotices/Cumulus-LICENSE.txt.
enum OutfitRules {
    static func advice(for hour: WeatherHour, warmth: WarmthPreference) -> OutfitAdvice {
        let adjustedTemperature = hour.apparentTemperature + warmth.clothingAdjustment
        let feelsWindy = hour.windSpeed >= 28 || hour.windGust >= 40
        let windproof = feelsWindy && adjustedTemperature < 26
        let baseLayer = layer(for: adjustedTemperature)
        let layer = windproof ? max(baseLayer, .lightJacket) : baseLayer

        return OutfitAdvice(
            layer: layer,
            windproof: windproof,
            precipitation: precipitation(for: hour),
            sunProtection: (hour.uvIndex ?? 0) >= 6
        )
    }

    private static func layer(for temperature: Double) -> ClothingLayer {
        switch temperature {
        case ..<0: .heavyDownJacket
        case 0..<5: .downJacket
        case 5..<8: .lightDownJacket
        case 8..<12: .warmCoat
        case 12..<15: .lightJacket
        case 15..<18: .sweater
        case 18..<22: .longSleeves
        case 22..<26: .shortOrLightSleeves
        default: .shortSleeves
        }
    }

    private static func precipitation(for hour: WeatherHour) -> PrecipitationAdvice {
        if hour.condition == .snow { return .snow }
        if hour.condition == .rain || hour.condition == .storm
            || (hour.rainChance ?? 0) >= 55 || (hour.rainAmount ?? 0) >= 0.1 {
            return .rain
        }
        return .none
    }
}
