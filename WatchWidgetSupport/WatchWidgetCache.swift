import Foundation

enum WatchWidgetCache {
    static func write(_ snapshot: WatchWidgetSnapshot) throws -> Bool {
        guard let url = location else { throw CocoaError(.fileWriteNoPermission) }
        guard read(from: url) != snapshot else { return false }
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        return true
    }

    static var location: URL? {
        guard let identifier = Bundle.main.object(forInfoDictionaryKey: "WeatherWearSharedGroup") as? String,
              !identifier.isEmpty else { return nil }
        let identifiers = WatchWidgetSnapshot.sharedGroupIdentifiers(
            configured: identifier, bundleIdentifier: Bundle.main.bundleIdentifier
        )
        for group in identifiers {
            if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return container.appendingPathComponent("weather-wear-widget-v1.json")
            }
        }
        return nil
    }

    private static func read(from url: URL) -> WatchWidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WatchWidgetSnapshot.self, from: data)
    }
}
