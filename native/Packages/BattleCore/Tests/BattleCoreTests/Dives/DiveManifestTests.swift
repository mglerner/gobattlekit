import BattleCore
import Foundation
import Synchronization
import Testing

@Suite struct DiveManifestTests {
    private func manifest() throws -> DiveManifest { try DiveManifest(goldenData("dives/manifest")) }

    /// The files the site itself opens. It has no best buddy pages, so those are checked below.
    @Test func selectionAgreesWithTheSite() throws {
        struct Choice: Decodable { let scope, species, file: String; let shadow: Bool; let moveset: Int }
        let choices: [Choice] = try diveGolden("selection"), manifest = try manifest()
        #expect(choices.count > 15)
        #expect(Set(choices.map(\.scope)) == ["great", "ultra", "great/euic2027"])
        for want in choices {
            let scope = want.scope.split(separator: "/").map(String.init)
            let file = manifest.file(league: try #require(League(rawValue: scope[0])), cup: scope.dropFirst().first,
                                     species: want.species, isShadow: want.shadow, movesetIndex: want.moveset)
            #expect(file?.name == want.file)
        }
        #expect(manifest.unreadableEntries == 0)
        #expect(manifest.files.filter { $0.levelCap == .standard }.count == choices.count)
        #expect(manifest.stamps.map(\.engineHash) == ["3aacd3306fd3"])
        #expect(manifest.stamps.map(\.gamemasterHash) == ["03e5a8ab48f4"])
    }

    @Test func bestBuddyFiles() throws {
        let manifest = try manifest()
        func file(_ league: League, _ species: String) -> DiveFile? {
            manifest.file(league: league, species: species, isShadow: false, levelCap: .bestBuddy)
        }
        #expect(file(.great, "Azumarill")?.name == Fixture.azumarillBestBuddy)
        // Level 51 changes nothing for Hydreigon in Great, so there is only the standard file.
        let hydreigon = manifest.file(league: .great, cup: "euic2027", species: "Hydreigon", isShadow: true,
                                      movesetIndex: 1, levelCap: .bestBuddy)
        #expect(hydreigon?.name == Fixture.hydreigonCup)
        #expect(hydreigon?.levelCap == .standard)
        #expect(file(.master, "Azumarill") == nil)
        #expect(file(.great, "Nobody") == nil)
    }

    @Test func filesOfASpecies() throws {
        let manifest = try manifest(), table = try gopvpsimSpecies()
        let minior = try #require(table.id(named: "Minior (Core)"))
        let names = manifest.files(for: minior, in: table).map(\.species)
        #expect(Set(names) == ["Minior (Core)", "Minior (Core only)"])
        #expect(names.last == "Minior (Core only)")
        #expect(names.firstIndex(of: "Minior (Core only)")! > names.lastIndex(of: "Minior (Core)")!)

        let shadow = try #require(table.id(named: "Talonflame (Shadow)"))
        let files = manifest.files(for: shadow, in: table)
        #expect(!files.isEmpty)
        #expect(files.allSatisfy { $0.isShadow && $0.species == "Talonflame" })
        #expect(manifest.files(for: SpeciesID(rawValue: "medicham"), in: table).isEmpty)
    }

    /// Unknown fields and entries must not stop the app from reading the rest of a newer manifest.
    @Test func tolerance() throws {
        var json = try #require(try JSONSerialization.jsonObject(with: goldenData("dives/manifest")) as? [String: Any])
        let entries = try #require(json["files"] as? [[String: Any]])
        let good = try #require(entries.first { $0["file"] as? String == Fixture.azumarill })
        func read(_ files: [Any]) throws -> DiveManifest {
            json["files"] = files
            return try DiveManifest(JSONSerialization.data(withJSONObject: json))
        }
        func changed(_ key: String, _ value: Any) -> [String: Any] { good.merging([key: value]) { $1 } }

        json["new_field"] = [1, 2]
        #expect(try read([changed("new_field", "x")]).files.count == 1)
        let bad: [Any] = [changed("league", "little"), changed("variant", "l55"), changed("bytes", "many"),
                          changed("kind", "other"), changed("file", "../x.pgdx"), changed("file", ".x.pgdx"),
                          changed("file", "x.sh"), "text", 7]
        let manifest = try read([good] + bad)
        #expect(manifest.files.map(\.name) == [Fixture.azumarill])
        #expect(manifest.unreadableEntries == bad.count)
        #expect(try read([good, changed("kind", "scores")]).unreadableEntries == 0)

        json["version"] = 3
        #expect(throws: DiveManifestError.unsupportedVersion(3)) { try read([good]) }
        json["version"] = 2
        json["format"] = "other"
        #expect(throws: DiveManifestError.notAManifest) { try read([good]) }
        #expect(throws: DiveManifestError.notAManifest) { try DiveManifest(Data("<html>".utf8)) }
    }

