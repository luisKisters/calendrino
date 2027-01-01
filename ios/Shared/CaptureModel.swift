import Observation
import UIKit

/// The path from a capture to its events.
@MainActor @Observable
final class CaptureModel {
    enum Phase: Equatable {
        case idle
        case reading
        case failed(ExtractionError)
        case added(count: Int)
    }

    private(set) var phase = Phase.idle
    private(set) var preview: UIImage?
    /// The settings of the last attempt. An error names their provider, not a newer choice.
    private(set) var attempted: AISettings?
    var found: FoundEvents?

    private var capture: Capture?
    private var task: Task<Void, Never>?
    private let extractor: Extractor

    init(extractor: Extractor = Extractor()) { self.extractor = extractor }

    func read(settings: AISettings, load: @escaping @Sendable () async throws -> Capture) {
        capture = nil
        preview = nil
        start(settings: settings, load: load)
    }

    func retry(settings: AISettings) {
        guard let capture else { return phase = .idle }
        start(settings: settings) { capture }
    }

    var canRetry: Bool { capture != nil }

    func cancel() {
        task?.cancel()
        phase = .idle
    }

    func finish(added count: Int) {
        phase = count > 0 ? .added(count: count) : .idle
    }

    private func start(settings: AISettings, load: @escaping @Sendable () async throws -> Capture) {
        task?.cancel()
        phase = .reading
        attempted = settings
        task = Task {
            do {
                let capture: Capture
                do { capture = try await load() } catch {
                    // For example a photo that iCloud did not deliver. This is not the provider's fault.
                    throw error as? ExtractionError ?? .unreadable
                }
                try Task.checkCancellation()
                self.capture = capture
                if preview == nil { preview = capture.preview }
                let events = try await extractor.events(in: capture, settings: settings)
                try Task.checkCancellation()
                found = FoundEvents(events: events)
            } catch {
                // A cancelled task must not replace the state of the next one.
                if !Task.isCancelled { phase = .failed(ExtractionError(error)) }
            }
        }
    }
}

struct FoundEvents: Identifiable {
    let id = UUID()
    let events: [EventDraft]
}
