import EventKit
import Foundation
import Testing
@testable import Calendrino

struct EventDraftTests {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private func draft(
        _ start: String, _ end: String? = nil, allDay: Bool? = nil, timezone: String? = nil
    ) -> EventDraft? {
        EventDraft(
            ExtractedEvent(title: " Kickoff ", start: start, end: end, allDay: allDay, timezone: timezone),
            deviceTimeZone: berlin
        )
    }

    private func utc(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    @Test func usesTheDeviceTimeZone() throws {
        let event = try #require(draft("2026-03-13T14:30:00", "2026-03-13T15:30:00"))
        #expect(event.title == "Kickoff")
        #expect(event.start == (try utc("2026-03-13T13:30:00Z")))
        #expect(event.end == (try utc("2026-03-13T14:30:00Z")))
        #expect(event.timeZone == nil)
    }

    @Test func keepsSeconds() throws {
        let event = try #require(draft("2026-03-13T14:30:10", "2026-03-13T14:30:45"))
        #expect(event.end.timeIntervalSince(event.start) == 35)
    }

    @Test func usesTheTimeZoneOfTheSource() throws {
        let event = try #require(draft("2026-03-13T14:30", timezone: "America/New_York"))
        #expect(event.start == (try utc("2026-03-13T18:30:00Z")))
        #expect(event.timeZone?.identifier == "America/New_York")
    }

    @Test(arguments: [nil, "2026-03-13T14:00:00", "nonsense"])
    func givesATimedEventAnHourWithoutAUsableEnd(end: String?) throws {
        let event = try #require(draft("2026-03-13T14:30:00", end))
        #expect(event.end.timeIntervalSince(event.start) == 3600)
    }

    @Test func handlesAllDayEvents() throws {
        let day = try #require(draft("2026-03-13", timezone: "America/New_York"))
        #expect(day.isAllDay)
        #expect(day.start == day.end)
        #expect(day.start == (try utc("2026-03-12T23:00:00Z")))
        #expect(day.timeZone == nil)

        // The end is the last day of the event, in EventKit too.
        let trip = try #require(draft("2026-03-13", "2026-03-15", allDay: true))
        #expect(trip.end == (try utc("2026-03-14T23:00:00Z")))
    }

    /// Kiritimati and Pago Pago are 25 hours apart, so one of them differs from every test machine.
    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago"])
    func anAllDayEventKeepsItsDayInAnotherTimeZone(zone: String) throws {
        let found = ExtractedEvent(title: "Trip", start: "2026-03-13", end: "2026-03-15")
        let away = try #require(TimeZone(identifier: zone))
        let trip = try #require(EventDraft(found, deviceTimeZone: away))
        let home = try #require(EventDraft(found, deviceTimeZone: .current))
        #expect(trip.when == home.when)
        let event = trip.makeEvent(in: EKEventStore())
        #expect(event.startDate == home.start)
        #expect(event.timeZone == nil)
    }

    @Test(arguments: ["", "Friday", "2026-13-01", "2026-3-1", "13.03.2026"])
    func rejectsDatesItCannotRead(start: String) {
        #expect(draft(start) == nil)
    }

    @Test @MainActor func fillsACalendarEvent() throws {
        let draft = try #require(EventDraft(
            ExtractedEvent(
                title: "Kickoff", start: "2026-03-13T14:30:00", end: "2026-03-13T15:30:00",
                location: "Room 4B", description: "Planning"
            ),
            deviceTimeZone: berlin
        ))
        let event = draft.makeEvent(in: EKEventStore())
        #expect(event.title == "Kickoff")
        #expect(event.startDate == draft.start)
        #expect(event.endDate == draft.end)
        #expect(event.location == "Room 4B")
        #expect(event.notes == "Planning")
    }
}
