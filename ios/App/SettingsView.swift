import SwiftUI

struct SettingsView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        let provider = store.value.provider
        NavigationStack {
            Form {
                Section {
                    Picker("Provider", selection: $store.value.provider) {
                        ForEach(AIProvider.allCases) { Text($0.name).tag($0) }
                    }
                    SecureField("API Key", text: $store.value.key)
                        .textContentType(.password)
                    Link("Get a Key", destination: provider.keyPage)
                } footer: {
                    Text("Your key stays in the Keychain. Your photos and files go only to \(provider.name).")
                }
                Section("Model") {
                    TextField("Model", text: $store.value.model, prompt: Text(verbatim: provider.defaultModel))
                }
                Section("Instructions") {
                    TextField(
                        "Instructions", text: $store.value.instructions,
                        prompt: Text("Keep titles in German"), axis: .vertical
                    )
                }
            }
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}
