import BattleCore
import Foundation
import Synchronization
import Testing

/// The real transport and the gate before it, against answers made here. No network.
@Suite(.serialized) struct TransportTests {
    private let list = URL(string: "https://pogodives.com/meta/data/manifest.json")!
    private let dive = URL(string: "https://pogodives.com/meta/data/a.pgdx")!
    private let transport = WebTransport(stubs: [StubServer.self])

    private func answer(_ status: Int = 200, _ headers: [String: String] = [:], bytes: Int = 0) -> StubServer.Answer {
        .init(status: status, headers: headers, body: Data(repeating: 7, count: bytes))
    }

    private func problem(_ url: URL) async -> DownloadProblem? {
        do { _ = try await transport.get(url, .init()) } catch { return DownloadProblem(error) }
        return nil
    }

    @Test func passesAnAnswerOn() async throws {
        StubServer.start([list: answer(200, ["ETag": "x", "Last-Modified": "then"], bytes: 1000)])
        let got = try await transport.get(list, .init(etag: "old"))
        #expect(got.status == 200 && got.data == Data(repeating: 7, count: 1000))
        #expect(got.validators == .init(etag: "x", lastModified: "then"))
        #expect(StubServer.asked.first?.value(forHTTPHeaderField: "If-None-Match") == "old")
    }

    @Test func anAnswerCanBeOnlySoLarge() async {
        StubServer.start([list: answer(bytes: 8_000_000), dive: answer(bytes: 2_000_000)])
        #expect(await problem(list) == nil)
        #expect(await problem(dive) == nil)
        // Whether the server says how much there is or not.
        for headers in [[:], ["Content-Length": "8000001"]] {
            StubServer.start([list: answer(200, headers, bytes: 8_000_001), dive: answer(200, headers, bytes: 2_000_001)])
            #expect(await problem(list) == .unreadable)
            #expect(await problem(dive) == .unreadable)
        }
    }

    @Test func isNotSentToAnotherServer() async throws {
        let moved = URL(string: "https://pogodives.com/other.json")!
        StubServer.start([list: answer(302, ["Location": moved.absoluteString]), moved: answer(bytes: 5)])
        #expect(try await transport.get(list, .init()).data.count == 5)

        for place in ["https://example.com/a.json", "http://pogodives.com/other.json"] {
            StubServer.start([list: answer(302, ["Location": place]), URL(string: place)!: answer(bytes: 5)])
            let got = try await transport.get(list, .init())
            #expect(got.status == 302 && got.data.isEmpty)
            #expect(StubServer.asked.map(\.url) == [list])
        }
    }

    /// "Offline only stops every download", also one that is under way.
    @Test func closingTheGateStopsWhatIsRunning() async throws {
        let server = SlowServer()
        let gate = Gate(server)
        gate.setOpen(true)
        let running = Task { try await gate.get(list, .init()) }
        while !server.isBusy { try await Task.sleep(for: .milliseconds(5)) }
        gate.setOpen(false)
        gate.setOpen(true)  // too late for that one
        await #expect(throws: DownloadProblem.offlineOnly) { try await running.value }
        #expect(server.wasCancelled)
    }
}

/// Answers after an hour, unless it is cancelled.
private final class SlowServer: Transport {
    private let state = Mutex((isBusy: false, wasCancelled: false))
    var isBusy: Bool { state.withLock { $0.isBusy } }
    var wasCancelled: Bool { state.withLock { $0.wasCancelled } }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        state.withLock { $0.isBusy = true }
        do { try await Task.sleep(for: .seconds(3600)) } catch {
            state.withLock { $0.wasCancelled = true }
            throw URLError(.cancelled)
        }
        return DownloadResponse(status: 200)
    }
}

/// Stands in for the servers under a `URLSession`.
private final class StubServer: URLProtocol, @unchecked Sendable {
    struct Answer {
        let status: Int
        let headers: [String: String]
        let body: Data
    }
    private static let state = Mutex<(answers: [URL: Answer], asked: [URLRequest])>(([:], []))
    static var asked: [URLRequest] { state.withLock { $0.asked } }
    static func start(_ answers: [URL: Answer]) { state.withLock { $0 = (answers, []) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let answer = Self.state.withLock {
            $0.asked.append(request)
            return $0.answers[request.url!]
        }
        guard let client, let answer else { return client!.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)) }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
        if let place = answer.headers["Location"].flatMap(URL.init) {
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: place), redirectResponse: response)
        }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: answer.body)
        client.urlProtocolDidFinishLoading(self)
    }
}
