import SwiftUI
import UniformTypeIdentifiers

/// "Share → Calendrino" from Photos, Files, Safari and other apps.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let view = ShareView { [weak self] in
            guard let self else { throw CancellationError() }
            return try await loadCapture()
        } close: { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func loadCapture() async throws -> Capture {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let attachments = items.flatMap { $0.attachments ?? [] }
        for type in [UTType.pdf, .image] {
            for attachment in attachments where attachment.hasItemConformingToTypeIdentifier(type.identifier) {
                return try Capture.file(try await attachment.data(for: type))
            }
        }
        for attachment in attachments where attachment.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
            if let text = await attachment.pageText(), !text.isEmpty { return .text(text) }
        }
        for attachment in attachments where attachment.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            return try Capture.text(from: try await attachment.data(for: .plainText))
        }
        throw ExtractionError.unreadable
    }
}

private extension NSItemProvider {
    /// The result of Page.js. Safari delivers it as a dictionary, not as data.
    @MainActor func pageText() async -> String? {
        await withCheckedContinuation { continuation in
            loadItem(forTypeIdentifier: UTType.propertyList.identifier) { item, _ in
                let page = (item as? [String: Any])?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any]
                continuation.resume(returning: page?["text"] as? String)
            }
        }
    }

    @MainActor func data(for type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadDataRepresentation(for: type) { data, _ in
                continuation.resume(with: data.map(Result.success) ?? .failure(ExtractionError.unreadable))
            }
        }
    }
}

private struct ShareView: View {
    let load: () async throws -> Capture
    let close: () -> Void

    @State private var settings = SettingsStore()
    @State private var model = CaptureModel()

    var body: some View {
        NavigationStack {
            StatusView(model: model, settings: settings.value) { model.retry(settings: settings.value) }
                .navigationTitle("Calendrino")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", action: close)
                    }
                }
        }
        .task {
            guard settings.value.isReady else { return }
            let capture: Result<Capture, Error>
            do { capture = .success(try await load()) } catch { capture = .failure(error) }
            model.read(settings: settings.value) { try capture.get() }
        }
        .sheet(item: $model.found) { found in
            ReviewView(events: found.events) { added in
                model.found = nil
                model.finish(added: added)
                if added == 0 { close() }
            }
        }
        .task(id: model.phase) {
            // Shows the confirmation for a moment, then returns to the other app.
            guard case .added = model.phase else { return }
            try? await Task.sleep(for: .seconds(1.2))
            close()
        }
    }
}
