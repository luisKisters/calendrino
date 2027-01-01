import SwiftUI

/// The centre of the screen: what to do, what is happening, or what went wrong.
struct StatusView: View {
    let model: CaptureModel
    let settings: AISettings
    let retry: () -> Void
    var openSettings: (() -> Void)?

    var body: some View {
        // Centred, but it scrolls when large text needs more room.
        GeometryReader { area in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle where !settings.hasKey:
            ContentUnavailableView(
                "Add an AI Key", systemImage: "key",
                description: Text("Calendrino reads events with your own key.")
            )
        case .idle where !settings.isReady:
            ContentUnavailableView(
                "Choose a Model", systemImage: "text.viewfinder",
                description: Text("It reads the events in your photos.")
            )
        case .idle:
            ContentUnavailableView(
                "New Event", systemImage: "calendar.badge.plus",
                description: Text("From a photo, screenshot or PDF.")
            )
        case .reading:
            VStack(spacing: 24) {
                if let preview = model.preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 16))
                        .frame(maxWidth: 220, maxHeight: 280)
                        .accessibilityHidden(true)
                }
                ProgressView("Reading…").controlSize(.large)
            }
        case .added(let count):
            ContentUnavailableView {
                Label("\(count) events added", systemImage: "checkmark.circle")
            }
        case .failed(let error):
            failure(error)
        }
    }

    private func failure(_ error: ExtractionError) -> some View {
        let attempted = model.attempted ?? settings
        let copy = error.copy(provider: attempted.provider.name, model: attempted.activeModel)
        return ContentUnavailableView {
            Label { Text(copy.title) } icon: { Image(systemName: copy.symbol) }
        } description: {
            Text(copy.detail)
        } actions: {
            if error.needsSettings, let openSettings {
                Button("Open Settings", action: openSettings)
            }
            if model.canRetry, error.canRetry {
                Button("Try Again", action: retry)
            }
        }
    }
}

extension ExtractionError {
    struct Copy {
        let title: LocalizedStringKey
        let symbol: String
        let detail: LocalizedStringKey
    }

    func copy(provider: String, model: String) -> Copy {
        switch self {
        case .noEvents:
            Copy(title: "No Event Found", symbol: "calendar", detail: "Try a sharper or closer photo.")
        case .offline:
            Copy(title: "No Connection", symbol: "wifi.slash", detail: "Check your internet connection.")
        case .wrongKey:
            Copy(title: "Key Not Accepted", symbol: "key.slash", detail: "\(provider) rejected this key.")
        case .unknownModel:
            Copy(title: "Model Not Found", symbol: "questionmark.circle", detail: "\(provider) does not offer \(model).")
        case .limitReached:
            Copy(title: "Limit Reached", symbol: "gauge.with.dots.needle.100percent",
                 detail: "Check your credit at \(provider), or try again later.")
        case .busy:
            Copy(title: "\(provider) Is Not Available", symbol: "exclamationmark.icloud", detail: "Try again in a moment.")
        case .tooLarge:
            Copy(title: "File Too Large", symbol: "doc", detail: "Choose a PDF under 14 MB.")
        case .unreadable:
            Copy(title: "File Not Readable", symbol: "doc", detail: "Choose an image or an unlocked PDF.")
        case .badAnswer:
            Copy(title: "No Usable Answer", symbol: "exclamationmark.triangle", detail: "\(provider) sent an incomplete answer.")
        case .provider(let message):
            Copy(title: "Something Went Wrong", symbol: "exclamationmark.triangle", detail: "\(message)")
        }
    }

    var needsSettings: Bool { self == .wrongKey || self == .unknownModel }

    /// The same file gives the same result for these.
    var canRetry: Bool {
        switch self {
        case .noEvents, .tooLarge, .unreadable: false
        default: true
        }
    }
}
