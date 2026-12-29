import BattleCore
import Foundation
import Testing

@Suite struct CachedDownloadTests {
    private struct Case: Decodable {
        struct Tags: Decodable {
            let etag, last_modified: String?
            var validators: CacheValidators { .init(etag: etag, lastModified: last_modified) }
        }
        struct Answer: Decodable { let status: Int; let body: String; let etag, last_modified: String? }
        struct After: Decodable { let text: String; let age: Double; let tags: Tags }
        let name: String
        let age: Double?
        let content: String?
        let tags: Tags
        let answers: [Answer]
        let save_fails: Bool
        let served: String?
        let requests: [[String?]]
        let after: After?
    }

    private final class MemoryCache: DownloadCache {
        var file: CachedFile?
        let saveFails: Bool
        init(_ file: CachedFile?, saveFails: Bool) { (self.file, self.saveFails) = (file, saveFails) }
        func read() -> CachedFile? { file }
        func write(_ file: CachedFile) throws {
            if saveFails { throw CocoaError(.fileWriteOutOfSpace) }
            self.file = file
        }
        func remove() { file = nil }
    }

    private static let now = Date(timeIntervalSince1970: 1_000_000_000)
    private static let isJSON: @Sendable (Data) -> Bool = { (try? JSONSerialization.jsonObject(with: $0)) != nil }

    @Test func scenarios() async throws {
        struct Golden: Decodable { let time_to_live: Double; let cases: [Case] }
        let expected: Golden = try golden("quiz_cache")
        #expect(CachedDownload.timeToLive == expected.time_to_live)
        #expect(expected.cases.count == 49)
        for c in expected.cases {
            let label: Comment = "\(c.name) \(c.tags)"
            let cache = MemoryCache(c.content.map {
                CachedFile(data: Data($0.utf8), checkedAt: Self.now - (c.age ?? 0), validators: c.tags.validators)
            }, saveFails: c.save_fails)
            var requests: [CacheValidators] = []
            var answers = c.answers
            // The server only says "not modified" to someone who has a version.
            if c.name == "corrupt and stale, 304 then 200" { answers.removeFirst() }
            let served = await loadDownload(cache: cache, now: { Self.now }, isReadable: Self.isJSON) { validators in
                requests.append(validators)
                guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
                let answer = answers.removeFirst()
                return DownloadResponse(status: answer.status, data: Data(answer.body.utf8),
                                        validators: .init(etag: answer.etag, lastModified: answer.last_modified))
            }

            // Different on purpose: an unreadable copy is dropped before asking, so the request is never
            // conditional, and a file that cannot be saved is still served.
            let isCorrupt = c.content.map { !Self.isJSON(Data($0.utf8)) } ?? false
            #expect(requests == (isCorrupt ? [.init()] : c.requests.map { .init(etag: $0[0], lastModified: $0[1]) }),
                    label)
            #expect(served.map { String(decoding: $0.data, as: UTF8.self) }
                        == (c.save_fails ? c.answers[0].body : c.served), label)
            if isCorrupt, c.served == nil {
                #expect(cache.file == nil, label)
            } else {
                #expect(cache.file == c.after.map {
                    CachedFile(data: Data($0.text.utf8), checkedAt: Self.now - $0.age, validators: $0.tags.validators)
                }, label)
            }
        }
    }

    @Test func outdatedOnlyWhenTheServerCouldNotBeAsked() {
        let old = CachedFile(data: Data("[1]".utf8), checkedAt: Self.now - CachedDownload.timeToLive)
        func state(after response: DownloadResponse?) -> CachedDownload.State {
            var download = CachedDownload(cached: old, now: Self.now, isReadable: Self.isJSON)
            download.receive(response, now: Self.now)
            return download.state
        }
        #expect(state(after: nil) == .loaded(isOutdated: true))
        #expect(state(after: .init(status: 503)) == .loaded(isOutdated: true))
        #expect(state(after: .init(status: 304)) == .loaded(isOutdated: false))
        #expect(state(after: .init(status: 200, data: Data("[2]".utf8))) == .loaded(isOutdated: false))
    }

    /// Python asks again for ever, until the stack runs out.
    @Test func notModifiedWithoutACopy() {
        var download = CachedDownload(cached: nil, now: Self.now, isReadable: Self.isJSON)
        download.receive(.init(status: 304), now: Self.now)
        #expect(download.state == .unavailable)
    }

    @Test func answersAreOnlyTakenWhenAskedFor() {
        let fresh = CachedFile(data: Data("[1]".utf8), checkedAt: Self.now)
        var download = CachedDownload(cached: fresh, now: Self.now, isReadable: Self.isJSON)
        download.receive(.init(status: 200, data: Data("[2]".utf8)), now: Self.now)
        #expect(download.file == fresh)
    }
}
