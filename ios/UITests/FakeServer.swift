import Foundation
import Network

/// A local stand-in for the OpenRouter API. The API key in the request selects the answer.
/// "text" only answers with an event when the request contains the text of the web page.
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
                    if head.hasPrefix("get /api/v1/models ") { return sendModels(on: connection) }
                    if head.hasPrefix("get ") { return sendPage(on: connection) }
                    let key = head.firstMatch(of: /authorization: bearer (\S+)/).map { String($0.1) } ?? ""
                    let hasPage = buffer.firstRange(of: Data("Riverside Meadow".utf8)) != nil
                    return respond(on: connection, key: key == "text" && hasPage ? "one" : key)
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
        case "none", "text": (200, answer([]))
        case "limit": (429, #"{"error":{"message":"Quota exceeded"}}"#)
        case "slow": (0, "")
        default: (401, #"{"error":{"message":"User not found."}}"#)
        }
        // "slow" never answers, so the reading state stays on screen.
        guard status != 0 else { return }
        send(body, type: "application/json", status: status, on: connection)
    }

    /// A made-up web page for sharing from Safari.
    private static func sendPage(on connection: NWConnection) {
        let page = """
            <!doctype html><meta name="viewport" content="width=device-width"><title>Open-Air Cinema</title>
            <body style="font: 20px -apple-system; margin: 32px 24px"><h1>Open-Air Cinema</h1>
            <p>Friday, 18 June 2027, 21:30<p>Riverside Meadow
            """
        send(page, type: "text/html; charset=utf-8", status: 200, on: connection)
    }

    private static func sendModels(on connection: NWConnection) {
        func model(_ id: String, _ name: String, _ input: String) -> String {
            """
            {"id":"\(id)","name":"\(name)","architecture":{"input_modalities":[\(input)],"output_modalities":["text"]},\
            "supported_parameters":["structured_outputs"]}
            """
        }
        let models = [
            model("example/reader-large", "Example: Reader Large", #""text","image""#),
            model("example/reader-small", "Example: Reader Small", #""text","image""#),
            model("example/writer", "Example: Writer", #""text""#),
        ]
        send("{\"data\":[\(models.joined(separator: ","))]}", type: "application/json", status: 200, on: connection)
    }

    private static func send(_ body: String, type: String, status: Int, on connection: NWConnection) {
        let response = "HTTP/1.1 \(status) X\r\nContent-Type: \(type)\r\n"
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
        return #"{"choices":[{"message":{"content":\#(String(decoding: text, as: UTF8.self))}}]}"#
    }
}
