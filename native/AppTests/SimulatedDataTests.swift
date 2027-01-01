import BattleCore
import Foundation
import Testing

/// The simulations in the app against the app's own snapshot of the game data, and against changed ones.
@Suite struct SimulatedDataTests {
    private let species: SpeciesTable
    private let builds: BundledBuilds
    private let snapshot: Data
    private let hash: String

    init() throws {
        struct Dates: Decodable { let gamemaster_hash: String }
        species = try bundledSpecies()
        builds = try #require(BundledBuilds())
        snapshot = try resource(.gamemaster)
        hash = try JSONDecoder().decode(Dates.self, from: Data(contentsOf: native.appending(path: "App/Resources/data_dates.json"))).gamemaster_hash
    }

    private func dives() throws -> [DiveCore] {
        let folder = native.appending(path: "App/Resources/Dives")
        let manifest = try DiveManifest(Data(contentsOf: folder.appending(path: "dives_manifest.json")))
        return try manifest.files.map { try DiveCore(Data(contentsOf: folder.appending(path: $0.name)), publishedAs: $0) }
    }

    private func data(_ old: String, _ new: String) throws -> SimulatedData {
        let text = String(decoding: snapshot, as: UTF8.self), changed = text.replacing(old, with: new)
        #expect(text != changed)
        return SimulatedData(snapshotHash: hash, currentHash: "newer", changes: SimulationChanges(from: snapshot, to: Data(changed.utf8)))
    }

    private func withheld(_ core: DiveCore, _ data: SimulatedData) -> Bool {
        data.affects(species.id(species: core.species, shadow: core.isShadow), core.moveset, in: core.league, simulatedWith: core.stamps.gamemasterHash)
    }

    /// The opponents that changed.
    private func changed(_ core: DiveCore, _ data: SimulatedData) -> [String] {
        data.changed(among: core.opponents, in: core.league, simulatedWith: core.stamps.gamemasterHash, species)
    }

    /// Otherwise nothing could be compared, and everything would be withheld as soon as PvPoke has newer data.
    @Test func snapshotIsWhatWasSimulatedWith() throws {
        #expect(builds.vintage.stamps.gamemasterHash == hash)
        #expect(try dives().allSatisfy { $0.stamps == builds.vintage.stamps })
    }

    /// In every league by itself: each page of builds has the file of its own dive, and there are no others.
    @Test(arguments: League.allCases) func divesGoWithTheBuilds(league: League) throws {
        struct Dive: Hashable {
            let species: String
            let isShadow: Bool
            let moveset: DiveMoveset
        }
        let all = try dives().filter { $0.league == league }
        #expect(all.allSatisfy { $0.cup == nil && $0.levelCap == .standard && $0.stamps == builds.vintage.stamps })
        let found = all.map { Dive(species: $0.species, isShadow: $0.isShadow, moveset: $0.moveset) }
        let pages = builds.species(in: league).flatMap { builds.all(for: $0, in: league) }
        #expect(Set(found) == Set(pages.map { Dive(species: $0.diveSpecies, isShadow: $0.isShadow, moveset: $0.moveset) }))
        #expect(found.count == pages.count && found.count == [.great: 69, .ultra: 78, .master: 0][league])
        for page in pages {
            #expect(all.first { $0.species == page.diveSpecies && $0.isShadow == page.isShadow }?.opponents.count == page.opponents, "\(page.page)")
        }
    }

