@testable import BattleCore
import Foundation
import Testing

@Suite struct TargetCheckerTests {
    struct Case: Decodable {
        struct Hit: Decodable, Equatable {
            let row: Int
            let species: String
            let matched: [String]
            let rank: Int?
            let level: Double
            let cp: Int
            let stats: [Double]
            let badge: String?
        }
        let name, csv, league: String
        /// Nil for the bundled targets.
        let targets: String?
        let hide_generated: Bool
        let max_level: Double
        /// Set where Python fails on the whole check; `results` is then what it gives without the bad targets.
        let python_raises: String?
        let results: [String: [Hit]]
    }

    /// From a CSV file to hits and badges, like the Python app's results screen.
    @Test func endToEnd() throws {
        let cases: [Case] = try golden("target_checks")
        #expect(cases.count == 48)
        #expect(cases.filter { $0.python_raises != nil }.count == 4)
        let table = try gopvpsimSpecies()
        let bundled = try #require(BundledTargets(species: table)).targets
        for c in cases {
            let label: Comment = "\(c.name) \(c.max_level)"
            var targets = try c.targets.map { try #require(TargetSet(stored: $0, species: table)) } ?? bundled
            if c.hide_generated { targets = targets.droppingGenerated() }
            let owned = try #require(PokeGenieCSV(Data(c.csv.utf8))).pokemon
            let checker = try TargetChecker.python(table, c.league, maxLevel: c.max_level)
            let results = checker.hits(for: owned, targets: targets)
            #expect(Set(results.keys.map { table[$0]!.name }) == Set(c.results.keys), label)
            for (id, hits) in results {
                let name = table[id]!.name
                let want = try #require(c.results[name], label)
                #expect(hits.map(\.pokemon) == want.map { owned[$0.row] }, "\(c.name) \(c.max_level) \(name)")
                let badges = checker.badges(for: hits, as: id)
                for ((hit, badge), want) in zip(zip(hits, badges), want) {
                    let got = Case.Hit(row: want.row, species: table[hit.species]!.name, matched: hit.matched,
                                       rank: hit.rank, level: hit.stats.level, cp: hit.stats.cp,
                                       stats: [hit.stats.stats.attack, hit.stats.stats.defense,
                                               Double(hit.stats.stats.stamina)],
                                       badge: badge?.rawValue)
                    #expect(got == want, "\(c.name) \(c.max_level) \(name)")
                }
            }
        }
    }

    // MARK: Not in Python

    private func owned(_ rows: String...) throws -> [OwnedPokemon] {
        let head = "Name,Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky"
        return try #require(PokeGenieCSV(Data(([head] + rows).joined(separator: "\n").utf8))).pokemon
    }

    private func great() throws -> TargetChecker {
        TargetChecker(species: try gopvpsimSpecies(), league: .great, maxLevel: League.great.maxLevel)
    }

    /// gopvpsim's lines list Snorlax (Shadow) under a plain Munchlax, which cannot become one.
    @Test func plainPokemonNeverHitsShadowTargets() throws {
        let checker = try great()
        let snorlax = try #require(checker.species.id(named: "Snorlax (Shadow)"))
        let munchlax = try #require(checker.species.id(named: "Munchlax"))
        #expect(checker.species.evolution.finalForms(of: munchlax).contains(snorlax))
        let targets = try #require(TargetSet(stored: #"{"Snorlax (Shadow)": {"Great": {"S": {}}}}"#,
                                             species: checker.species))
        let rows = try owned("Munchlax,,100,1,2,3,5,0,0", "Snorlax,,100,1,2,3,5,1,0")
        #expect(checker.hits(for: rows, targets: targets)[snorlax]?.map(\.pokemon) == [rows[1]])
    }

    /// Older files of the app itself have the shadow in the name and not in the flag. Python then leaves out
    /// the shadow bonus, although the targets include it.
    @Test func shadowInTheNameCounts() throws {
        let checker = try great()
        let targets = try #require(TargetSet(stored: #"{"Ninetales (Shadow)": {"Great": {"N": {}}}}"#,
                                             species: checker.species))
        let rows = try owned("Ninetales (Shadow),,100,1,2,3,5,0,0", "Ninetales,,100,1,2,3,5,1,0")
        let hits = try #require(checker.hits(for: rows, targets: targets)[SpeciesID(rawValue: "ninetales_shadow")])
        #expect(hits.count == 2 && hits[0].stats == hits[1].stats)
    }

    /// Two evolution lines lead from Squirtle through Wartortle.
    @Test func onePokemonGivesOneHitPerSpecies() throws {
        let checker = try great()
        let targets = try #require(TargetSet(stored: #"{"Wartortle": {"Great": {"W": {}}}}"#,
                                             species: checker.species))
        #expect(checker.species.evolution.lines.values.count { line in
            line.contains(SpeciesID(rawValue: "squirtle")) && line.contains(SpeciesID(rawValue: "wartortle"))
        } == 2)
        let hits = checker.hits(for: try owned("Squirtle,,100,1,2,3,5,0,0"), targets: targets)
        #expect(hits[SpeciesID(rawValue: "wartortle")]?.count == 1)
    }

    /// At the game's caps and shadow defense there is no Python to compare with, so the shortcuts are compared
    /// with a plain filter over the stats of all 4096 spreads, computed here from the formulas.
    @Test(arguments: ["Azumarill", "Ninetales (Shadow)", "Stunfisk (Galarian)", "Quagsire (Shadow)"])
    func qualifyingIsAPlainFilter(name: String) throws {
        let checker = try great()
        #expect(checker.maxLevel == 50 && checker.shadowDefense == .game)
        let species = try #require(checker.species.id(named: name).flatMap { checker.species[$0] })
        let dex = DexNumbers.none
        var table: [(ivs: IVs, stats: StatTriple)] = []
        for ivs in IVs.all {
            let cpm = try #require(CPMultiplier.table.last {
                $0.level <= 50 && IVMath.cp(species.base, ivs, at: $0) <= 1500
            })
            let bonus = species.isShadow ? (attack: 1.2, defense: 0.8333333134651184) : (attack: 1, defense: 1)
            table.append((ivs, StatTriple(
                attack: Double(species.base.attack + ivs.attack) * cpm.value * bonus.attack,
                defense: Double(species.base.defense + ivs.defense) * cpm.value * bonus.defense,
                stamina: Int(Double(species.base.stamina + ivs.stamina) * cpm.value))))
        }
        let ranked = table.enumerated().sorted {
            ($0.element.stats.product, $0.element.ivs.sum, -$0.offset)
                > ($1.element.stats.product, $1.element.ivs.sum, -$1.offset)
        }.map(\.element)

        let bundled = try #require(BundledTargets(species: checker.species)?.targets[species.id]?.items(in: .great))
        let middle = ranked[500].stats
        let targets = bundled.compactMap(\.target) + [
            Target(attack: middle.attack), Target(defense: middle.defense), Target(stamina: Double(middle.stamina)),
            Target(defense: middle.defense, onlyTop: 100), Target(ivs: [ranked[7].ivs, ranked[4000].ivs], onlyTop: 8),
        ]
        var searched = 0
        for target in targets {
            let want = ranked.enumerated().filter { rank, spread in
                spread.stats.attack >= target.attack && spread.stats.defense >= target.defense
                    && Double(spread.stats.stamina) >= target.stamina
                    && (target.ivs?.contains(spread.ivs) ?? true) && rank < target.onlyTop ?? 4096
            }
            let spreads = checker.qualifying(target, for: species.id)
            #expect(spreads.map(\.ivs) == want.map(\.element.ivs))
            #expect(spreads.map(\.stats.stats) == want.map(\.element.stats))
            #expect(spreads.map(\.rank) == want.map { $0.offset + 1 })
            #expect(Set(checker.qualifying(anyOf: [target], for: species.id)) == Set(want.map(\.element.ivs)))
            guard let search = checker.searchString(for: species.id, targets: [target], dex: dex) else {
                #expect(want.isEmpty)
                continue
            }
            searched += 1
            #expect(search.qualifyingCount == want.count)
            let found = IVs.all.filter { inGameSearch(search.text, finds: $0, name: species.unshadowedName) }
            #expect(search.matchedCount == found.count)
            #expect(Set(found).isSuperset(of: want.map(\.element.ivs)))
        }
        #expect(searched > 5)
    }
}
