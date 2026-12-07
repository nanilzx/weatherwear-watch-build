import Foundation
import Security

enum QWeatherKeychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "org.example.weatherwear",
        kSecAttrAccount as String: "qweather.forecast",
        kSecAttrSynchronizable as String: false
    ]

    static func load() throws -> QWeatherCredentials? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data,
              let saved = try? JSONDecoder().decode(QWeatherCredentials.self, from: data),
              let checked = try? QWeatherCredentials(host: saved.host, key: saved.key) else {
            throw AccessError.unavailable
        }
        return checked
    }

    static func save(_ credentials: QWeatherCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw AccessError.unavailable }

        var entry = query
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw AccessError.unavailable }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccessError.unavailable }
    }

    private enum AccessError: LocalizedError {
        case unavailable

        var errorDescription: String? { "暂时无法访问此设备的钥匙串，请解锁设备后重试。" }
    }
}
