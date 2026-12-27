import Foundation
import PDFKit
import Testing
@testable import Calendrino

struct ExtractorTests {
    private var settings: AISettings {
        var settings = AISettings()
        settings.provider = .openrouter
        settings.key = " key\n"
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

    @Test func reportsNoEvents() async throws {
        let body = try answer("")
        await #expect(throws: ExtractionError.noEvents) {
            try await extractor(body).events(in: .text("x"), settings: settings)
        }
    }

    @Test(arguments: [
        (401, "{}", ExtractionError.wrongKey),
        (400, #"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#, .wrongKey),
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

    @Test func trimsTheKeyAndUsesTheDefaultModel() {
        #expect(settings.activeKey == "key")
        #expect(settings.activeModel == "moonshotai/kimi-k2.6")
        var custom = settings
        custom.model = " other "
        #expect(custom.activeModel == "other")
        custom.provider = .gemini
        #expect(!custom.hasKey)
        #expect(custom.activeModel == "gemini-3.1-pro-preview")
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

    @Test func sendsPDFsUnchangedExceptToDeepSeek() throws {
        let data = pdf { _ in ("Montag 8:00 Probe" as NSString).draw(at: CGPoint(x: 40, y: 40)) }
        let capture = try Capture.file(data)
        #expect(capture == .pdf(data))
        for provider in AIProvider.allCases where provider != .deepseek {
            #expect(try capture.parts(for: provider) == [capture])
        }
        #expect(try capture.parts(for: .deepseek) == [.text("Montag 8:00 Probe")])
    }

    @Test func sendsScannedPagesToDeepSeekAsImages() throws {
        let parts = try Capture.file(pdf { $0.fill(CGRect(x: 0, y: 0, width: 50, height: 50)) }).parts(for: .deepseek)
        #expect(parts.count == 1)
        guard case .image = parts.first else { Issue.record("not an image"); return }
    }

    @Test func rejectsFilesItCannotRead() {
        #expect(throws: ExtractionError.unreadable) { try Capture.file(Data("hello".utf8)) }
        #expect(throws: ExtractionError.unreadable) { try Capture.file(Data("%PDF broken".utf8)) }
        #expect(throws: ExtractionError.tooLarge) {
            try Capture.file(Data("%PDF".utf8) + Data(count: Capture.maxPDFBytes))
        }
    }
}
