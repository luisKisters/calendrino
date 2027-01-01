import EventKitUI
import SwiftUI

/// Apple's own event editor. It needs no calendar permission, because the user saves the event.
struct EventEditor: UIViewControllerRepresentable {
    let draft: EventDraft
    let done: (_ saved: Bool) -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let editor = EKEventEditViewController()
        editor.eventStore = context.coordinator.store
        editor.event = draft.makeEvent(in: context.coordinator.store)
        editor.editViewDelegate = context.coordinator
        return editor
    }

    func updateUIViewController(_ editor: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency EKEventEditViewDelegate {
        let store = EKEventStore()
        let done: (Bool) -> Void

        init(done: @escaping (Bool) -> Void) { self.done = done }

        func eventEditViewController(
            _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
        ) {
            done(action == .saved)
        }
    }
}
