@testable import BattleCore
import Foundation
import Testing

@Suite struct DiveWordsTests {
    /// The setting for whose play to count must reach the results.
    @Test func playsDiffer() throws {
        let dive = try dive(Fixture.azumarill)
        let copies = stride(from: 0, to: 4096, by: 512).map { DiveCopy(id: "\($0)", ivs: IVs.all[$0], level: 1) }
        let records = try [DivePlay.pogodives, .pvpoke].map { play in
            try #require(DiveComparison(Array(copies.prefix(6)), in: dive, play: play)).copies.map { $0.record(preset: .allShields)?.wins }
        }
        #expect(records[0] != records[1])
    }

    @Test func shields() {
        let words = (0...2).flatMap { own in (0...2).map { DiveShields(own: own, opponent: $0).words } }
        #expect(words == [
            "no shields", "you have no shield, they have 1", "you have no shield, they have 2",
            "you have 1 shield, they have none", "1 shield each", "you have 1 shield, they have 2",
            "you have 2 shields, they have none", "you have 2 shields, they have 1", "2 shields each",
        ])
    }

    private func change(_ from: DiveOutcome, _ to: DiveOutcome, others: [(DiveOutcome, DiveOutcome)] = []) -> DiveDifference {
        let all = [(from, to)] + others
        return DiveDifference(matchup: .init(opponent: "Quagsire", shields: .init(own: 1, opponent: 1)), from: from, to: to,
                              bySetting: all.map { .init(setting: .standard, from: $0.0, to: $0.1) })
    }

    @Test func aTieIsNotALoss() {
        #expect(change(.win, .tie).sentence == "Drops to a tie instead of winning")
        for (from, to) in [(DiveOutcome.win, DiveOutcome.tie), (.loss, .tie), (.loss, .win), (.tie, .win)] {
            #expect(!change(from, to).sentence.contains("Loses"))
        }
        #expect(change(.tie, .loss).sentence == "Loses instead of a tie" && change(.win, .loss).sentence == "Loses instead of winning")
        #expect(change(.loss, .tie).isGain && !change(.win, .tie).isGain)
    }

    @Test func robustness() {
        #expect(change(.win, .loss, others: [(.win, .tie)]).robustness == "same in every setup tested")
        #expect(change(.win, .loss, others: [(.win, .win)]).robustness == "changes with their IVs or baiting")
        #expect(change(.win, .loss).robustness == "tested one way only")
    }

    @Test func groupsAndRecords() throws {
        let dive = try dive(Fixture.azumarill)
        let copies = [DiveCopy(id: "a", ivs: IVs(0, 15, 15)!), DiveCopy(id: "b", ivs: IVs(15, 0, 0)!)]
        let comparison = try #require(DiveComparison(copies, in: dive, play: .pogodives))
        let differences = comparison.pairs()[0].differences
        for preset in BuildPreset.allCases {
            let groups = ChangeGroup.groups(differences, preset: preset)
            let counted = differences.changes.filter { preset.counts($0.matchup.shields) }
            for isGain in [true, false] {
                let shown = groups.filter { $0.isGain == isGain }.flatMap(\.rows).reduce(0) { $0 + $1.shields.count }
                #expect(shown == counted.count { $0.isGain == isGain })
            }
            #expect(groups.map(\.isGain) == groups.map(\.isGain).sorted { $0 && !$1 })
            #expect(Set(groups.map(\.id)).count == groups.count)
            for group in groups { #expect(Set(group.rows.map(\.id)).count == group.rows.count) }
            // By opponent: each once, and nothing lost.
            let opponents = OpponentChange.all(groups)
            #expect(Set(opponents.map(\.id)).count == opponents.count)
            #expect(opponents.map(\.count).reduce(0, +) == counted.count)
            #expect(opponents.flatMap(\.lines).count == groups.flatMap(\.rows).count)
            #expect(opponents.allSatisfy { change in change.lines.allSatisfy { change.spoken.contains($0.robustness) } })
            for (copy, result) in zip(copies, comparison.copies) {
                #expect(result.record(preset: preset) == BuildRecommendation.record(of: copy.ivs, in: dive, preset))
            }
        }
    }

    // MARK: Link

    /// The ids that gopvpsim's own tests use: test_url_round_trip_and_unknown_tokens, metas and the docs.
    @Test func slugs() {
        func slug(_ species: String, _ isShadow: Bool = false) -> String { MetaExplorerLink.Pokemon(species: species, isShadow: isShadow).slug }
        #expect(slug("Quagsire", true) == "quagsire_shadow")
        #expect(slug("Corsola (Galarian)") == "corsola_galarian")
        #expect(slug("Melmetal") == "melmetal")
        #expect(slug("Aegislash (Shield)") == "aegislash_shield")
        #expect(slug("Minior (Core only)") == "minior_core_only")
        #expect(slug("Electrode (Hisuian)") == "electrode_hisuian")
    }

    @Test func url() {
        typealias Mon = MetaExplorerLink.Pokemon
        // As test_view_url_round_trip_errors_and_old_hashes writes the copies: "&mon=quagsire_shadow&ivs=2-14-7,0-15-15".
        let link = MetaExplorerLink(
            league: .great, pokemon: Mon(species: "Quagsire", isShadow: true),
            opponents: [Mon(species: "Corsola (Galarian)", isShadow: false), Mon(species: "Quagsire", isShadow: true),
                        Mon(species: "Melmetal", isShadow: false), Mon(species: "Melmetal", isShadow: false)],
            copies: [IVs(2, 14, 7)!, IVs(0, 15, 15)!])
        #expect(link.url.absoluteString
                == "https://pogodives.com/meta/?league=great&mons=quagsire_shadow,corsola_galarian,melmetal&mon=quagsire_shadow&ivs=2-14-7,0-15-15")
        #expect(link.opponentCount == 2 && link.copyCount == 2)
        let odd = MetaExplorerLink(league: .ultra, pokemon: Mon(species: "Farfetch'd", isShadow: false), opponents: [],
                                   copies: [], play: .pvpoke)
        #expect(odd.url.absoluteString == "https://pogodives.com/meta/?league=ultra&mons=farfetch%27d&play=pvpoke&mon=farfetch%27d")
    }

    @Test func capped() throws {
        let dive = try dive(Fixture.azumarill)
        let link = MetaExplorerLink(league: .great, pokemon: .init(species: dive.species, isShadow: dive.isShadow),
                                    opponents: dive.opponents.map { .init(species: $0.species, isShadow: $0.isShadow) },
                                    copies: Array(IVs.all.prefix(9)))
        #expect(link.opponentCount == MetaExplorerLink.maxOpponents && link.copyCount == 6)
        #expect(link.url.absoluteString.count < 600)
    }
}

