import Foundation
import Testing
@testable import Calendrino

/// `web-requests.json` holds the requests that `src/lib/aiCore.ts` sent to a fake `fetch`
/// (key "key", file bytes 1 2 3, today 2026-06-06). Every difference is listed in `changes`.
struct AIRequestTests {
    private static let now = try! Date("2026-06-06T10:00:00Z", strategy: .iso8601)
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    private static let bytes = Data([1, 2, 3])

    private static let system = Prompt.system(now: now, timeZone: berlin, instructions: "")

    static func request(
        _ provider: AIProvider, _ part: Capture = .image(bytes), model: String? = nil, system: String = system
    ) -> AIRequest {
        AIRequest(provider: provider, model: model ?? provider.defaultModel, key: "key", system: system, parts: [part])
    }

    private static func body(_ request: AIRequest) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: request.urlRequest().httpBody!) as? [String: Any])
    }

    /// Applies the intended differences to a body from the web app.
    private static func changes(_ provider: AIProvider, _ web: [String: Any]) -> [String: Any] {
        var body = web
        func schema(_ value: Any?) -> [String: Any] {
            var schema = value as! [String: Any]
            // Neither key changes what the model returns.
            schema["$schema"] = nil
            var properties = schema["properties"] as! [String: Any]
            var events = properties["events"] as! [String: Any]
            var items = events["items"] as! [String: Any]
            var fields = items["properties"] as! [String: Any]
            fields["confidence"] = ["type": "number", "description": "0..1 confidence this is a real event"]
            items["properties"] = fields
            events["items"] = items
            properties["events"] = events
            schema["properties"] = properties
            return schema
        }
        let named: () -> [String: Any] = {
            let data = ExtractedEvent.schema(.jsonSchema).data
            return ["name": "response", "strict": true, "schema": try! JSONSerialization.jsonObject(with: data)]
        }
        switch provider {
        case .gemini: break
        case .anthropic:
            // Newer Claude models reject a temperature, and some cannot return 64000 tokens.
            body["temperature"] = nil
            body["max_tokens"] = 32000
            var config = body["output_config"] as! [String: Any]
            var format = config["format"] as! [String: Any]
            format["schema"] = schema(format["schema"])
            config["format"] = format
            body["output_config"] = config
        case .openai:
            // gpt-5.4 rejects the effort "minimal". Its default is "none".
            body["reasoning"] = nil
            var text = body["text"] as! [String: Any]
            var format = text["format"] as! [String: Any]
            format["schema"] = schema(format["schema"])
            text["format"] = format
            body["text"] = text
        case .openrouter:
            // The web app sends no schema and pins an upstream that no longer serves Kimi.
            body["response_format"] = ["type": "json_schema", "json_schema": named()]
            body["provider"] = ["require_parameters": true]
            body["reasoning"] = ["enabled": false]
        case .deepseek:
            // The web app sends no schema, and DeepSeek renamed the model.
            body["model"] = "deepseek-flash"
            var messages = body["messages"] as! [[String: Any]]
            let system = messages[0]["content"] as! String
            messages[0]["content"] = system + "\n\nAnswer with JSON that matches this schema:\n"
                + ExtractedEvent.schema(.jsonSchema).text
            body["messages"] = messages
        }
        return body
    }

    @Test(arguments: [
        ("gemini image/png", AIProvider.gemini, Capture.image(bytes)),
        ("gemini application/pdf", .gemini, .pdf(bytes)),
        ("anthropic image/png", .anthropic, .image(bytes)),
        ("anthropic application/pdf", .anthropic, .pdf(bytes)),
        ("openai image/png", .openai, .image(bytes)),
        ("openai application/pdf", .openai, .pdf(bytes)),
        ("openrouter image/png", .openrouter, .image(bytes)),
        ("openrouter application/pdf", .openrouter, .pdf(bytes)),
        ("deepseek text/plain", .deepseek, .text("Montag 8:00 Probe")),
    ])
    func matchesWebApp(name: String, provider: AIProvider, part: Capture) throws {
        let file = try #require(Bundle(for: Token.self).url(forResource: "web-requests", withExtension: "json"))
        // The app always sends JPEG.
        let json = try String(contentsOf: file, encoding: .utf8).replacing("image/png", with: "image/jpeg")
        let all = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: Any]])
        let web = try #require(all[name.replacing("image/png", with: "image/jpeg")])
        let request = Self.request(provider, part)

        #expect(request.urlRequest().url?.absoluteString == web["url"] as? String)
        let expected = Self.changes(provider, web["body"] as! [String: Any])
        #expect(try Self.body(request) as NSDictionary == expected as NSDictionary)
    }

    @Test func sendsTheKeyInTheRightHeader() {
        func header(_ provider: AIProvider, _ name: String) -> String? {
            Self.request(provider).urlRequest().value(forHTTPHeaderField: name)
        }
        #expect(header(.gemini, "x-goog-api-key") == "key")
        #expect(header(.anthropic, "x-api-key") == "key")
        #expect(header(.anthropic, "anthropic-version") == "2023-06-01")
        for provider in [AIProvider.openai, .openrouter, .deepseek] {
            #expect(header(provider, "Authorization") == "Bearer key")
        }
    }

    @Test func onlyTurnsReasoningOffForTheDefaultKimi() throws {
        #expect(try Self.body(Self.request(.openrouter))["reasoning"] != nil)
        #expect(try Self.body(Self.request(.openrouter, model: "openai/gpt-5.4-mini"))["reasoning"] == nil)
    }

    @Test func addsInstructionsOnlyWhenThereAreSome() {
        func system(_ instructions: String) -> String {
            Prompt.system(now: Self.now, timeZone: Self.berlin, instructions: instructions)
        }
        #expect(system("  ") == Self.system)
        #expect(system("Keep titles in German.").hasSuffix("""
            events array.

            Additional instructions from the user (follow them unless they conflict with the rules above):
            Keep titles in German.
            """))
    }

    @Test func keepsTheSchemaOrder() throws {
        let text = ExtractedEvent.schema(.gemini).text
        let start = try #require(text.range(of: "\"start\":"))
        let end = try #require(text.range(of: "\"end\":"))
        #expect(start.lowerBound < end.lowerBound)
    }

    @Test(arguments: [
        (AIProvider.gemini, #"{"candidates":[{"content":{"parts":[{"text":"hm","thought":true},{"text":"{}"}]}}]}"#),
        (.anthropic, #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"{}"}]}"#),
        (.openai, #"{"output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"{}"}]}]}"#),
        (.openrouter, #"{"choices":[{"message":{"content":"{}"}}]}"#),
        (.deepseek, #"{"choices":[{"message":{"content":"{}"}}]}"#),
    ])
    func readsTheAnswer(provider: AIProvider, json: String) throws {
        #expect(try Self.request(provider).answer(from: Data(json.utf8)) == "{}")
        #expect(throws: ExtractionError.badAnswer) {
            try Self.request(provider).answer(from: Data("{}".utf8))
        }
    }
}

final class Token {}
