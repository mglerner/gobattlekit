@testable import BattleCore
import Foundation
import Testing

@Suite struct BundledTargetsTests {
    struct Golden: Decodable {
        struct Group: Decodable {
            struct Item: Decodable {
                let name: String
                let spec: GoldenSpec
                let `class`, summary, text: String
                let url: String?
                let search: [GoldenSearch?]
                let best: [[[Int]]]
            }
            let species, league: String
            let sources: String?
            let all: [GoldenSearch?]
            let targets: [Item]
        }
        let caps: [Double]
        let groups: [Group]
    }

    /// Every bundled target: the resource says what the TOML says, in its order, and gives Python's links and
    /// share texts. Only the credit that names no source for a reader is replaced.
    @Test func everyTarget() throws {
        let expected: Golden = try golden("target_bundled")
        let table = try gopvpsimSpecies()
        let targets = try #require(BundledTargets(species: table)).targets
        #expect(expected.groups.count > 60)

        let entries = targets.entries
        #expect(entries.allSatisfy { $0.id?.rawValue == $0.key })
        #expect(try entries.map { try #require($0.id.flatMap { table[$0] }).name }
                == expected.groups.map(\.species).reduce(into: []) { if $0.last != $1 { $0.append($1) } })
        #expect(entries.flatMap { entry in League.allCases.compactMap { entry.items(in: $0) } }.count
                == expected.groups.count)

        for group in expected.groups {
            let league = try #require(League(rawValue: group.league))
            let species = try #require(table.id(named: group.species).flatMap { table[$0] })
            let entry = try #require(targets[species.id])
            let items = try #require(entry.items(in: league))
            #expect(entry.sources == (group.sources == "replay blob (no authored TOML)"
                                      ? "gopvpsim deep dive, 2026-12-19" : group.sources))
            #expect(items.map(\.name) == group.targets.map(\.name))
            for (item, want) in zip(items, group.targets) {
                let label: Comment = "\(group.species) \(group.league) \(want.name)"
                let target = try #require(item.target, label)
                #expect(target == want.spec.target, label)
                #expect("\(item.provenance(in: .bundled))" == want.class, label)
                #expect(target.conditions == want.summary, label)
                #expect(SharedTarget(species: species.name, league: league, name: item.name, target: target).text
                        == want.text, label)
                let link = PvPIVsLink(species: species, league: league, target: target,
                                      shadowDefense: .legacyFiveSixths)
                #expect(link?.url.absoluteString == want.url, label)
            }
        }
    }

    private static let stripes = 8

    /// Python's search strings, counts and ten best spreads for every bundled target, and the search string for
    /// all targets of a species together, at both level caps. Striped only to use several cores.
    @Test(arguments: 0..<stripes) func searches(stripe: Int) throws {
        let expected: Golden = try golden("target_bundled")
        let table = try gopvpsimSpecies()
        #expect(expected.caps == [51, 50])
        for (index, group) in expected.groups.enumerated() where index % Self.stripes == stripe {
            let id = try #require(table.id(named: group.species))
            for (cap, maxLevel) in expected.caps.enumerated() {
                let checker = try TargetChecker.python(table, group.league, maxLevel: maxLevel)
                for want in group.targets {
                    let label: Comment = "\(group.species) \(group.league) \(want.name) \(maxLevel)"
                    let target = want.spec.target
                    let search = checker.searchString(for: id, targets: [target], dex: .none)
                    #expect(search.map(GoldenSearch.init) == want.search[cap], label)
                    let spreads = checker.qualifying(target, for: id)
                    #expect(spreads.count == want.search[cap]?.qualifying ?? 0, label)
                    #expect(spreads.prefix(10).map { [$0.rank, $0.ivs.attack, $0.ivs.defense, $0.ivs.stamina] }
                            == want.best[cap], label)
                }
                let all = checker.searchString(for: id, targets: group.targets.map(\.spec.target), dex: .none)
                #expect(all.map(GoldenSearch.init) == group.all[cap], "\(group.species) \(group.league) \(maxLevel)")
            }
        }
    }

    /// Every target has a label, whose count is what the checker finds by the app's own rules.
    @Test(arguments: 0..<stripes) func labels(stripe: Int) throws {
        let table = try gopvpsimSpecies()
        let bundled = try #require(BundledTargets(species: table))
        for (index, entry) in bundled.targets.entries.enumerated() where index % Self.stripes == stripe {
            let id = try #require(entry.id)
            for league in League.allCases {
                let checker = TargetChecker(species: table, league: league, maxLevel: league.maxLevel)
                for item in entry.items(in: league) ?? [] {
                    let name: Comment = "\(id.rawValue) \(league) \(item.name)"
                    let target = try #require(item.target, name)
                    let label = try #require(bundled.label(of: id, in: league, target: item.name), name)
                    #expect(label.qualifying == checker.qualifying(target, for: id).count, name)
                    #expect(label.qualifying > 0, name)

                    let isGenerated = item.provenance(in: .bundled) == .generated
                    #expect(isGenerated == (league == .great), name)
                    #expect(label.tier == (isGenerated ? .strict : nil), name)
                    #expect(label.dated == (isGenerated ? nil : "2026-06 or earlier"), name)
                    #expect(label.isPossiblyOutdated == !isGenerated, name)
                    if isGenerated {
                        #expect([target.attack, target.defense, target.stamina].count { $0 != 0 } == 1, name)
                        #expect(target.ivs == nil && target.onlyTop == nil, name)
                    }
                }
            }
        }
        #expect(bundled.label(of: SpeciesID(rawValue: "tinkaton"), in: .great, target: "none") == nil)
    }

    @Test func vintage() throws {
        let vintages = try #require(BundledTargets(species: gopvpsimSpecies())).vintages
        #expect(vintages.keys.map(\.self) == [.great])
        let great = try #require(vintages[.great])
        #expect(great.blobDate == "2026-12-19")
        #expect(great.gamemasterHash == "03e5a8ab48f4")
        #expect(great.engineHash == "3aacd3306fd3")
        #expect(great.levelCap == League.great.maxLevel)
        // The goldens' gamemaster is the one the targets were made from.
        struct Snapshot: Decodable { let gopvpsim_hash: String }
        #expect(try golden("gopvpsim_gamemaster", as: Snapshot.self).gopvpsim_hash == great.gamemasterHash)
    }

    /// A species that the gamemaster no longer has keeps its entry, without an id.
    @Test func missingSpeciesIsVisible() throws {
        let table = try #require(SpeciesTable(gamemaster: goldenData("frozen_gamemaster")))
        let targets = try #require(BundledTargets(species: table)).targets
        let lost = targets.entries.filter { $0.id == nil }.map(\.key)
        #expect(lost.contains("kingdra") && !lost.contains("tinkaton"))
        #expect(targets.entries.count == lost.count + targets.entries.count { $0.id != nil })
    }
}
