import Foundation
import Testing
@testable import Calendrino

@MainActor
struct CaptureModelTests {
    private func model(_ events: String) -> CaptureModel {
        CaptureModel(extractor: Extractor(send: { request in
            let body = #"{"choices":[{"message":{"content":"{\"events\":[\#(events)]}"}}]}"#
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }))
    }

    private func settled(_ model: CaptureModel) async {
        for _ in 0..<500 where model.phase == .reading && model.found == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func opensTheReview() async {
        let model = model(#"{\"title\":\"Kickoff\",\"start\":\"2027-03-13\"}"#)
        model.read(settings: AISettings()) { .text("x") }
        await settled(model)
        #expect(model.found?.events.map(\.title) == ["Kickoff"])
        model.finish(added: 1)
        #expect(model.phase == .added(count: 1))
    }

    @Test func aFailedLoadIsNotTheProvidersFault() async {
        let model = model("")
        model.read(settings: AISettings()) { throw CocoaError(.fileReadUnknown) }
        await settled(model)
        #expect(model.phase == .failed(.unreadable))
        #expect(!model.canRetry)
    }

    @Test func anErrorKeepsItsProvider() async {
        let model = model("")
        var settings = AISettings()
        settings.provider = .anthropic
        model.read(settings: settings) { .text("x") }
        settings.provider = .openrouter
        await settled(model)
        #expect(model.attempted?.provider == .anthropic)
    }

    @Test func keepsTheCaptureForARetry() async {
        let model = model("")
        model.read(settings: AISettings()) { .text("x") }
        await settled(model)
        #expect(model.phase == .failed(.noEvents))
        #expect(model.canRetry)
    }

    @Test func cancelReturnsToTheStart() async {
        let model = model("")
        model.read(settings: AISettings()) { try await Task.sleep(for: .seconds(60)); return .text("x") }
        model.cancel()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.phase == .idle)
    }
}
