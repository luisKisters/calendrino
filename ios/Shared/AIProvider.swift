import Foundation

enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini, anthropic, openai, openrouter, deepseek

    var id: Self { self }

    var name: String {
        switch self {
        case .gemini: "Gemini"
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .openrouter: "OpenRouter"
        case .deepseek: "DeepSeek"
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini: "gemini-3.1-pro-preview"
        case .anthropic: "claude-haiku-4-5"
        case .openai: "gpt-5.4-mini"
        case .openrouter: "moonshotai/kimi-k2.6"
        case .deepseek: "deepseek-flash"
        }
    }

    var keyPage: URL {
        switch self {
        case .gemini: URL(string: "https://aistudio.google.com/apikey")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        case .openai: URL(string: "https://platform.openai.com/api-keys")!
        case .openrouter: URL(string: "https://openrouter.ai/keys")!
        case .deepseek: URL(string: "https://platform.deepseek.com/api_keys")!
        }
    }

    /// DeepSeek accepts images but no PDF files, so a PDF is converted first.
    var readsPDF: Bool { self != .deepseek }
}
