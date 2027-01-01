import EventKit

/// An event with real dates, ready for the calendar.
struct EventDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let timeZone: TimeZone?
    let location: String?
    let notes: String?
    /// The zone in which `start` and `end` of an all-day event are midnight.
    private let dayZone: TimeZone

    init?(_ event: ExtractedEvent, deviceTimeZone: TimeZone = .current) {
        let isAllDay = event.allDay ?? !event.start.contains("T")
        // An all-day event has no time zone. It stays on its day everywhere.
        let zone = isAllDay ? nil : event.timezone.flatMap(TimeZone.init(identifier:))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? deviceTimeZone

        guard var start = Self.date(event.start, in: calendar) else { return nil }
        var end = event.end.flatMap { Self.date($0, in: calendar) }
        if isAllDay {
            start = calendar.startOfDay(for: start)
            end = end.map(calendar.startOfDay)
            self.end = max(end ?? start, start)
        } else if let end, end > start {
            self.end = end
        } else {
            self.end = start.addingTimeInterval(3600)
        }
        self.title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.start = start
        self.isAllDay = isAllDay
        self.timeZone = zone
        self.dayZone = calendar.timeZone
        self.location = event.location
        self.notes = event.description
    }

    /// Parses local wall-clock time: `2026-06-12`, `2026-06-12T19:30` or `2026-06-12T19:30:00`.
    /// A zone suffix is ignored, because the prompt asks for local time.
    static func date(_ text: String, in calendar: Calendar) -> Date? {
        guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2})(?::(\d{2}))?.*)?/),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { return nil }
        let parts = DateComponents(
            year: year, month: month, day: day,
            hour: match.4.flatMap { Int($0) } ?? 0, minute: match.5.flatMap { Int($0) } ?? 0,
            second: match.6.flatMap { Int($0) } ?? 0
        )
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        return calendar.date(from: parts)
    }

    func makeEvent(in store: EKEventStore) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = title
        event.isAllDay = isAllDay
        event.timeZone = timeZone
        event.startDate = isAllDay ? localDay(start) : start
        event.endDate = isAllDay ? localDay(end) : end
        event.location = location
        event.notes = notes
        return event
    }

    /// Midnight of the same calendar day where the device is now. The user can travel before they save.
    private func localDay(_ date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dayZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        calendar.timeZone = .current
        return calendar.date(from: day) ?? date
    }

    var when: String {
        let zone = isAllDay ? dayZone : timeZone ?? .current
        if isAllDay {
            let day = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone)
            let last = end.formatted(day)
            return start == end ? last : start.formatted(day) + " – " + last
        }
        return (start..<end).formatted(Date.IntervalFormatStyle(date: .abbreviated, time: .shortened, timeZone: zone))
    }
}
