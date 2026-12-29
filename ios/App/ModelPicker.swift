import SwiftUI

/// The provider's current models. The search field also accepts a name that is not in the list.
struct ModelPicker: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var models: [AIModel] = []
    @State private var error: ExtractionError?
    @State private var isLoading = true
    @State private var attempt = 0
    @State private var search = ""

    var body: some View {
        List {
            if !typed.isEmpty, !models.contains(where: { $0.id == typed }) {
                Button("Use “\(typed)”") { choose(typed) }
            }
            ForEach(matches) { model in
                Button { choose(model.id) } label: { row(model) }
                    .accessibilityAddTraits(model.id == store.value.activeModel ? .isSelected : [])
            }
        }
        .foregroundStyle(.primary)
        .overlay { status }
        .searchable(text: $search, prompt: "Search or Enter a Name")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Model")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) { await load() }
    }

    private var typed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matches: [AIModel] {
        // Every word has to match, so "claude haiku" also finds "Claude: Haiku".
        let words = typed.split(separator: " ")
        return models.filter { model in
            words.allSatisfy { "\(model.name) \(model.id)".localizedCaseInsensitiveContains($0) }
        }
    }

    private func row(_ model: AIModel) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(verbatim: model.name)
                Text(verbatim: model.id).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if model.id == store.value.activeModel {
                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder private var status: some View {
        if isLoading {
            ProgressView().controlSize(.large)
        } else if let error, typed.isEmpty {
            let copy = error.copy(provider: store.value.provider.name, model: "")
            ContentUnavailableView {
                Label { Text(copy.title) } icon: { Image(systemName: copy.symbol) }
            } description: {
                Text(copy.detail)
            } actions: {
                Button("Try Again") { attempt += 1 }
            }
        }
    }

    private func choose(_ model: String) {
        store.value.model = model
        dismiss()
    }

    private func load() async {
        isLoading = true
        error = nil
        do { models = try await Extractor().models(for: store.value) } catch {
            if Task.isCancelled { return }
            self.error = ExtractionError(error)
        }
        isLoading = false
    }
}