/// The files in App/Resources/Dives, written by tools/bundle_dives.py.
@Suite struct BundledDivesTests {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../../App/Resources/Dives").standardized

    /// The rule that a card shows selects the spreads of the region, but for as many as the card says.
    private static func checkRule(of region: BuildRegion, _ dive: DiveCore, _ label: Comment) {
        guard let rule = region.rule else { return }
        let floors = Dictionary(uniqueKeysWithValues: region.steps.map { ($0.stamina, $0.defense) })
        let parts = rule.split(separator: " and ").filter { !$0.contains("d(HP)") }
        let bounds = parts.compactMap { part -> (stat: Substring, weight: Double, isFloor: Bool, value: Double)? in
            guard let match = part.wholeMatch(of: /(Atk|Def|HP)(?: \+ ([\d.]+)\*HP)? (>=|<=) ([\d.]+)/), let value = Double(match.4) else { return nil }
            return (match.1, match.2.flatMap { Double($0) } ?? 0, match.3 == ">=", value)
        }
        #expect(bounds.count == parts.count && rule.contains("d(HP)") == !floors.isEmpty, label)
        var allowed: [Bool] = Array(repeating: true, count: dive.spreads.count)
        for bound in bounds {
            for (index, spread) in dive.spreads.enumerated() {
                let stats = spread.stats, stat = bound.stat == "Atk" ? stats.attack : bound.stat == "Def" ? stats.defense : Double(stats.stamina)
                let value = stat + bound.weight * Double(stats.stamina)
                if bound.isFloor ? value < bound.value : value > bound.value { allowed[index] = false }
            }
        }
        var extra = 0, missed = 0
        for (index, spread) in dive.spreads.enumerated() {
            let fits = allowed[index] && (floors.isEmpty || floors[Double(spread.stats.stamina)].map { spread.stats.defense >= $0 } ?? false)
            if fits != region.spreads.contains(spread.ivs) { if fits { extra += 1 } else { missed += 1 } }
        }
        #expect(extra == region.ruleError?.extra ?? 0 && missed == region.ruleError?.missed ?? 0, label)
    }

    /// Each is as its manifest says, and goes with one page of bundled builds: the same battles, the same
    /// Pokemon, and the wins that the page prints.
    @Test func goWithTheBuilds() throws {
        struct Dates: Decodable {
            struct File: Decodable { let file, simulated_at: String }
            let files: [File]
        }
        let json = try Data(contentsOf: Self.folder.appending(path: "dives_manifest.json"))
        let manifest = try DiveManifest(json)
        let dates = Dictionary(uniqueKeysWithValues: try JSONDecoder().decode(Dates.self, from: json).files.map { ($0.file, $0.simulated_at) })
        let table = try gopvpsimSpecies()
        #expect(manifest.stamps == [bundledBuilds.vintage.stamps] && manifest.unreadableEntries == 0)
        var pages: Set<String> = []
        for file in manifest.files {
            let dive = try DiveCore(Data(contentsOf: Self.folder.appending(path: file.name)), publishedAs: file)
            let id = try #require(table.id(species: file.species, shadow: file.isShadow))
            let page = try #require(bundledBuilds.all(for: id, in: file.league).first { $0.diveSpecies == file.species })
            pages.insert(page.page)
            // Equal stamps leave the rankings open that the opponents come from, so the day must be the same too.
            #expect(dates[file.name]?.prefix(10) == page.simulatedDate.map { $0[...] }, "\(file.name)")
            #expect(dive.plays.contains(.pogodives) && dive.plays.contains(.pvpoke), "\(file.name)")
            for preset in page.presets.values {
                for region in preset.builds.map(\.region) + preset.families { Self.checkRule(of: region, dive, "\(file.name) \(region.name)") }
            }
            let copies = page.presets[.allShields]!.builds.enumerated().map { DiveCopy(id: "\($0)", ivs: $1.best.ivs) }
            let result = try #require(BuildRecommendation(copies, as: id, in: file.league, preset: .allShields, builds: page,
                                                          vintage: bundledBuilds.vintage, dive: dive, species: table))
            #expect(result.diveUse == .used, "\(file.name)")
            for build in page.presets[.allShields]!.builds {
                #expect(result.verdicts.contains { $0.copy.ivs == build.best.ivs && $0.record?.wins == build.best.wins }, "\(file.name)")
            }
        }
        // One to one, in each league.
        #expect(pages == Set(buildPages.map(\.builds.page)) && pages.count == manifest.files.count)
        for league in League.allCases { #expect(manifest.files.count { $0.league == league } == buildPages.count { $0.league == league }, "\(league)") }
    }
}
