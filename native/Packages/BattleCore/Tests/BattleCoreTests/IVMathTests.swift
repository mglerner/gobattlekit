import BattleCore
import Testing

// Parity with the Python app, which is behind gopvpsim on two points. They are passed explicitly here: the
// level cap is always 51, and shadow defense is `.legacyFiveSixths`. GopvpsimTests covers today's rules.
//
// Every float here is compared with ==. The Swift does the same IEEE operations in the same order as
// the Python, and the goldens hold round-trip decimals, so no tolerance is needed.

@Suite struct IVMathTests {
    @Test func cpMultipliers() throws {
        struct Golden: Decodable { let levels, cpm, squared: [Double] }
        let expected: Golden = try golden("cpm")
        #expect(CPMultiplier.table.count == 101)
        #expect(CPMultiplier.table.map(\.level) == expected.levels)
        #expect(CPMultiplier.table.map(\.value) == expected.cpm)
        #expect(CPMultiplier.table.map(\.squared) == expected.squared)
    }

    @Test func computeCP() throws {
        struct Case: Decodable { let species: String; let base, ivs, cp: [Int] }
        let cases: [Case] = try golden("compute_cp")
        #expect(cases.count > 100)
        for c in cases {
            let cp = CPMultiplier.table.map { IVMath.cp(BaseStats(c.base), IVs(c.ivs), at: $0) }
            #expect(cp == c.cp, "\(c.species) \(c.ivs)")
        }
    }

    @Test func cpToLevel() throws {
        struct Case: Decodable { let species: String; let base, ivs, cp: [Int]; let level: [Double?] }
        let cases: [Case] = try golden("cp_to_level")
        #expect(cases.count > 50)
        for c in cases {
            let level = c.cp.map { IVMath.level(forCP: $0, BaseStats(c.base), IVs(c.ivs)) }
            #expect(level == c.level, "\(c.species) \(c.ivs)")
        }
    }

    @Test func ivsToStats() throws {
        struct Group: Decodable {
            let species: String
            let base: [Int]
            let shadow: Bool
            let max_cp: Int
            let max_level, start_level: Double
            let ivs: [[Int]]
            let level, attack, defense: [Double?]
            let cp, stamina, stat_prod, bulk_prod: [Int?]
        }
        let groups: [Group] = try golden("ivs_to_stats")
        #expect(groups.count > 400)
        for g in groups {
            let stats = g.ivs.map {
                IVMath.stats(BaseStats(g.base), IVs($0), from: g.start_level, maxLevel: g.max_level,
                             maxCP: g.max_cp, shadow: g.shadow, shadowDefense: .legacyFiveSixths)
            }
            let label: Comment = "\(g.species) cap \(g.max_cp) from \(g.start_level) to \(g.max_level)"
            #expect(stats.map { $0?.level } == g.level, label)
            #expect(stats.map { $0?.cp } == g.cp, label)
            #expect(stats.map { $0?.stats.attack } == g.attack, label)
            #expect(stats.map { $0?.stats.defense } == g.defense, label)
            #expect(stats.map { $0?.stats.stamina } == g.stamina, label)
            #expect(stats.map { $0?.statProduct } == g.stat_prod, label)
            #expect(stats.map { $0?.bulkProduct } == g.bulk_prod, label)
        }
    }

    struct RankGolden: Decodable, Sendable, CustomTestStringConvertible {
        let species: String
        let base: [Int]
        let shadow: Bool
        let max_cp: Int
        let max_level: Double
        let rank: [Int?]
        let product: [Double?]
        var testDescription: String { "\(species) cap \(max_cp) to level \(max_level)" }
    }

    /// All 4096 ranks, and the exact products they are ordered by.
    @Test func rankTables() async throws {
        let tables: [RankGolden] = try golden("rank_tables")
        #expect(tables.count == 13)
        for t in tables {
            let base = BaseStats(t.base)
            let species = try pythonID(t.species)
            let table = RankTable(species: species, base, maxLevel: t.max_level, maxCP: t.max_cp, shadow: t.shadow,
                                  shadowDefense: .legacyFiveSixths)
            let products = IVs.all.map {
                IVMath.comparisonStats(species: species, base, $0, maxLevel: t.max_level, maxCP: t.max_cp,
                                       shadow: t.shadow, shadowDefense: .legacyFiveSixths)?.stats.product
            }
            let wrongRanks = zip(IVs.all, t.rank).filter { table.rank(of: $0) != $1 }.count
            let wrongProducts = zip(products, t.product).filter { $0 != $1 }.count
            #expect(t.rank.count == 4096 && t.product.count == 4096)
            #expect(wrongRanks == 0, "\(t.testDescription)")
            #expect(wrongProducts == 0, "\(t.testDescription)")
        }
    }

    @Test func leagueCaps() {
        #expect(League.allCases.map(\.maxCP) == [1500, 2500, 10000])
    }

    @Test func badInputIsNil() {
        #expect(IVs(16, 0, 0) == nil)
        #expect(IVs(0, -1, 0) == nil)
        #expect(BaseStats(attack: -1, defense: 1, stamina: 1) == nil)
        #expect(BaseStats(attack: 1, defense: .max, stamina: 1) == nil)
        for level in [Double.nan, .infinity, -.infinity, -1, 0, 20.3, 1e300] {
            #expect(IVMath.stats(BaseStats([112, 152, 225]), IVs([0, 15, 15]), from: level, maxLevel: 51,
                                 maxCP: 1500, shadow: false) == nil)
        }
    }
}
