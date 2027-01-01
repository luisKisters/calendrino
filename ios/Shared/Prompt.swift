import Foundation

/// The extraction prompt from `src/lib/aiCore.ts`, word for word.
enum Prompt {
    static func system(now: Date, timeZone: TimeZone, instructions: String) -> String {
        let day = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
        let weekday = Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: timeZone).weekday(.wide)
        let rules = """
            You extract calendar events from the provided image, PDF, text, or audio.
            Today is \(now.formatted(day)) (\(now.formatted(weekday))); the user's timezone is \(timeZone.identifier).
            Identify every distinct event and return it as structured data. Rules:
            - Resolve relative dates ("tomorrow", "next Friday") against today.
            - Use local wall-clock ISO 8601 WITHOUT any timezone suffix for start/end
              (e.g. 2026-06-12T19:30:00). For all-day events use a date only (2026-06-12).
            - Always give timed events a sensible end time. Use the stated end if present;
              otherwise estimate a realistic duration from the event type (meeting or
              appointment ~1h, meal ~1.5h, party or concert ~3h, flight from its route) so
              the event has a plausible length. The end MUST be after the start. Only leave
              end null for all-day events or when no reasonable duration can be inferred.
            - Set allDay=true only for date-only events with no specific time.
            - Set timezone (IANA, e.g. Europe/Berlin) ONLY if the source explicitly implies
              a specific timezone (e.g. a flight or a webinar in another city); otherwise null.
            - Never invent details. Use null for anything not clearly present.
            - confidence is your 0..1 certainty that this is a real, schedulable event.
            - If there are no events at all, return an empty events array.
            """
        let extra = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if extra.isEmpty { return rules }
        return rules + """
            \n
            Additional instructions from the user (follow them unless they conflict with the rules above):
            \(extra)
            """
    }

    static let file = "Extract all calendar events from the attached file."

    static func text(_ text: String) -> String {
        "Extract all calendar events from the following document text:\n\n" + text
    }
}
