import Foundation

/// Builds the request for each provider and reads the answer text from its response.
///
/// The bodies match what the web app sends (`Tests/Fixtures/web-requests.json`), except
/// where that request fails or has no schema today. `AIRequestTests` lists each difference.
struct AIRequest {
    let provider: AIProvider
    let model: String
    let key: String
    let system: String
    let capture: Capture

    func urlRequest() -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in provider.headers(key: key) { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body.data
        return request
    }

    private var url: URL {
        switch provider {
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .anthropic: URL(string: "https://api.anthropic.com/v1/messages")!
        }
    }

    /// No temperature and no reasoning options: many current models reject them.
    private var body: JSON {
        switch provider {
        case .openrouter:
            [
                "model": .string(model),
                "response_format": [
                    "type": "json_schema",
                    "json_schema": ["name": "response", "strict": true, "schema": ExtractedEvent.schema],
                ],
                // Only use upstreams that support the schema.
                "provider": ["require_parameters": true],
                "messages": [
                    ["role": "system", "content": .string(system)],
                    ["role": "user", "content": content],
                ],
            ]
        case .anthropic:
            [
                "model": .string(model),
                "max_tokens": 32000,
                "output_config": ["format": ["type": "json_schema", "schema": ExtractedEvent.schema]],
                "system": [["type": "text", "text": .string(system)]],
                "messages": [["role": "user", "content": content]],
            ]
        }
    }

    // MARK: Content

    private var content: JSON {
        switch capture {
        case .text(let text):
            let prompt = JSON.string(Prompt.text(text))
            return provider == .openrouter ? prompt : [["type": "text", "text": prompt]]
        case .image(let data): return file(data, type: "image/jpeg")
        case .pdf(let data): return file(data, type: "application/pdf")
        }
    }

    private func file(_ data: Data, type: String) -> JSON {
        let base64 = data.base64EncodedString()
        let isPDF = type == "application/pdf"
        let file: JSON
        switch provider {
        case .openrouter:
            let dataURL = JSON.string("data:\(type);base64,\(base64)")
            file = isPDF
                ? ["type": "file", "file": ["filename": "document.pdf", "file_data": dataURL]]
                : ["type": "image_url", "image_url": ["url": dataURL]]
        case .anthropic:
            file = [
                "type": isPDF ? "document" : "image",
                "source": ["type": "base64", "media_type": .string(type), "data": .string(base64)],
            ]
        }
        return [["type": "text", "text": .string(Prompt.file)], file]
    }

    // MARK: Answer

    func answer(from data: Data) throws -> String {
        let decoder = JSONDecoder()
        let text: String? = switch provider {
        case .openrouter:
            (try? decoder.decode(OpenRouterAnswer.self, from: data))?.choices.first?.message.content
        case .anthropic:
            (try? decoder.decode(AnthropicAnswer.self, from: data))?.content.compactMap(\.text).joined()
        }
        guard let text, !text.isEmpty else { throw ExtractionError.badAnswer }
        return text
    }
}

private struct OpenRouterAnswer: Decodable {
    struct Choice: Decodable { let message: Message }
    struct Message: Decodable { let content: String? }
    let choices: [Choice]
}

private struct AnthropicAnswer: Decodable {
    struct Part: Decodable { let text: String? }
    let content: [Part]
}
