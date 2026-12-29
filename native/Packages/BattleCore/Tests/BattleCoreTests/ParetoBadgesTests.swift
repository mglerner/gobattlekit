import BattleCore
import Testing

@Suite struct ParetoBadgesTests {
    struct Golden: Decodable {
        struct Explicit: Decodable {
            let name: String
            let points: [[Double]]
            let universe: [[Double]]?
            let badges: [String?]
        }
        struct Species: Decodable {
            let species: String
            let base: [Int]
            let shadow: Bool
            let max_cp: Int
            let max_level: Double
            let rounded: Bool
            let owned: [[Int]]
            let badges: [String?]
        }
        let explicit: [Explicit]
        let species: [Species]
    }

    @Test func explicitCases() throws {
        let cases = try golden("pareto_badges", as: Golden.self).explicit
        #expect(cases.count > 10)
        for c in cases {
            let badges = paretoBadges(hits: c.points.map(StatTriple.init), universe: c.universe?.map(StatTriple.init))
            #expect(badges.map { $0?.rawValue } == c.badges, "\(c.name)")
        }
    }

    /// Universes of real species. The unrounded Blade cases pin the false crowns that rounding prevents.
    @Test func speciesCases() throws {
        let cases = try golden("pareto_badges", as: Golden.self).species
        #expect(cases.count == 12)
        for c in cases {
            let base = BaseStats(c.base)
            let species = try pythonID(c.species)
            let universe = IVMath.allStats(species: species, base, maxLevel: c.max_level, maxCP: c.max_cp,
                                           shadow: c.shadow, shadowDefense: .legacyFiveSixths)
            let hits = c.owned.map { owned in
                (c.rounded
                    ? IVMath.comparisonStats(species: species, base, IVs(owned), maxLevel: c.max_level,
                                             maxCP: c.max_cp, shadow: c.shadow,
                                             shadowDefense: .legacyFiveSixths)
                    : IVMath.stats(base, IVs(owned), maxLevel: c.max_level, maxCP: c.max_cp, shadow: c.shadow,
                                   shadowDefense: .legacyFiveSixths)
                )!.stats
            }
            let badges = paretoBadges(hits: hits, universe: universe)
            #expect(badges.map { $0?.rawValue } == c.badges, "\(c.species) \(c.max_cp) rounded \(c.rounded)")
        }
    }
}