    /// All names are found, and a change elsewhere withholds nothing.
    @Test func changesElsewhereWithholdNothing() throws {
        let data = try data(#""speciesId":"pidgey","speciesName":"Pidgey""#, #""speciesId":"pidgey","speciesName":"Pidgeon""#)
        let dives = try dives()
        #expect(dives.count == 147)
        for core in dives { #expect(!withheld(core, data) && changed(core, data).isEmpty, "\(core.species)") }
        for league in League.allCases {
            for id in builds.species(in: league) {
                #expect(!data.affects(id, builds.builds(for: id, in: league)!.moveset, in: league, simulatedWith: hash), "\(id)")
            }
        }
    }

    /// Medicham's own results are hidden. Those with it as an opponent stay, and it is counted.
    @Test func aChangedOpponentIsCounted() throws {
        let data = try data(#""dex":308,"types":["fighting","psychic"],"baseStats":{"atk":121"#,
                            #""dex":308,"types":["fighting","psychic"],"baseStats":{"atk":124"#)
        for core in try dives() {
            // The gamemaster also lists the shadow, with the same words, so that one changed too.
            #expect(withheld(core, data) == (core.species == "Medicham"), "\(core.species)")
            let count = core.opponents.count { $0.species == "Medicham" }, said = ChangedOpponents(changed(core, data), of: core.opponents.count, simulatedOn: "Dec 19, 2026")
            #expect(changed(core, data).count == count && (said == nil) == (count == 0), "\(core.species)")
            if let said { #expect(said.sentence.hasPrefix("Simulated Dec 19, 2026. \(count) of \(core.opponents.count) opponents ha"), "\(said.sentence)") }
        }
        #expect(try dives().contains { !withheld($0, data) && !changed($0, data).isEmpty })
    }

    /// What PvPoke did in September 2026: other default IVs for Mimikyu in Great League.
    @Test func mimikyusIVsInOneLeagueChangeNothingInTheOther() throws {
        let line = String(try #require(String(decoding: snapshot, as: UTF8.self).split(separator: "\n").first { $0.contains(#""speciesId":"mimikyu""#) }))
        let old = try #require(line.firstMatch(of: /"cp1500":\[[^\]]*\]/)).output
        let data = try data(line, line.replacing(old, with: #""cp1500":[25.5,0,15,14]"#))
        let dives = try dives()
        #expect(dives.allSatisfy { $0.league == .great || !withheld($0, data) && changed($0, data).isEmpty })
        #expect(dives.contains { $0.league == .great && changed($0, data) == ["Mimikyu"] })
    }

    /// The verdicts, what hides a build and the note about outdated targets are all of the game data that these results are from.
    /// The app replaces its results as a whole, so the Box cannot show the note beside builds that are to be hidden.
    @Test func resultsAnswerFromOneGamemaster() throws {
        func game(_ gamemaster: Data, _ simulated: SimulatedData, changed: Set<SpeciesID>) throws -> GameData {
            let species = try #require(SpeciesTable(gamemaster: gamemaster))
            return GameData(species: species, dex: try #require(DexNumbers(gamemaster: gamemaster, species: species)),
                            bundled: try #require(BundledTargets(species: species)), dates: .init(gamemaster: "", rankings: [:]),
                            changedSpecies: changed, simulated: simulated)
        }
        let old = #""dex":308,"types":["fighting","psychic"],"baseStats":{"atk":121"#, new = #""dex":308,"types":["fighting","psychic"],"baseStats":{"atk":124"#
        let id = SpeciesID(rawValue: "medicham")
        var user = UserData()
        user.addManual(OwnedPokemon(species: "Medicham", ivs: IVs(7, 15, 13)!))
        let newer = Data(String(decoding: snapshot, as: UTF8.self).replacing(old, with: new).utf8)
        let before = Results(try game(snapshot, SimulatedData(snapshotHash: hash, currentHash: hash, changes: nil), changed: []), user)
        let after = Results(try game(newer, data(old, new), changed: [id]), user)

        for (results, isNewer) in [(before, false), (after, true)] {
            #expect(results.box[id]?.species.base == results.game.species[id]?.base)
            #expect((results.game.outdatedTargets(in: .great) != nil) == isNewer)
            #expect(results.game.simulated.affects(id, builds.builds(for: id, in: .great)!.moveset, in: .great, simulatedWith: hash) == isNewer)
        }
        #expect(before.box[id]?.species.base != after.box[id]?.species.base)
    }

    @Test func whatCannotBeComparedCounts() {
        let id = SpeciesID(rawValue: "medicham"), moveset = builds.builds(for: id, in: .great)!.moveset
        let unknown = SimulatedData(snapshotHash: hash, currentHash: "newer", changes: nil)
        #expect(unknown.affects(id, moveset, in: .great, simulatedWith: hash))
        #expect(!unknown.affects(id, moveset, in: .great, simulatedWith: "newer"))
        let same = SimulatedData(snapshotHash: hash, currentHash: hash, changes: nil)
        #expect(!same.affects(id, moveset, in: .great, simulatedWith: hash) && same.affects(id, moveset, in: .great, simulatedWith: "other"))
    }
}
