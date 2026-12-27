import Foundation
import Network

/// A local stand-in for the Gemini API. The API key in the request selects the answer.
final class FakeServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "FakeServer")

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            Self.receive(on: connection, Data())
        }
    }

    func start() -> String {
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if $0 == .ready { ready.signal() } }
        listener.start(queue: queue)
        ready.wait()
        return "http://127.0.0.1:\(listener.port!.rawValue)"
    }

    func stop() { listener.cancel() }

    private static func receive(on connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.firstRange(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).lowercased()
                let length = head.firstMatch(of: /content-length: (\d+)/).flatMap { Int($0.1) } ?? 0
                if buffer.count >= end.upperBound + length {
                    let key = head.firstMatch(of: /x-goog-api-key: (\S+)/).map { String($0.1) } ?? ""
                    return respond(on: connection, key: key)
                }
            }
            if !isComplete, error == nil { receive(on: connection, buffer) }
        }
    }

    private static func respond(on connection: NWConnection, key: String) {
        let (status, body): (Int, String) = switch key {
        case "one": (200, answer([kickoff]))
        case "many": (200, answer([kickoff, event("Dinner with Mia", "2027-03-13T19:00:00", "2027-03-13T20:30:00"),
                                   #"{"title":"Spring Fair","start":"2027-03-20","end":"2027-03-21","allDay":true}"#]))
        case "none": (200, answer([]))
        case "limit": (429, #"{"error":{"message":"Quota exceeded"}}"#)
        case "slow": (0, "")
        default: (400, #"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#)
        }
        // "slow" never answers, so the reading state stays on screen.
        guard status != 0 else { return }
        let response = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    private static let kickoff = """
        {"title":"Team Kickoff","start":"2027-03-13T14:30:00","end":"2027-03-13T15:30:00","allDay":false,\
        "location":"Berlin Office, Room 4B","description":"Quarterly planning session.","timezone":null,"confidence":0.98}
        """

    private static func event(_ title: String, _ start: String, _ end: String) -> String {
        #"{"title":"\#(title)","start":"\#(start)","end":"\#(end)","allDay":false}"#
    }

    private static func answer(_ events: [String]) -> String {
        let text = try! JSONEncoder().encode("{\"events\":[\(events.joined(separator: ","))]}")
        return #"{"candidates":[{"content":{"parts":[{"text":\#(String(decoding: text, as: UTF8.self))}]}}]}"#
    }
}
