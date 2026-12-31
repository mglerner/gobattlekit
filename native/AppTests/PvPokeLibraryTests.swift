import BattleCore
import Foundation
import Testing

@Suite struct PvPokeLibraryTests {
    private let folder = TemporaryFolder(), clock = Clock()

    private func library(_ server: any Transport) -> PvPokeLibrary {
        PvPokeLibrary(folder: folder.url, transport: server, now: { [clock] in clock.now },
                      bundled: .init(data: { try resource($0) }, days: [.great: "2026-12-19"], gamemasterHash: "bundled"))
    }

    private func gamemaster(_ timestamp: String) throws -> Data {
        Data(String(decoding: try resource(.gamemaster), as: UTF8.self).replacing("2026-12-13 21:54:36", with: timestamp).utf8)
    }

    @Test func newerGamemasterReplacesTheBundledOneAndOlderDoesNot() async throws {
        let newer = try gamemaster("2026-12-27 10:00:00"), older = try gamemaster("2026-11-01 10:00:00")
        let server = FakeServer { _, _ in DownloadResponse(status: 200, data: older) }
        let library = library(server)
        #expect(try library.currentGamemaster().hash == "bundled")
        #expect(await library.refresh(.gamemaster, force: false) == nil)
        #expect(try !library.current(.gamemaster).isDownloaded)

        server.answer { _, _ in DownloadResponse(status: 200, data: newer) }
        #expect(await library.refresh(.gamemaster, force: true) == nil)
        let (copy, hash) = try library.currentGamemaster()
        #expect(copy.isDownloaded && copy.day == "2026-12-27" && copy.data == newer)
        #expect(hash == GamemasterStamp(gamemaster: newer)?.hash)
    }

    @Test func asksOnceADayWithTheValidators() async throws {
        let data = try resource(.great)
        let server = FakeServer { _, validators in
            validators.etag == "a" ? DownloadResponse(status: 304)
                : DownloadResponse(status: 200, data: data, validators: .init(etag: "a"))
        }
        let library = library(server)
        #expect(await library.refresh(.great, force: false) == nil)
        #expect(await library.refresh(.great, force: false) == nil)
        #expect(server.asked == ["rankings-1500.json"])
        clock.advance(hours: 25)
        #expect(await library.refresh(.great, force: false) == nil)
        #expect(server.sent.map(\.etag) == [nil, "a"] && library.checkedAt(.great) == clock.now)
        #expect(await library.refresh(.great, force: true) == nil)
        #expect(server.asked.count == 3)
        #expect(try library.current(.great).isDownloaded)
    }

    /// 8 pm on 30 December in New York is the next day in Greenwich.
    @Test func theDayIsWhereTheUserIs() async throws {
        let data = try resource(.great), evening = try Date("2026-12-31T01:00:00Z", strategy: .iso8601)
        var library = PvPokeLibrary(folder: folder.url, transport: FakeServer { _, _ in DownloadResponse(status: 200, data: data) }, now: { evening },
                                    bundled: .init(data: { try resource($0) }, days: [.great: "2026-12-31"], gamemasterHash: "bundled"))
        library.zone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(await library.refresh(.great, force: false) == nil)
        let copy = try library.current(.great)
        #expect(copy.day == "2026-12-30" && copy.isDownloaded)
        library.zone = .gmt
        #expect(try library.current(.great).day == "2026-12-31")
    }

