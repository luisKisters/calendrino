import Foundation

/// Sends a capture straight to the provider with the user's key and returns the events.
struct Extractor: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    var send: Send = Extractor.network
    var now: @Sendable () -> Date = { .now }
    var timeZone: @Sendable () -> TimeZone = { .current }

    @concurrent
    func events(in capture: Capture, settings: AISettings) async throws -> [EventDraft] {
        // One zone for the prompt and the dates, even if the device changes it in between.
        let timeZone = self.timeZone()
        let request = AIRequest(
            provider: settings.provider,
            model: settings.activeModel,
            key: settings.activeKey,
            system: Prompt.system(now: now(), timeZone: timeZone, instructions: settings.instructions),
            capture: capture
        )
        let found = try ExtractedEvent.list(from: request.answer(from: await data(for: request.urlRequest())))
        let drafts = found.compactMap { EventDraft($0, deviceTimeZone: timeZone) }
        if drafts.isEmpty { throw found.isEmpty ? ExtractionError.noEvents : .badAnswer }
        return drafts
    }

    /// The models that the provider offers right now.
    @concurrent
    func models(for settings: AISettings) async throws -> [AIModel] {
        let request = AIModel.request(for: settings.provider, key: settings.activeKey)
        return try AIModel.list(from: await data(for: request), of: settings.provider)
    }

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ExtractionError(status: status, body: data) }
        return data
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 180
        return URLSession(configuration: configuration)
    }()

    static let network: Send = { request in
        #if DEBUG
        // UI tests point the app at a fake server on this Mac. The share extension does not
        // get the environment of the test, so it reads the address from a file.
        let file = try? String(contentsOfFile: "/tmp/calendrino-fake-server", encoding: .utf8)
        if let server = ProcessInfo.processInfo.environment["FAKE_SERVER"] ?? file, let base = URL(string: server),
           let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.scheme = base.scheme
            parts.host = base.host()
            parts.port = base.port
            var request = request
            request.url = parts.url
            return try await session.data(for: request)
        }
        #endif
        return try await session.data(for: request)
    }
}
