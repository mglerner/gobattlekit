@testable import BattleCore
import Foundation
import Testing

extension DexNumbers {
    static let none = DexNumbers(gamemaster: Data(#"{"pokemon": []}"#.utf8),
                                 species: SpeciesTable(gamemaster: Data(#"{"pokemon": []}"#.utf8))!)!
}

/// Whether Pokemon GO would list a Pokemon with these IVs: "&" joins groups that must all hold, and each group is
/// alternatives separated by ",", which the game reads first (confirmed in the game on 2026-12-31).
/// The species must be a group of its own, or the string would list other species too.
func inGameSearch(_ text: String, finds ivs: IVs, name: String) -> Bool {
    let bars = ["attack": ivs.attack, "defense": ivs.defense, "hp": ivs.stamina].mapValues { iv in
        switch iv {
        case 0: 0
        case 1...5: 1
        case 6...10: 2
        case 11...14: 3
        default: 4
        }
    }
    let base = name.prefix { $0 != "(" && $0 != " " }.lowercased()
    let groups = text.split(separator: "&").map { $0.split(separator: ",") }
    #expect(groups.first == ["+\(base)"], "\(text)")
    return groups.dropFirst().allSatisfy { group in
        group.contains { term in
            guard let match = term.wholeMatch(of: /(\d)(?:-(\d))?(attack|defense|hp)/) else { return term == "shadow" }
            let low = Int(match.1)!, high = match.2.flatMap { Int($0) } ?? low
            return (low...high).contains(bars[String(match.3)]!)
        }
    }
}

@Suite struct SearchStringTests {
    struct Golden: Decodable {
        struct Search: Decodable {
            let species, league, targets: String
            let max_level: Double
            let result: GoldenSearch?
        }
        struct Link: Decodable {
            let species, league, target: String
            let url: String?
            let shadow: Bool
        }
        let gamemaster: String
        let searches: [Search]
        let links: [Link]
    }

    @Test func searches() throws {
        let expected: Golden = try golden("target_searches")
        let data = Data(expected.gamemaster.utf8)
        let table = try #require(SpeciesTable(gamemaster: data))
        let dex = try #require(DexNumbers(gamemaster: data, species: table))
        #expect(expected.searches.count > 70)
        for c in expected.searches {
            let label: Comment = "\(c.species) \(c.league) \(c.targets) \(c.max_level)"
            let targets = try #require(RawJSON(c.targets)?.members).compactMap { Target(stored: $0.value) }
            let id = try #require(table.id(named: c.species), label)
            let checker = try TargetChecker.python(table, c.league, maxLevel: c.max_level)
            #expect(checker.searchString(for: id, targets: targets, dex: dex).map(GoldenSearch.init) == c.result, label)
        }
    }

    @Test func links() throws {
        let expected: Golden = try golden("target_searches")
        let table = try #require(SpeciesTable(gamemaster: Data(expected.gamemaster.utf8)))
        #expect(expected.links.count > 50)
        for c in expected.links {
            let label: Comment = "\(c.species) \(c.league) \(c.target)"
            let target = try #require(RawJSON(c.target).flatMap { Target(stored: $0) }, label)
            let species = try #require(table.id(named: c.species).flatMap { table[$0] }, label)
            let link = PvPIVsLink(species: species, league: try #require(League(rawValue: c.league)), target: target,
                                  shadowDefense: .legacyFiveSixths)
            #expect(link?.url.absoluteString == c.url, label)
            #expect(link?.needsShadowBox ?? false == c.shadow, label)
        }
    }

    /// The link's floor lies below the real one at the game's shadow defense too.
    @Test func linkNeverHidesASpread() throws {
        let table = try gopvpsimSpecies()
        let species = try #require(table.id(named: "Quagsire (Shadow)").flatMap { table[$0] })
        for base in stride(from: 100.0, to: 101, by: 0.0137) {
            let target = Target(attack: base * 6 / 5, defense: base * ShadowDefense.game.rawValue)
            let url = try #require(PvPIVsLink(species: species, league: .great, target: target)).url
            let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            for key in ["mA", "mD"] {
                let floor = try #require(query.first { $0.name == key }?.value.flatMap { Double($0) })
                #expect(floor <= base && floor > base - 0.011)
            }
        }
    }
}
