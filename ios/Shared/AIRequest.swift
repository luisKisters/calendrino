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
    let parts: [Capture]

    func urlRequest() -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body.data
        return request
    }

    private var url: URL {
        switch provider {
        case .gemini:
            URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
                .appending(path: "\(model):generateContent")
        case .anthropic: URL(string: "https://api.anthropic.com/v1/messages")!
        case .openai: URL(string: "https://api.openai.com/v1/responses")!
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .deepseek: URL(string: "https://api.deepseek.com/v1/chat/completions")!
        }
    }

    private var headers: [String: String] {
        switch provider {
        case .gemini: ["x-goog-api-key": key]
        case .anthropic: ["x-api-key": key, "anthropic-version": "2023-06-01"]
        case .openai, .openrouter, .deepseek: ["Authorization": "Bearer \(key)"]
        }
    }

    private var body: JSON {
        switch provider {
        case .gemini:
            [
                "generationConfig": [
                    "temperature": 0,
                    "responseMimeType": "application/json",
                    "responseSchema": ExtractedEvent.schema(.gemini),
                    "thinkingConfig": ["thinkingLevel": "low"],
                ],
                "contents": [["role": "user", "parts": content]],
                "systemInstruction": ["parts": [["text": .string(system)]]],
            ]
        case .anthropic:
            // No temperature: newer Claude models reject it.
            [
                "model": .string(model),
                "max_tokens": 32000,
                "output_config": ["format": ["type": "json_schema", "schema": ExtractedEvent.schema(.jsonSchema)]],
                "system": [["type": "text", "text": .string(system)]],
                "messages": [["role": "user", "content": content]],
            ]
        case .openai:
            [
                "model": .string(model),
                "input": [
                    ["role": "developer", "content": .string(system)],
                    ["role": "user", "content": content],
                ],
                "text": ["format": namedSchema.adding(["type": "json_schema"])],
            ]
        case .openrouter: openRouterBody
        case .deepseek:
            // DeepSeek has JSON mode but no schema option, so the schema goes into the prompt.
            [
                "model": .string(model),
                "temperature": 0,
                "response_format": ["type": "json_object"],
                "thinking": ["type": "disabled"],
                "messages": chatMessages(
                    system: system + "\n\nAnswer with JSON that matches this schema:\n"
                        + ExtractedEvent.schema(.jsonSchema).text
                ),
            ]
        }
    }

    private var openRouterBody: JSON {
        let body: JSON = [
            "model": .string(model),
            "temperature": 0,
            "response_format": ["type": "json_schema", "json_schema": namedSchema],
            // Only use upstreams that support the schema.
            "provider": ["require_parameters": true],
            "messages": chatMessages(system: system),
        ]
        // Kimi K2.6 reasons by default, which makes a simple extraction slow.
        return model == AIProvider.openrouter.defaultModel ? body.adding(["reasoning": ["enabled": false]]) : body
    }

    private var namedSchema: JSON {
        ["name": "response", "strict": true, "schema": ExtractedEvent.schema(.jsonSchema)]
    }

    private func chatMessages(system: String) -> JSON {
        [["role": "system", "content": .string(system)], ["role": "user", "content": content]]
    }

    // MARK: Content

    private var content: JSON {
        if case .text(let text) = parts.first {
            let prompt = JSON.string(Prompt.text(text))
            switch provider {
            case .gemini: return [["text": prompt]]
            case .anthropic: return [["type": "text", "text": prompt]]
            case .openai: return [["type": "input_text", "text": prompt]]
            case .openrouter, .deepseek: return prompt
            }
        }
        let prompt: JSON = switch provider {
        case .gemini: ["text": .string(Prompt.file)]
        case .openai: ["type": "input_text", "text": .string(Prompt.file)]
        case .anthropic, .openrouter, .deepseek: ["type": "text", "text": .string(Prompt.file)]
        }
        return .array([prompt] + parts.map(file))
    }

    private func file(_ part: Capture) -> JSON {
        let (bytes, type, isPDF) = switch part {
        case .image(let data): (data, "image/jpeg", false)
        case .pdf(let data): (data, "application/pdf", true)
        case .text(let text): (Data(text.utf8), "text/plain", false)
        }
        let base64 = bytes.base64EncodedString()
        let dataURL = JSON.string("data:\(type);base64,\(base64)")
        switch provider {
        case .gemini:
            return ["inlineData": ["mimeType": .string(type), "data": .string(base64)]]
        case .anthropic:
            return [
                "type": isPDF ? "document" : "image",
                "source": ["type": "base64", "media_type": .string(type), "data": .string(base64)],
            ]
        case .openai:
            return isPDF
                ? ["type": "input_file", "filename": "part-1.pdf", "file_data": dataURL]
                : ["type": "input_image", "image_url": dataURL]
        case .openrouter, .deepseek:
            return isPDF
                ? ["type": "file", "file": ["filename": "document.pdf", "file_data": dataURL]]
                : ["type": "image_url", "image_url": ["url": dataURL]]
        }
    }

    // MARK: Answer

    func answer(from data: Data) throws -> String {
        let decoder = JSONDecoder()
        let texts: [String]?
        switch provider {
        case .gemini:
            let answer = try? decoder.decode(GeminiAnswer.self, from: data)
            texts = answer?.candidates.first?.content?.parts?.filter { $0.thought != true }.compactMap(\.text)
        case .anthropic:
            texts = (try? decoder.decode(AnthropicAnswer.self, from: data))?.content.compactMap(\.text)
        case .openai:
            texts = (try? decoder.decode(OpenAIAnswer.self, from: data))?.output
                .flatMap { $0.content ?? [] }.compactMap(\.text)
        case .openrouter, .deepseek:
            texts = (try? decoder.decode(ChatAnswer.self, from: data))?.choices.first.map { [$0.message.content ?? ""] }
        }
        guard let text = texts?.joined(), !text.isEmpty else { throw ExtractionError.badAnswer }
        return text
    }
}

private struct TextPart: Decodable {
    let text: String?
    let thought: Bool?
}

private struct GeminiAnswer: Decodable {
    struct Candidate: Decodable { let content: Content? }
    struct Content: Decodable { let parts: [TextPart]? }
    let candidates: [Candidate]
}

private struct AnthropicAnswer: Decodable { let content: [TextPart] }

private struct OpenAIAnswer: Decodable {
    struct Item: Decodable { let content: [TextPart]? }
    let output: [Item]
}

private struct ChatAnswer: Decodable {
    struct Choice: Decodable { let message: Message }
    struct Message: Decodable { let content: String? }
    let choices: [Choice]
}
