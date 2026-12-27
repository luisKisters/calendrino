import Foundation
import Observation
import Security

struct AISettings: Codable, Equatable, Sendable {
    var provider = AIProvider.gemini
    var keys: [String: String] = [:]
    var models: [String: String] = [:]
    var instructions = ""

    var key: String {
        get { keys[provider.rawValue] ?? "" }
        set { keys[provider.rawValue] = newValue }
    }

    var model: String {
        get { models[provider.rawValue] ?? "" }
        set { models[provider.rawValue] = newValue }
    }

    var activeKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    var activeModel: String {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? provider.defaultModel : model
    }

    var hasKey: Bool { !activeKey.isEmpty }
}

@MainActor @Observable
final class SettingsStore {
    var value: AISettings {
        didSet { if value != oldValue { Keychain.save(value) } }
    }

    init() { value = Keychain.load() ?? AISettings() }

    /// The share extension can outlive a change made in the app.
    func reload() { value = Keychain.load() ?? AISettings() }
}

/// All settings are one Keychain item, so the key never touches a file. The app and its share
/// extension have the same first Keychain group, which the system uses by default.
enum Keychain {
    private static var query: [CFString: Any] { [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.luisKisters.Calendrino",
        kSecAttrAccount: "settings",
    ] }

    static func load() -> AISettings? {
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AISettings.self, from: data)
    }

    @discardableResult
    static func save(_ settings: AISettings) -> Bool {
        guard let data = try? JSONEncoder().encode(settings) else { return false }
        let values: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
