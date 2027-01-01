import Foundation

/// One event as the model returns it. Same fields as `src/lib/schema.ts`.
struct ExtractedEvent: Decodable, Equatable, Sendable {
    let title: String
    let start: String
    var end: String?
    var allDay: Bool?
    var location: String?
    var description: String?
    var timezone: String?

    static let schema: JSON = {
        func required(_ type: JSON, _ description: JSON) -> JSON {
            ["type": type, "description": description]
        }
        func optional(_ description: JSON) -> JSON {
            ["type": ["string", "null"], "description": description]
        }
        let event: JSON = [
            "type": "object",
            "properties": [
                "title": required("string", "Concise event title"),
                "start": required("string", "ISO 8601 local start (no Z / no offset)"),
                "end": optional("ISO 8601 local end; always set for timed events, null only for all-day"),
                "allDay": required("boolean", "True for date-only events with no specific time"),
                "location": optional("Location, or null"),
                "description": optional("Extra details / notes, or null"),
                "timezone": optional("IANA timezone e.g. Europe/Berlin, or null"),
                "confidence": required("number", "0..1 confidence this is a real event"),
            ],
            "required": ["title", "start", "end", "allDay", "location", "description", "timezone", "confidence"],
            "additionalProperties": false,
        ]
        return [
            "type": "object",
            "properties": ["events": ["type": "array", "items": event]],
            "required": ["events"],
            "additionalProperties": false,
        ]
    }()

    /// Reads the model's answer. JSON mode does not stop every model from adding a code fence.
    static func list(from answer: String) throws -> [ExtractedEvent] {
        struct Payload: Decodable { let events: [ExtractedEvent] }
        guard let first = answer.firstIndex(of: "{"), let last = answer.lastIndex(of: "}"), first < last,
              let payload = try? JSONDecoder().decode(Payload.self, from: Data(answer[first...last].utf8))
        else { throw ExtractionError.badAnswer }
        return payload.events
    }
}
