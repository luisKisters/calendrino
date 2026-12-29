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

    private static func request(_ provider: AIProvider, _ capture: Capture = .image(bytes), model: String = "m") -> AIRequest {
        AIRequest(provider: provider, model: model, key: "key", system: system, capture: capture)
    }

    /// Applies the intended differences to a body from the web app.
    private static func changes(_ provider: AIProvider, _ web: [String: Any]) throws -> [String: Any] {
        let schema = try JSONSerialization.jsonObject(with: ExtractedEvent.schema.data)
        var body = web
        // Many current models reject a temperature.
        body["temperature"] = nil
        switch provider {
        case .openrouter:
            // The web app sends no schema and pins an upstream that no longer serves Kimi.
            body["response_format"] = [
                "type": "json_schema", "json_schema": ["name": "response", "strict": true, "schema": schema],
            ]
            body["provider"] = ["require_parameters": true]
        case .anthropic:
            // Some models cannot return 64000 tokens.
            body["max_tokens"] = 32000
            var config = try #require(body["output_config"] as? [String: Any])
            var format = try #require(config["format"] as? [String: Any])
            #expect(try Self.simplified(format["schema"]) as NSDictionary == schema as? NSDictionary)
            format["schema"] = schema
            config["format"] = format
            body["output_config"] = config
        }
        return body
    }

    /// The web app's schema without the two parts that do not change what the model returns.
    private static func simplified(_ value: Any?) throws -> [String: Any] {
        var schema = try #require(value as? [String: Any])
        schema["$schema"] = nil
        var properties = try #require(schema["properties"] as? [String: Any])
        var events = try #require(properties["events"] as? [String: Any])
        var items = try #require(events["items"] as? [String: Any])
        var fields = try #require(items["properties"] as? [String: Any])
        fields["confidence"] = ["type": "number", "description": "0..1 confidence this is a real event"]
        items["properties"] = fields
        events["items"] = items
        properties["events"] = events
        schema["properties"] = properties
        return schema
    }

    @Test(arguments: [
        ("openrouter image/png", AIProvider.openrouter, Capture.image(bytes)),
        ("openrouter application/pdf", .openrouter, .pdf(bytes)),
        ("anthropic image/png", .anthropic, .image(bytes)),
        ("anthropic application/pdf", .anthropic, .pdf(bytes)),
    ])
    func matchesWebApp(name: String, provider: AIProvider, capture: Capture) throws {
        let file = try #require(Bundle(for: Token.self).url(forResource: "web-requests", withExtension: "json"))
        // The app always sends JPEG.
        let json = try String(contentsOf: file, encoding: .utf8).replacing("image/png", with: "image/jpeg")
        let all = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: Any]])
        let web = try #require(all[name.replacing("image/png", with: "image/jpeg")])
        let webBody = try #require(web["body"] as? [String: Any])
        let request = Self.request(provider, capture, model: try #require(webBody["model"] as? String)).urlRequest()

        #expect(request.url?.absoluteString == web["url"] as? String)
        let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody))
        #expect(try body as? NSDictionary == Self.changes(provider, webBody) as NSDictionary)
    }

    @Test func sendsTheKeyInTheRightHeader() {
        for request in [Self.request(.openrouter).urlRequest(), AIModel.request(for: .openrouter, key: "key")] {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key")
        }
        for request in [Self.request(.anthropic).urlRequest(), AIModel.request(for: .anthropic, key: "key")] {
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "key")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        }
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
        let text = ExtractedEvent.schema.text
        let start = try #require(text.range(of: "\"start\":"))
        let end = try #require(text.range(of: "\"end\":"))
        #expect(start.lowerBound < end.lowerBound)
    }

    @Test(arguments: [
        (AIProvider.anthropic, #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"{}"}]}"#),
        (.openrouter, #"{"choices":[{"message":{"content":"{}"}}]}"#),
    ])
    func readsTheAnswer(provider: AIProvider, json: String) throws {
        #expect(try Self.request(provider).answer(from: Data(json.utf8)) == "{}")
        #expect(throws: ExtractionError.badAnswer) {
            try Self.request(provider).answer(from: Data("{}".utf8))
        }
    }
}

final class Token {}
