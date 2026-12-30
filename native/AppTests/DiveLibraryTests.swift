import BattleCore
import Foundation
import Testing

/// Against files that pogodives.com published, from the package's golden files.
@Suite struct DiveLibraryTests {
    private let folder = TemporaryFolder(), clock = Clock()
    private let dives = goldens.appending(path: "dives")
    private let azumarill = DiveRequest(species: SpeciesID(rawValue: "azumarill"), league: .great)
    private let talonflame = DiveRequest(species: SpeciesID(rawValue: "talonflame_shadow"), league: .ultra)
    private let azumarillFile = "Azumarill_great.m0.core.8b5d459d.pgdx"
    private let talonflameFile = "Talonflame_ultra_shadow.m0.core.32d72147.pgdx"
    private let species: SpeciesTable

    init() throws { species = try bundledSpecies() }

    /// The site as it was when the golden files were made.
    private var site: FakeServer.Answer {
        { [dives] name, validators in
            if name == "manifest.json", validators.etag == "m" { return DownloadResponse(status: 304) }
            guard let data = try? Data(contentsOf: dives.appending(path: name)) else { return DownloadResponse(status: 404) }
            return DownloadResponse(status: 200, data: data, validators: .init(etag: name == "manifest.json" ? "m" : nil))
        }
    }

    private func library(_ server: any Transport, bundle: URL? = nil, capacity: Int = 30_000_000) -> DiveLibrary {
        DiveLibrary(folder: folder.url, bundle: bundle, transport: server, now: { [clock] in clock.now }, capacity: capacity)
    }

    private func isCached(_ availability: DiveAvailability) -> Bool { if case .cached = availability { true } else { false } }
    private func problem(_ availability: DiveAvailability) -> DownloadProblem? {
        if case .unavailable(let problem) = availability { problem } else { nil }
    }

    @Test func downloadsOnceAndThenWorksOffline() async throws {
        let server = FakeServer(site)
        let library = library(server)
        let first = await library.dive(azumarill, in: species)
        #expect(isCached(first) && first.core?.species == "Azumarill" && first.core?.league == .great)
        #expect(server.asked == ["manifest.json", azumarillFile])

        server.answer { _, _ in throw URLError(.notConnectedToInternet) }
        #expect(isCached(await library.dive(azumarill, in: species)) && server.asked.isEmpty)
        // Also after a restart, two days later, when the list is due for a check.
        clock.advance(hours: 48)
        let later = self.library(server)
        #expect(isCached(await later.dive(azumarill, in: species)))
        #expect(problem(await later.dive(talonflame, in: species)) == .noConnection)
    }

    @Test func bestBuddyFileAndItsStandIn() async throws {
        var request = azumarill
        request.levelCap = .bestBuddy
        #expect(await library(FakeServer(site)).dive(request, in: species).core?.levelCap == .bestBuddy)
    }

    @Test func saysWhatIsNotThere() async {
        let request = DiveRequest(species: SpeciesID(rawValue: "azumarill"), league: .master)
        let none = await library(FakeServer(site)).dive(request, in: species)
        if case .notPublished = none {} else { Issue.record("\(none)") }
    }

    @Test func withoutAListThereIsNoDive() async {
        let answers: [(FakeServer.Answer, DownloadProblem)] = [
            ({ _, _ in throw URLError(.notConnectedToInternet) }, .noConnection),
            ({ _, _ in DownloadResponse(status: 404) }, .serverProblem),
            ({ _, _ in DownloadResponse(status: 200, data: Data("<html>".utf8)) }, .unreadable),
        ]
        for (answer, expected) in answers {
            #expect(problem(await library(FakeServer(answer)).dive(azumarill, in: species)) == expected)
        }
    }

    @Test func damagedFilesAreNeverUsed() async throws {
        let site = site, name = azumarillFile
        let server = FakeServer { asked, validators in
            var answer = try site(asked, validators)
            if asked == name { answer.data[answer.data.count / 2] ^= 0xFF }
            return answer
        }
        let library = library(server)
        #expect(problem(await library.dive(azumarill, in: species)) == .unreadable)
        #expect(!folder.names.contains(name))

        // One that is damaged on this phone is fetched again.
        server.answer(site)
        #expect(isCached(await library.dive(azumarill, in: species)))
        let url = folder.url.appending(path: name)
        var bytes = try Data(contentsOf: url)
        bytes[bytes.count / 2] ^= 0xFF
        try bytes.write(to: url)
        #expect(isCached(await library.dive(azumarill, in: species)))
        #expect(server.asked.filter { $0 == name }.count == 2)
    }

    /// After a new bake the old list names files that are gone.
    @Test func aMissingFileMeansANewList() async throws {
        let site = site, name = azumarillFile, dives = dives
        let old = try String(contentsOf: dives.appending(path: "manifest.json"), encoding: .utf8).replacing(name, with: "Azumarill_great.m0.core.00000000.pgdx")
        let server = FakeServer { asked, _ in
            asked == "manifest.json" ? DownloadResponse(status: 200, data: Data(old.utf8), validators: .init(etag: "old")) : DownloadResponse(status: 404)
        }
        let library = library(server)
        #expect(problem(await library.dive(azumarill, in: species)) == .serverProblem)
        server.answer(site)
        #expect(isCached(await library.dive(azumarill, in: species)))
        #expect(server.asked == ["Azumarill_great.m0.core.00000000.pgdx", "manifest.json", name])
        #expect(server.sent.map(\.etag) == [nil, "old", nil])
        // The new list was kept with its own validators.
        server.answer(site)
        #expect(await library.refreshList() == nil)
        #expect(server.sent.map(\.etag) == ["m"])
    }

    @Test func theFilesUsedLongestAgoMakeRoom() async throws {
        // Azumarill is 68296 bytes, Talonflame 32208: both do not fit.
        let library = library(FakeServer(site), capacity: 90_000)
        _ = await library.dive(azumarill, in: species)
        clock.advance(hours: 1)
        _ = await library.dive(talonflame, in: species)
        #expect(folder.names == [talonflameFile, "manifest.download"])
        let usage = await library.usage()
        #expect(usage.files == 1 && usage.bytes == 32208)
    }

    /// With the files that ship, by the names they ship under.
    @Test func filesInTheAppNeedNoNetwork() async throws {
        let server = FakeServer { _, _ in throw URLError(.notConnectedToInternet) }
        let library = library(server, bundle: native.appending(path: "App/Resources/Dives"))
        let answer = await library.dive(azumarill, in: species)
        if case .bundled(let core) = answer { #expect(core.species == "Azumarill") } else { Issue.record("\(answer)") }
        let ultra = await library.dive(talonflame, in: species)
        if case .bundled(let core) = ultra { #expect(core.species == "Talonflame" && core.isShadow && core.league == .ultra) } else { Issue.record("\(ultra)") }
        // The app's list has nothing about it. That does not mean that nothing is published.
        #expect(problem(await library.dive(DiveRequest(species: SpeciesID(rawValue: "gyarados"), league: .ultra), in: species)) == .noConnection)
    }
}
