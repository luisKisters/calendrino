import EventKit
import SwiftUI

/// One event opens directly in the editor. Several events open as a list.
struct ReviewView: View {
    let events: [EventDraft]
    let done: (_ added: Int) -> Void

    var body: some View {
        if events.count == 1 {
            EventEditor(draft: events[0]) { done($0 ? 1 : 0) }
                .ignoresSafeArea()
                .interactiveDismissDisabled()
        } else {
            EventList(events: events, done: done)
                .interactiveDismissDisabled()
        }
    }
}

private struct EventList: View {
    @State var events: [EventDraft]
    let done: (_ added: Int) -> Void

    @State private var added: Set<EventDraft.ID> = []
    @State private var editing: EventDraft?
    @State private var problem: Problem?
    @Environment(\.openURL) private var openURL

    private enum Problem { case noAccess, notSaved }

    var body: some View {
        NavigationStack {
            List {
                ForEach(events) { event in
                    row(event).deleteDisabled(added.contains(event.id))
                }
                .onDelete { events.remove(atOffsets: $0) }
            }
            .navigationTitle("\(events.count) Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { done(added.count) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add All") { Task { await addAll() } }
                        .buttonStyle(.glassProminent)
                        .disabled(events.isEmpty)
                }
            }
        }
        .sheet(item: $editing) { event in
            EventEditor(draft: event) { saved in
                editing = nil
                if saved { markAdded([event]) }
            }
            .ignoresSafeArea()
            .interactiveDismissDisabled()
        }
        .alert("No Calendar Access", isPresented: showing(.noAccess)) {
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow Calendrino to add events, or tap each event to add it.")
        }
        .alert("Events Not Added", isPresented: showing(.notSaved)) {
            Button("OK", role: .cancel) {}
        }
    }

    private func row(_ event: EventDraft) -> some View {
        let isAdded = added.contains(event.id)
        return Button { editing = event } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).foregroundStyle(isAdded ? .secondary : .primary)
                    Text(event.when).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if isAdded {
                    Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("Added")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
    }

    private func addAll() async {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { return problem = .noAccess }
        let open = events.filter { !added.contains($0.id) }
        do {
            for draft in open {
                let event = draft.makeEvent(in: store)
                event.calendar = store.defaultCalendarForNewEvents
                try store.save(event, span: .thisEvent, commit: false)
            }
            // All or nothing, so a failure never leaves half a schedule.
            try store.commit()
            markAdded(open)
        } catch {
            store.reset()
            problem = .notSaved
        }
    }

    private func markAdded(_ drafts: [EventDraft]) {
        added.formUnion(drafts.map(\.id))
        if events.allSatisfy({ added.contains($0.id) }) { done(added.count) }
    }

    private func showing(_ kind: Problem) -> Binding<Bool> {
        Binding { problem == kind } set: { if !$0 { problem = nil } }
    }
}
