import Foundation

enum ExtractionError: Error, Equatable {
    case noEvents
    case offline
    case wrongKey
    case unknownModel
    case limitReached
    case busy
    case tooLarge
    case unreadable
    case badAnswer
    case provider(String)

    init(status: Int, body: Data) {
        let message = Self.message(in: body)
        switch status {
        case 401, 403: self = .wrongKey
        // OpenRouter answers an unknown model with 400.
        case 400 where message.localizedCaseInsensitiveContains("valid model id"): self = .unknownModel
        case 404: self = .unknownModel
        case 402, 429: self = .limitReached
        case 413: self = .tooLarge
        case 500...: self = .busy
        default: self = .provider(message.isEmpty ? "HTTP \(status)" : message)
        }
    }

    init(_ error: Error) {
        switch error {
        case let error as ExtractionError: self = error
        case is URLError: self = .offline
        default: self = .badAnswer
        }
    }

    /// Both providers report `{"error": {"message": "..."}}`.
    private static func message(in body: Data) -> String {
        struct Envelope: Decodable {
            struct Detail: Decodable { let message: String }
            let error: Detail
        }
        return (try? JSONDecoder().decode(Envelope.self, from: body))?.error.message ?? ""
    }
}
