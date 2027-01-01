import Foundation
import PDFKit
import Synchronization
import Testing
@testable import Calendrino

struct ExtractorTests {
    private var settings: AISettings {
        var settings = AISettings()
        settings.provider = .openrouter
        settings.key = " key\n"
        settings.model = " some/model "
        return settings
    }

    private func extractor(status: Int = 200, _ body: String) -> Extractor {
        Extractor(send: { request in
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        })
    }

    private func answer(_ events: String) throws -> String {
        let content = try JSONEncoder().encode("```json\n{\"events\":[\(events)]}\n```")
        return "{\"choices\":[{\"message\":{\"content\":\(String(decoding: content, as: UTF8.self))}}]}"
    }

    @Test func returnsTheEvents() async throws {
        let body = try answer(#"{"title":"Kickoff","start":"2026-03-13T14:30:00","end":null,"allDay":false}"#)
        let events = try await extractor(body).events(in: .text("x"), settings: settings)
        #expect(events.map(\.title) == ["Kickoff"])
    }

    @Test func followsTheTimeZoneOfTheDevice() async throws {
        let zones = Mutex(["Europe/Berlin", "America/New_York"])
        let body = try answer(#"{"title":"Kickoff","start":"2027-01-15T09:00:00"}"#)
        var reader = extractor(body)
        reader.timeZone = { TimeZone(identifier: zones.withLock { $0.removeFirst() })! }
        let berlin = try await reader.events(in: .text("x"), settings: settings)
        let newYork = try await reader.events(in: .text("x"), settings: settings)
        #expect(newYork[0].start.timeIntervalSince(berlin[0].start) == 6 * 3600)
    }

    @Test func reportsNoEvents() async throws {
        let body = try answer("")
        await #expect(throws: ExtractionError.noEvents) {
            try await extractor(body).events(in: .text("x"), settings: settings)
        }
    }

    @Test(arguments: [
        (401, "{}", ExtractionError.wrongKey),
        (400, #"{"error":{"message":"x/y is not a valid model ID"}}"#, .unknownModel),
        (404, "{}", .unknownModel),
        (429, "{}", .limitReached),
        (402, "{}", .limitReached),
        (529, "{}", .busy),
        (400, #"{"error":{"message":"Bad field"}}"#, .provider("Bad field")),
        (418, "teapot", .provider("HTTP 418")),
    ])
    func mapsProviderErrors(status: Int, body: String, expected: ExtractionError) async {
        await #expect(throws: expected) {
            try await extractor(status: status, body).events(in: .text("x"), settings: settings)
        }
    }

    @Test func mapsNetworkErrors() {
        #expect(ExtractionError(URLError(.notConnectedToInternet)) == .offline)
        #expect(ExtractionError(URLError(.timedOut)) == .offline)
        #expect(ExtractionError(CocoaError(.fileNoSuchFile)) == .badAnswer)
    }

    @Test func needsAKeyAndAModelForEachProvider() {
        #expect(settings.activeKey == "key")
        #expect(settings.activeModel == "some/model")
        #expect(settings.isReady)
        var other = settings
        other.provider = .anthropic
        #expect(!other.hasKey)
        other.key = "key"
        #expect(other.hasKey)
        #expect(!other.isReady)
    }

    @Test func listsOnlyUsableOpenRouterModels() async throws {
        func model(_ id: String, input: String = #""text","image""#, output: String = #""text""#,
                   parameters: String = #""structured_outputs""#) -> String {
            """
            {"id":"\(id)","name":"Name of \(id)","architecture":{"input_modalities":[\(input)],\
            "output_modalities":[\(output)]},"supported_parameters":[\(parameters)]}
            """
        }
        let all = [
            model("a/good"), model("a/good:batch"), model("a/blind", input: #""text""#),
            model("a/painter", output: #""text","image""#), model("a/loose", parameters: #""temperature""#), model("b/good"),
        ]
        let models = try await extractor(#"{"data":[\#(all.joined(separator: ","))]}"#).models(for: settings)
        #expect(models == [AIModel(id: "a/good", name: "Name of a/good"), AIModel(id: "b/good", name: "Name of b/good")])
    }

    @Test func listsOnlyUsableClaudeModels() async throws {
        var claude = settings
        claude.provider = .anthropic
        let body = """
            {"data":[
            {"id":"new","display_name":"New","capabilities":{"image_input":{"supported":true},"structured_outputs":{"supported":true}}},
            {"id":"old","display_name":"Old","capabilities":{"image_input":{"supported":true},"structured_outputs":{"supported":false}}},
            {"id":"unknown","display_name":"Unknown","capabilities":null}]}
            """
        #expect(try await extractor(body).models(for: claude).map(\.id) == ["new", "unknown"])
        await #expect(throws: ExtractionError.wrongKey) { try await extractor(status: 401, "{}").models(for: claude) }
        await #expect(throws: ExtractionError.badAnswer) { try await extractor("[]").models(for: claude) }
    }
}

struct CaptureTests {
    private func pdf(_ draw: @escaping (UIGraphicsPDFRendererContext) -> Void) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData {
            $0.beginPage()
            draw($0)
        }
    }

    @Test func scalesImagesDownToJPEG() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: format).pngData {
            $0.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        let capture = try Capture.file(png)
        let image = try #require(capture.preview)
        #expect(image.size == CGSize(width: 2400, height: 1200))
        guard case .image(let data) = capture else { Issue.record("not an image"); return }
        #expect(data.starts(with: [0xFF, 0xD8]))
    }

    @Test func keepsPDFsUnchanged() throws {
        let data = pdf { _ in ("Montag 8:00 Probe" as NSString).draw(at: CGPoint(x: 40, y: 40)) }
        #expect(try Capture.file(data) == .pdf(data))
    }

    @Test(arguments: [String.Encoding.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .windowsCP1252])
    func readsTextInAnyCommonEncoding(encoding: String.Encoding) throws {
        let text = "Frühstück, 13 March 2027"
        #expect(try Capture.text(from: #require(text.data(using: encoding))) == .text(text))
    }

    @Test func rejectsFilesItCannotRead() {
        #expect(throws: ExtractionError.unreadable) { try Capture.file(Data("hello".utf8)) }
        #expect(throws: ExtractionError.unreadable) { try Capture.file(Data("%PDF broken".utf8)) }
        #expect(throws: ExtractionError.tooLarge) {
            try Capture.file(Data("%PDF".utf8) + Data(count: Capture.maxPDFBytes))
        }
    }
}
