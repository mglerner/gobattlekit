import BattleCore
import Foundation
import Testing

// Agreement with gopvpsim, whose own functions and published files wrote these goldens
// (tools/golden/generate_gopvpsim_goldens.py). Every float is compared with ==.

@Suite struct GopvpsimTests {
    @Test func rules() throws {
        struct Rules: Decodable {
            struct Limits: Decodable { let cp: Int; let max_level, best_buddy_level: Double }
            let leagues: [String: Limits]
            let levels, cpm: [Double]
            let shadow_attack, shadow_defense: Double
        }
        let rules: Rules = try golden("gopvpsim_rules")
        #expect(rules.leagues.count == League.allCases.count)
        for league in League.allCases {
            let want = try #require(rules.leagues[league.rawValue])
            #expect(league.maxCP == want.cp, "\(league)")
            #expect(league.maxLevel == want.max_level, "\(league)")
            #expect(League.bestBuddyMaxLevel == want.best_buddy_level, "\(league)")
        }
        #expect(CPMultiplier.table.map(\.level) == rules.levels)
        #expect(CPMultiplier.table.map(\.value) == rules.cpm)
        #expect(ShadowDefense.game.rawValue == rules.shadow_defense)
        #expect(6.0 / 5.0 == rules.shadow_attack)
    }

    struct Table: Decodable {
        let species: String
        let shadow: Bool
        let league: String
        let best_buddy: Bool
        let rank, level_x2, cp, hp, atk, def: Data

        var label: Comment { "\(species)\(shadow ? " (Shadow)" : "") \(league)\(best_buddy ? " best buddy" : "")" }
    }

    /// Little-endian numbers, one per spread, in the order of `IVs.all`.
    private func column<T: BitwiseCopyable>(_ data: Data, _: T.Type) throws -> [T] {
        try #require(data.count == IVs.all.count * MemoryLayout<T>.size)
        return data.withUnsafeBytes { bytes in
            IVs.all.indices.map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<T>.size, as: T.self) }
        }
    }

    /// Computed by gopvpsim's iv_rank, then read from its published .pgdx files. All 4096 spreads of each.
    @Test(arguments: [("gopvpsim_ranks", 15), ("gopvpsim_published_ranks", 8)])
    func rankTables(file: String, count: Int) throws {
        let tables: [Table] = try golden(file)
        let index = try gopvpsimSpecies()
        #expect(tables.count == count)
        for t in tables {
            let league = try #require(League(rawValue: t.league))
            let species = try #require(index.id(species: t.species, shadow: t.shadow).flatMap { index[$0] })
            #expect(species.isShadow == t.shadow)
            let maxLevel = t.best_buddy ? League.bestBuddyMaxLevel : league.maxLevel

            let ranks = RankTable(species: species.id, species.base, maxLevel: maxLevel, maxCP: league.maxCP,
                                  shadow: species.isShadow)
            #expect(try IVs.all.map { ranks.rank(of: $0) } == column(t.rank, UInt16.self).map { Int($0) }, t.label)

            let stats = IVs.all.compactMap {
                IVMath.comparisonStats(species: species.id, species.base, $0, maxLevel: maxLevel,
                                       maxCP: league.maxCP, shadow: species.isShadow)
            }
            #expect(try stats.map { $0.level * 2 } == column(t.level_x2, UInt8.self).map { Double($0) }, t.label)
            #expect(try stats.map(\.cp) == column(t.cp, UInt16.self).map { Int($0) }, t.label)
            #expect(try stats.map(\.stats.stamina) == column(t.hp, UInt16.self).map { Int($0) }, t.label)
            #expect(try stats.map(\.stats.attack) == column(t.atk, Double.self), t.label)
            #expect(try stats.map(\.stats.defense) == column(t.def, Double.self), t.label)
        }
    }

    /// The functions that `rankTables` does not call directly also use the game's shadow defense unless told
    /// otherwise.
    @Test func gameShadowDefenseIsTheDefault() throws {
        let base = BaseStats([208, 175, 225]), perfect = IVs([15, 15, 15]), want = (175.0 + 15) * 0.7317
        let stats = IVMath.stats(base, perfect, maxLevel: 30, maxCP: 10000, shadow: true)
        let blade = IVMath.legacyBladeWholeLevelStats(base, perfect, maxLevel: 30, maxCP: 10000, shadow: true)
        let all = IVMath.allStats(species: SpeciesID(rawValue: "swampert_shadow"), base, maxLevel: 30, maxCP: 10000,
                                  shadow: true)
        #expect(stats?.stats.defense == want * 0.8333333134651184)
        #expect(blade?.stats.defense == want * 0.8333333134651184)
        #expect(all.last?.defense == want * 0.8333333134651184)
    }

    @Test func medichamGreatRankOne() throws {
        let index = try gopvpsimSpecies()
        let medicham = try #require(index.id(named: "Medicham").flatMap { index[$0] })
        let ranks = RankTable(species: medicham.id, medicham.base, maxLevel: League.great.maxLevel,
                              maxCP: League.great.maxCP, shadow: false)
        #expect(ranks.rank(of: IVs([5, 15, 15])) == 1)
    }
}
