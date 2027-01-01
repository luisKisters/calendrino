import Foundation

/// A model that the provider offers right now. The app has no model names of its own.
struct AIModel: Identifiable, Equatable, Sendable {
    let id: String
    let name: String

    static func request(for provider: AIProvider, key: String) -> URLRequest {
        let url = switch provider {
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/models")!
        case .anthropic: URL(string: "https://api.anthropic.com/v1/models?limit=1000")!
        }
        var request = URLRequest(url: url, timeoutInterval: 30)
        for (name, value) in provider.headers(key: key) { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    /// Only the models that read images and keep to a schema, in the order of the provider.
    static func list(from data: Data, of provider: AIProvider) throws -> [AIModel] {
        let decoder = JSONDecoder()
        do {
            switch provider {
            case .openrouter:
                return try decoder.decode(Page<OpenRouterModel>.self, from: data).data
                    .filter(\.isUsable).map { AIModel(id: $0.id, name: $0.name) }
            case .anthropic:
                return try decoder.decode(Page<AnthropicModel>.self, from: data).data
                    .filter(\.isUsable).map { AIModel(id: $0.id, name: $0.display_name) }
            }
        } catch { throw ExtractionError.badAnswer }
    }
}

private struct Page<Model: Decodable>: Decodable { let data: [Model] }

private struct OpenRouterModel: Decodable {
    struct Architecture: Decodable {
        let input_modalities: [String]
        let output_modalities: [String]
    }
    let id: String
    let name: String
    let architecture: Architecture
    let supported_parameters: [String]?

    var isUsable: Bool {
        architecture.input_modalities.contains("image")
            && architecture.output_modalities == ["text"]
            && supported_parameters?.contains("structured_outputs") == true
            // Batch models answer hours later.
            && !id.hasSuffix(":batch")
    }
}

private struct AnthropicModel: Decodable {
    struct Capabilities: Decodable {
        struct Support: Decodable { let supported: Bool }
        let image_input: Support?
        let structured_outputs: Support?
    }
    let id: String
    let display_name: String
    let capabilities: Capabilities?

    /// A model without this information stays in the list.
    var isUsable: Bool {
        capabilities?.image_input?.supported != false && capabilities?.structured_outputs?.supported != false
    }
}
