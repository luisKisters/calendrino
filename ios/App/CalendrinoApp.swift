import SwiftUI

@main
struct CalendrinoApp: App {
    @State private var settings: SettingsStore

    init() {
        #if DEBUG
        // UI tests start without settings, or with the key and model they pass in.
        let environment = ProcessInfo.processInfo.environment
        if environment["FAKE_SERVER"] != nil, environment["KEEP_SETTINGS"] == nil {
            Keychain.delete()
            if let key = environment["FAKE_KEY"] {
                var seeded = AISettings()
                seeded.key = key
                seeded.model = environment["FAKE_MODEL"] ?? ""
                Keychain.save(seeded)
            }
        }
        #endif
        _settings = State(initialValue: SettingsStore())
    }

    var body: some Scene {
        WindowGroup {
            HomeView().environment(settings)
        }
    }
}
