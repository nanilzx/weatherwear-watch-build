import Foundation

enum PhoneWidgetCache {
    static var location: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WeatherWearSharedGroup") as? String,
              let id = Bundle.main.bundleIdentifier else { return nil }
        let suffix = ".phonewidget"
        let host = Bundle.main.bundleURL.pathExtension == "appex" && id.hasSuffix(suffix)
            ? String(id.dropLast(suffix.count)) : id
        let signedGroup = "group." + host
        let groups = signedGroup.hasPrefix(group + ".") ? [signedGroup, group] : [group]
        for candidate in groups {
            if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return container.appendingPathComponent("phone-widget-v1.json")
            }
        }
        return nil
    }

    static func read() -> PhoneWidgetSnapshot? {
        guard let url = location, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PhoneWidgetSnapshot.self, from: data)
    }

    static func write(_ snapshot: PhoneWidgetSnapshot) throws {
        guard let url = location else { throw CocoaError(.fileWriteNoPermission) }
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}