    @Test func badAnswersChangeNothing() async throws {
        let good = try resource(.great)
        let server = FakeServer { _, _ in DownloadResponse(status: 200, data: good, validators: .init(etag: "a")) }
        let library = library(server)
        #expect(await library.refresh(.great, force: false) == nil)
        let before = library.checkedAt(.great)
        clock.advance(hours: 48)

        let answers: [(DownloadProblem, FakeServer.Answer)] = [
            (.noConnection, { _, _ in throw URLError(.notConnectedToInternet) }),
            (.serverProblem, { _, _ in DownloadResponse(status: 404) }),
            (.serverProblem, { _, _ in DownloadResponse(status: 503, data: good) }),
            (.unreadable, { _, _ in DownloadResponse(status: 200, data: Data("<html>Sign in to the Wi-Fi</html>".utf8)) }),
            (.unreadable, { _, _ in DownloadResponse(status: 200, data: good.prefix(good.count / 2)) }),
            (.unreadable, { _, _ in DownloadResponse(status: 200, data: Data("[]".utf8)) }),
        ]
        for (problem, answer) in answers {
            server.answer(answer)
            for force in [false, true] { #expect(await library.refresh(.great, force: force) == problem) }
            #expect(try library.current(.great).data == good)
            #expect(library.checkedAt(.great) == before && library.cache(.great).read()?.validators.etag == "a")
        }
    }

    @Test func aGamemasterWithoutSpeciesIsNotReadable() throws {
        #expect(PvPokeFile.gamemaster.isReadable(try resource(.gamemaster)))
        #expect(!PvPokeFile.gamemaster.isReadable(Data(#"{"timestamp":"2027-01-01 00:00:00","pokemon":[],"moves":[]}"#.utf8)))
    }

    @Test func offlineOnlyLetsNothingOut() async throws {
        let server = FakeServer { _, _ in DownloadResponse(status: 200) }
        let gate = Gate(server)
        let library = library(gate)
        #expect(await library.refresh(.great, force: true) == .offlineOnly)
        gate.setOpen(true)
        #expect(await library.refresh(.great, force: true) == .unreadable)
        gate.setOpen(false)
        #expect(await library.refresh(.great, force: true) == .offlineOnly)
        #expect(server.asked.count == 1)
    }

    /// The expected hash is from Python: hashlib.md5(json.dumps(gamemaster_subset(gm), sort_keys=True,
    /// separators=(',', ':')).encode()).hexdigest()[:12], with gopvpsim's scripts/sweep_cache.py.
    @Test func hashIsThatOfGopvpsim() {
        let gamemaster = #"""
        {"timestamp":"2026-12-13 21:54:36","settings":{"a":1},"pokemon":[{"speciesId":"a","dex":1,
        "speciesName":"Flab\u00e9b\u00e9 \"x\"/","released":true,"baseStats":{"hp":1.5,"atk":2.0,"def":-3},"tags":[],
        "nicknames":["n"],"family":null}],"moves":[{"name":"M\#u{2642}","archetype":"z","buffs":[0,-1],"moveId":"M",
        "abbreviation":"m","cooldown":500}]}
        """#
        #expect(GamemasterStamp(gamemaster: Data(gamemaster.utf8))
            == GamemasterStamp(timestamp: "2026-12-13 21:54:36", hash: "f5860912de33"))
    }

    @Test func theAppsFileIsTheOneTheTargetsWereMadeFrom() throws {
        struct Dates: Decodable { let gamemaster_hash: String }
        let dates = try JSONDecoder().decode(Dates.self, from: Data(contentsOf: native.appending(path: "App/Resources/data_dates.json")))
        let targets = try #require(BundledTargets(species: bundledSpecies()))
        #expect(!targets.vintages.isEmpty)
        for vintage in targets.vintages.values { #expect(vintage.gamemasterHash == dates.gamemaster_hash) }
    }

    @Test func aDamagedHeaderCostsOnlyTheHeader() throws {
        let cache = FileCache(url: folder.url.appending(path: "x"))
        try cache.write(CachedFile(data: Data("a\nb".utf8), checkedAt: clock.now, validators: .init(etag: "e")))
        #expect(cache.read() == CachedFile(data: Data("a\nb".utf8), checkedAt: clock.now, validators: .init(etag: "e")))
        try Data("{broken\na\nb".utf8).write(to: cache.url)
        #expect(cache.read() == CachedFile(data: Data("a\nb".utf8), checkedAt: .distantPast))
    }

    @Test func noticeIsWordForWord() throws {
        let notices = try String(contentsOf: native.deletingLastPathComponent().appending(path: "THIRD_PARTY_NOTICES.md"), encoding: .utf8)
        #expect(notices.contains("```\n" + Notices.pvpoke + "\n```"))
    }
}
