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
                    switch provider {
                    case .openrouter:
                        Text("Your key stays in the Keychain. OpenRouter passes your photos and files to the company that runs the model.")
                    case .anthropic:
                        Text("Your key stays in the Keychain. Your photos and files go only to Anthropic.")
                    }
                }
                Section {
                    NavigationLink { ModelPicker() } label: {
                        LabeledContent("Model") {
                            if store.value.activeModel.isEmpty { Text("Choose") } else { Text(verbatim: store.value.activeModel) }
                        }
                    }
                    .disabled(!store.value.hasKey)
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
