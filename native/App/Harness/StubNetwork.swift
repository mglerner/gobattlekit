#if DEBUG
import BattleCore
import Foundation
import Synchronization

/// Stands in for the network under a fixture: `-network NAME`. Nothing it does leaves the phone.
enum StubNetwork: String {
    /// Everything was checked just now, and the servers have nothing newer. What a fixture gets if it does not say.
    case ok
    /// Nothing was ever downloaded, and there is no connection.
    case offline
    /// Checked three days ago, and there is no connection now.
    case stale
    /// The servers answer, without the files.
    case notFound
    /// PvPoke has a gamemaster of 27 December, with other stats for Medicham.
    case newer
    /// PvPoke has one of 27 December in which only Pidgey is different, which no simulation in the app has.
    case newerElsewhere
    /// The servers never answer.
    case updating
    /// There is no connection until the app has asked for its four files once.
    case returning

    static let now = Date(timeIntervalSince1970: 1_798_500_000)  // as in `Fixture`

    func environment(_ name: String) -> DownloadEnvironment {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fixture-\(name)-downloads")
        return DownloadEnvironment(folder: { folder }, transport: StubTransport(kind: self), now: { Self.now }) { folder in
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            if name == Fixture.box.rawValue {
                RecentSearches(folder: folder).save(["medicham", "shadow swampert", "7/15/13"])
            }
            let age: TimeInterval
            switch self {
            case .ok: age = 0
            case .stale, .updating: age = 3 * 24 * 60 * 60
            case .offline, .notFound, .newer, .newerElsewhere, .returning: return
            }
            let header = FileCache.Header(checkedAt: Self.now - age, validators: .init(etag: "stub"),
                                          stamp: GamemasterStamp(timestamp: "2026-12-13 21:54:36", hash: "stub"))
            for file in PvPokeFile.allCases {
                try FileCache(url: folder.appending(path: file.name + ".download")).write(header, Self.bundled(file))
            }
        }
    }

    static func bundled(_ file: PvPokeFile) throws -> Data {
        try Data(contentsOf: Bundle.main.url(forResource: file.name, withExtension: "json")!)
    }
}

private final class StubTransport: Transport {
    let kind: StubNetwork
    private let requests = Mutex(0)

    init(kind: StubNetwork) { self.kind = kind }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        switch kind {
        case .offline, .stale: throw URLError(.notConnectedToInternet)
        case .notFound: return DownloadResponse(status: 404)
        case .updating:
            try await Task.sleep(for: .seconds(3600))
            throw URLError(.timedOut)
        case .returning where requests.withLock({ $0 += 1; return $0 }) <= PvPokeFile.allCases.count:
            throw URLError(.notConnectedToInternet)
        case .ok, .newer, .newerElsewhere, .returning:
            if validators.etag != nil { return DownloadResponse(status: 304, validators: validators) }
            guard let file = PvPokeFile.allCases.first(where: { $0.url == url }) else {
                // A list of dives with nothing in it.
                return DownloadResponse(status: 200, data: Data(#"{"format":"pgdx-manifest","version":2,"files":[]}"#.utf8))
            }
            var data = try StubNetwork.bundled(file)
            if kind == .newer || kind == .newerElsewhere, file == .gamemaster {
                let (id, attack, new) = kind == .newer ? ("medicham", 121, 124) : ("pidgey", 85, 86)
                var text = String(decoding: data, as: UTF8.self).replacing("2026-12-13 21:54:36", with: "2026-12-27 10:00:00")
                let entry = text.range(of: #""speciesId":"\#(id)""#)!
                let stat = text.range(of: #""atk":\#(attack),"#, range: entry.upperBound..<text.endIndex)!
                text.replaceSubrange(stat, with: #""atk":\#(new),"#)
                data = Data(text.utf8)
            }
            return DownloadResponse(status: 200, data: data, validators: .init(etag: "stub"))
        }
    }
}
#endif