    @Test func cachePlan() throws {
        let manifest = try manifest()
        let azumarill = try #require(manifest.files.first { $0.name == Fixture.azumarill })
        let minior = try #require(manifest.files.first { $0.name == Fixture.minior })
        let talonflame = try #require(manifest.files.first { $0.name == Fixture.talonflame })
        let plan = DiveCachePlan(manifest: manifest, wanted: [azumarill, minior, minior], local: [
            azumarill.name: azumarill.byteCount,
            minior.name: minior.byteCount - 1,
            talonflame.name: talonflame.byteCount,
            "Azumarill_great.m0.core.00000000.pgdx": 5,
            "manifest.json": 5, "notes.txt": 5,
        ])
        #expect(plan.fetch == [minior])
        #expect(plan.keep == [azumarill.name, talonflame.name].sorted())
        #expect(plan.evict == ["Azumarill_great.m0.core.00000000.pgdx"])
    }
}

@Suite struct DiveUpdateTests {
    /// A made-up server and disk.
    private final class World: Sendable {
        struct State {
            var server: [String: Data] = [:]
            var disk: [String: Data] = [:]
            var log: [String] = []
        }
        let state = Mutex(State())
        init(server: [String: Data]) { state.withLock { $0.server = server } }

        var log: [String] { state.withLock { $0.log } }

        func update(from manifest: DiveManifest?, local: [String: Int] = [:]) async throws -> DiveUpdate {
            try await DiveUpdate.run(
                manifest: manifest, local: local,
                wanted: { $0.files.filter { $0.species == "Azumarill" && $0.movesetIndex == 0 } },
                get: { name in
                    self.state.withLock {
                        $0.log.append("get \(name)")
                        return $0.server[name]
                    }
                },
                save: { name, data in
                    self.state.withLock {
                        $0.log.append("save \(name)")
                        $0.disk[name] = data
                    }
                })
        }
    }

    private let current = [Fixture.azumarill, Fixture.azumarillBestBuddy]
    private func world() throws -> World {
        var server = ["manifest.json": try goldenData("dives/manifest")]
        for name in current { server[name] = try diveData(name) }
        return World(server: server)
    }
    /// The manifest of an earlier bake, whose files are no longer on the server.
    private func oldManifest() throws -> DiveManifest {
        let text = String(decoding: try goldenData("dives/manifest"), as: UTF8.self)
        return try DiveManifest(Data(text.replacing(".core.8b5d459d.", with: ".core.00000000.").utf8))
    }

    @Test func firstRun() async throws {
        let world = try world()
        let update = try await world.update(from: nil)
        #expect(update.files.map(\.name) == current)
        #expect(update.evict == [])
        #expect(world.log == ["get manifest.json"] + current.flatMap { ["get \($0)", "save \($0)"] }
            + ["save manifest.json"])
        #expect(world.state.withLock { $0.disk } == world.state.withLock { $0.server })
    }

    @Test func nothingToDo() async throws {
        let world = try world(), manifest = try DiveManifest(goldenData("dives/manifest"))
        let local = Dictionary(uniqueKeysWithValues: manifest.files.map { ($0.name, $0.byteCount) })
        let update = try await world.update(from: manifest, local: local)
        #expect(update.files.map(\.name) == current)
        #expect(world.log == [])
    }

    @Test func staleManifestIsFetchedAgain() async throws {
        let world = try world(), old = try oldManifest()
        let gone = "Azumarill_great.m0.core.00000000.pgdx"
        let bestBuddy = try #require(old.files.first { $0.name == Fixture.azumarillBestBuddy })
        let update = try await world.update(from: old, local: [bestBuddy.name: bestBuddy.byteCount, gone: 3])
        #expect(world.log == ["get \(gone)", "get manifest.json", "get \(Fixture.azumarill)",
                              "save \(Fixture.azumarill)", "save manifest.json"])
        #expect(update.evict == [gone])
    }

    @Test func failures() async throws {
        let empty = World(server: [:])
        await #expect(throws: DiveUpdateError.noManifest) { try await empty.update(from: nil) }

        // Missing even from a fresh manifest: one retry at most, and no manifest is stored.
        for cached in [nil, try oldManifest()] {
            let world = try world()
            world.state.withLock { $0.server[Fixture.azumarill] = nil }
            await #expect(throws: DiveUpdateError.missingFile(Fixture.azumarill)) {
                try await world.update(from: cached)
            }
            #expect(world.log.filter { $0 == "get manifest.json" }.count == 1)
            #expect(!world.log.contains("save manifest.json"))
        }

        // The right size and header, but damaged on the way.
        let damaged = try world()
        damaged.state.withLock { $0.server[Fixture.azumarill]![60_000] ^= 1 }
        await #expect(throws: PgdxError.self) { try await damaged.update(from: nil) }
        #expect(damaged.state.withLock { $0.disk.isEmpty })
    }
}
