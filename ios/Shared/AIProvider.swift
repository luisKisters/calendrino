import Foundation

enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case openrouter, anthropic

    var id: Self { self }

    var name: String {
        switch self {
        case .openrouter: "OpenRouter"
        case .anthropic: "Claude"
        }
    }

    var keyPage: URL {
        switch self {
        case .openrouter: URL(string: "https://openrouter.ai/keys")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        }
    }

    func headers(key: String) -> [String: String] {
        switch self {
        case .openrouter: ["Authorization": "Bearer \(key)"]
        case .anthropic: ["x-api-key": key, "anthropic-version": "2023-06-01"]
        }
    }
}
