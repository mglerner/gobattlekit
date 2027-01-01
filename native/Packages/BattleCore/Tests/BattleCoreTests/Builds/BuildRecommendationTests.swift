@testable import BattleCore
import Foundation
import Testing

@Suite struct BuildRecommendationTests {
    private static func copies(_ list: [[Int]], level: Double? = nil) -> [DiveCopy] {
        list.map { DiveCopy(id: $0.map(String.init).joined(separator: "/"), ivs: IVs($0), level: level) }
    }

    private static func recommend(_ copies: [DiveCopy], _ page: BuildPage, _ preset: BuildPreset,
                                  targets: [TargetSet.Item] = [], dive: DiveCore? = nil, averages: DiveAverages? = nil,
                                  vintage: BuildVintage? = bundledBuilds.vintage) throws -> BuildRecommendation {
        try #require(BuildRecommendation(copies, as: page.id, in: page.league, preset: preset, builds: page.builds,
                                         vintage: vintage, targets: targets, dive: dive, averages: averages, species: gopvpsimSpecies()))
    }

    private static func targets(_ id: SpeciesID, _ league: League) throws -> [TargetSet.Item] {
        try #require(BundledTargets(species: gopvpsimSpecies())).targets[id]?.items(in: league) ?? []
    }

    /// Headings, ranks and wins as the site and the published files have them.
    @Test func factsLikeTheSite() throws {
        let expected: BuildGoldens = try golden("build_groups")
        let dives = ["azumarill-great-league": Fixture.azumarill, "minior-core-only-great-league": Fixture.minior,
                     "shadow-talonflame-ultra-league": Fixture.talonflame]
        for (name, golden) in expected.pages {
            let page = buildPage(name), dive = try dives[name].map(dive)
            for preset in BuildPreset.allCases {
                let result = try Self.recommend(Self.copies(golden.copies.map(\.ivs)), page, preset, dive: dive)
                #expect(result.diveUse == (dive == nil ? .notGiven : .used))
                #expect(result.verdicts.count == golden.copies.count)
                let total = page.builds.opponents * [.allShields: 9, .evenShields: 3, .oneShield: 1][preset]!
                for copy in golden.copies {
                    let verdict = try #require(result.verdicts.first { $0.copy.ivs == IVs(copy.ivs) })
                    let label: Comment = "\(name) \(preset) \(copy.ivs)"
                    let heading = golden.presets[preset.rawValue]!.headings[IVs(copy.ivs).index]
                    #expect(verdict.placement?.heading == heading, label)
                    #expect(verdict.rank == copy.rank, label)
                    #expect(verdict.record?.wins == (dive == nil ? nil : copy.wins[preset.rawValue]), label)
                    #expect(verdict.record.map { $0.total == total } ?? true, label)
                }
                guard let dive else { continue }
                for build in page.builds.presets[preset]!.builds {  // what the page itself says
                    let record = BuildRecommendation.record(of: build.best.ivs, in: dive, preset)
                    #expect(record?.wins == build.best.wins && record?.total == build.best.total)
                }
            }
        }
    }

    // MARK: Order

    @Test func tiers() {
        #expect(BuildTier.allCases == [.primary, .fork, .rankOne, .wide, .family, .outside])
        #expect(BuildTier.allCases.filter(\.isBuild) == [.primary, .fork, .rankOne])
        // pogodives.com lists the builds in this order, and Build 1 wide last.
        for page in buildPages {
            for builds in page.builds.presets.values {
                let tiers = builds.builds.map { BuildTier($0.role).rawValue }
                #expect(tiers == tiers.sorted(), "\(page.builds.page)")
            }
        }
    }

    /// On pages of every kind, with made-up copies: all that `OrderedPage.violations` looks at, with average scores, with wins alone
    /// and with neither. And the order does not depend on that of the copies.
    @Test func everyPageHolds() throws {
        var random = SeededGenerator(seed: 7)
        let table = try gopvpsimSpecies(), dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: table))
        var tiers: Set<BuildTier> = [], reasons: Set<BuildReason> = [], kinds: Set<BuildAnswer.Row.Kind> = [], headlines: Set<String> = []
        for (index, page) in buildPages.enumerated() where index % 12 == 0 || page.id.rawValue.contains("mega") {
            let species = try #require(table[page.id]), builds = page.builds
            let engine = VerdictEngine(species: table, dex: dex, league: page.league, bestBuddy: false, sources: [TargetSource(BundledTargets(species: table)!)])
            let (core, averages) = try AppFiles.dive(builds, in: page.league)
            let base = species.temporary.flatMap { table[$0.base] } ?? species
            for count in [1, 2, 14] {
                var ivs = (0..<count).map { _ in IVs.all.randomElement(using: &random)! }
                if count > 2 {
                    ivs += builds.presets[.allShields]!.families.compactMap { family in IVs.all.first(where: family.spreads.contains) }
                    ivs += builds.presets[.allShields]!.builds.map(\.best.ivs) + [ivs[0], ivs[0]]  // and one spread three times
                }
                let owned = ivs.enumerated().map { offset, ivs -> OwnedCopy in
                    let built = IVMath.stats(species.base, ivs, maxLevel: 50, maxCP: page.league.maxCP, shadow: species.isShadow)?.level ?? 1
                    let level = [1, 20, built, max(1, built - 3), .nan, 51][(offset + index) % 6]
                    let cp = CPMultiplier.table.first { $0.level == level }.map { IVMath.cp(base.base, ivs, at: $0) } ?? 0
                    return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(name: base.unshadowedName, form: "", cp: cp, ivs: ivs, level: level,
                                                                                    isShadow: base.isShadow, isLucky: offset % 5 == 1, gender: nil))
                }
                for (core, averages) in [(core, averages), (core, nil), (nil, nil)] as [(DiveCore?, DiveAverages?)] {
                    func make(_ owned: [OwnedCopy]) throws -> OrderedPage {
                        try OrderedPage(engine, page.id, owned, builds: builds, vintage: bundledBuilds.vintage, core: core, averages: averages, table: table)
                    }
                    let made = try make(owned), again = try make(owned.shuffled(using: &random)), found = made.violations()
                    #expect(found.isEmpty, "\(found.prefix(3))")
                    for (preset, order) in made.ranking.orders {
                        #expect(order.verdicts.map(\.id) == again.ranking.orders[preset]!.verdicts.map(\.id))
                        for verdict in order.verdicts {
                            reasons.formUnion(verdict.reasons)
                            verdict.placement.map { _ = tiers.insert($0.tier) }
                        }
                        kinds.formUnion(made.answer(preset)!.rows.map(\.kind))
                        headlines.insert(String(made.answer(preset)!.headline.prefix { $0 != ":" && !$0.isNumber }))
                    }
                }
            }
        }
        #expect(tiers == Set(BuildTier.allCases) && kinds.isSuperset(of: [.score, .wins, .ivRank, .moreWins, .which, .cost, .ready, .shields]), "\(kinds)")
        #expect(headlines.isSuperset(of: ["Your best by score", "Your best by wins", "Your best by IV rank", "Your one copy"]) && headlines.contains { $0.hasPrefix("Tied for your best by ") }, "\(headlines)")
        #expect(reasons.isSuperset(of: [.tied, .needsPowerUp, .levelUnknown, .tooHighForLeague, .inBuild, .notInBuild]))
    }

    /// A copy in no build comes before one in Build 1 if it scores higher, and without scores if it wins more. Then rank.
    @Test func scoreThenWinsThenRank() throws {
        let page = buildPages.first { $0.id.rawValue == "talonflame_shadow" && $0.league == .ultra }!, (dive, averages) = try AppFiles.dive(page.builds, in: .ultra)
        let builds = try #require(page.builds.presets[.allShields])
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: dive, .allShields)!.wins }
        func score(_ ivs: IVs) -> Int { averages.mean(of: ivs, .allShields)!.sum }
        let members = IVs.all.filter { builds.placement(of: $0).tier == .primary }, others = IVs.all.filter { !builds.placement(of: $0).tier.isBuild }
        let low = members.min { score($0) < score($1) }!, high = others.max { score($0) < score($1) }!
        #expect(score(high) > score(low))
        func order(_ list: [IVs], _ dive: DiveCore?, _ averages: DiveAverages?) throws -> BuildRecommendation {
            try Self.recommend(list.map { DiveCopy(id: $0.text, ivs: $0) }, page, .allShields, dive: dive, averages: averages)
        }
        #expect(try order([low, high], dive, averages).verdicts.map(\.copy.ivs) == [high, low])

        // One that wins less, but scores higher.
        let sample = stride(from: 0, to: 4096, by: 41).map { IVs.all[$0] }
        let pair = try #require(sample.lazy.flatMap { a in sample.lazy.map { (a, $0) } }.first { wins($0) < wins($1) && score($0) > score($1) })
        let byScore = try order([pair.0, pair.1], dive, averages), byWins = try order([pair.0, pair.1], dive, nil), byRank = try order([pair.0, pair.1], nil, nil)
        #expect(byScore.first?.copy.ivs == pair.0 && byScore.mostWins?.copy.ivs == pair.1 && byScore.mode == .score)
        #expect(byWins.first?.copy.ivs == pair.1 && byWins.mostWins == nil && byWins.mode == .wins)
        #expect(byRank.mode == .ivRank && byRank.verdicts[0].rank! < byRank.verdicts[1].rank! && byRank.verdicts.allSatisfy { $0.record == nil && $0.score == nil })
        // Averages without the dive that they are of are not used.
        #expect(try order([pair.0, pair.1], nil, averages).mode == .ivRank)
    }

    /// Equal in what they are ranked by: the one that takes less stardust is listed first, and both are in the same place.
    @Test func ties() throws {
        let page = buildPage("azumarill-great-league"), dive = try dive(Fixture.azumarill)
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: dive, .allShields)!.wins }
        let a = IVs(0, 15, 15)!, b = try #require(IVs.all.first { $0 != a && wins($0) == wins(a) })
        let copies = [DiveCopy(id: "a", ivs: a, level: 10), DiveCopy(id: "b", ivs: b, level: 30), DiveCopy(id: "c", ivs: b), DiveCopy(id: "d", ivs: b, level: 25)]
        let order = try Self.recommend(copies, page, .allShields, dive: dive)
        #expect(order.verdicts.map(\.id) == ["b", "d", "a", "c"] && order.verdicts.allSatisfy { $0.place == 1 && $0.reasons.contains(.tied) })
        #expect(order.tops == [b, a] && order.isTie)
        // The same IVs are no tie.
        let same = try Self.recommend([DiveCopy(id: "x", ivs: a, level: 10), DiveCopy(id: "y", ivs: a, level: 20)], page, .allShields, dive: dive)
        #expect(same.verdicts.map(\.id) == ["y", "x"] && !same.isTie && same.verdicts.allSatisfy { $0.place == 1 && !$0.reasons.contains(.tied) })
    }

    /// The first rows, and those that the card names.
    @Test func shortList() throws {
        let page = buildPages.first { $0.id.rawValue == "sableye_mega" }!, (dive, averages) = try AppFiles.dive(page.builds, in: .great)
        let ivs = stride(from: 3, to: 4096, by: 97).map { IVs.all[$0] }
        let copies = ivs.map { DiveCopy(id: $0.text, ivs: $0, level: 1) }
        #expect(try Self.recommend(Array(copies.prefix(6)), page, .allShields, dive: dive, averages: averages).shortList.count == 6)
        for preset in BuildPreset.allCases {
            let order = try Self.recommend(copies, page, preset, dive: dive, averages: averages), short = order.shortList
            #expect(short.prefix(5).map(\.id) == order.verdicts.prefix(5).map(\.id) && (5...7).contains(short.count))
            #expect(order.mostWins.map { most in short.contains { $0.id == most.id } } != false)
            #expect(short.compactMap(\.place) == short.compactMap(\.place).sorted())
        }
    }

    @Test func tooHigh() throws {
        let page = buildPage("azumarill-great-league")
        let result = try Self.recommend(
            [DiveCopy(id: "high", ivs: IVs(0, 11, 15)!, level: 47), DiveCopy(id: "low", ivs: IVs(15, 0, 0)!, level: 20),
             DiveCopy(id: "ready", ivs: IVs(0, 15, 15)!, level: 45.5), DiveCopy(id: "unknown", ivs: IVs(1, 1, 1)!)],
            page, .allShields, targets: Self.targets(page.id, .great))
        #expect(result.verdicts.last?.id == "high" && result.verdicts.last?.place == nil)
        #expect(result.best.map(\.id) == ["ready"])
        let reasons = Dictionary(uniqueKeysWithValues: result.verdicts.map { ($0.id, Set($0.reasons)) })
        #expect(reasons["high"]!.contains(.tooHighForLeague) && reasons["low"]!.contains(.needsPowerUp))
        #expect(reasons["ready"]!.isDisjoint(with: [.needsPowerUp, .levelUnknown, .tooHighForLeague]))
        #expect(reasons["unknown"]!.contains(.levelUnknown))
        #expect(result.verdicts.last!.targets.allSatisfy { !$0.meetsStrictTarget && $0.misses == [.tooHigh] })
        #expect(try Self.recommend([DiveCopy(id: "high", ivs: IVs(0, 11, 15)!, level: 47)], page, .allShields)
            .best.isEmpty)
    }

    @Test func refusedDives() throws {
        let page = buildPage("azumarill-great-league"), two = Self.copies([[0, 11, 15], [0, 15, 15]])
        for file in [Fixture.talonflame, Fixture.azumarillBestBuddy, Fixture.hydreigonCup] {
            let result = try Self.recommend(two, page, .allShields, dive: dive(file))
            #expect(result.diveUse == .refused(.differentDive))
            #expect(result.verdicts.allSatisfy { $0.record == nil })
        }
        let mine = bundledBuilds.vintage, old = DiveStamps(engineHash: "old", gamemasterHash: mine.stamps.gamemasterHash)
        let other = BuildVintage(stamps: old, levelCap: 50)
        let result = try Self.recommend(two, page, .allShields, dive: dive(Fixture.azumarill), vintage: other)
        #expect(result.diveUse == .refused(.differentVintage(dive: mine.stamps, builds: old)))
        #expect(result.verdicts.allSatisfy { $0.record == nil })
        func with(_ moveset: DiveMoveset, _ page: BuildPage) -> BuildPage {
            let builds = page.builds
            return BuildPage(id: page.id, league: page.league, builds: SpeciesBuilds(
                diveSpecies: builds.diveSpecies, isShadow: builds.isShadow, moveset: moveset, page: builds.page,
                simulatedDate: builds.simulatedDate, opponents: builds.opponents, decisionMatchups: builds.decisionMatchups, presets: builds.presets))
        }
        #expect(try Self.recommend(two, with(DiveMoveset(label: "BUBBLE / PLAY_ROUGH"), page), .allShields,
                                   dive: dive(Fixture.azumarill)).diveUse == .refused(.differentDive))
        // Only the cup is wrong.
        let cup = try dive(Fixture.hydreigonCup)
        #expect(try Self.recommend(two, with(cup.moveset, buildPage("shadow-hydreigon-great-league")), .allShields,
                                   dive: cup).diveUse == .refused(.differentDive))
        // Of Minior's two dives, only its own goes with a page.
        let core = try dive(Fixture.minior), minior = with(core.moveset, buildPage("minior-core-great-league"))
        #expect(try Self.recommend(two, minior, .allShields, dive: core).diveUse
                == .refused(.differentDive))
    }

    /// Wins are left out for all copies if they are not known for each.
    @Test func incompleteDive() throws {
        let dive = try madeUpDive("good")  // five spreads, and only PvPoke's play
        let table = try #require(SpeciesTable(gamemaster: Data("""
        {"pokemon":[{"speciesId":"testmon","speciesName":"Testmon","baseStats":{"atk":100,"def":100,"hp":100}}]}
        """.utf8)))
        let result = try #require(BuildRecommendation(Self.copies([[0, 15, 15], [9, 9, 9]]),
                                                      as: SpeciesID(rawValue: "testmon"), in: .great,
                                                      preset: .allShields, builds: nil, vintage: nil, dive: dive,
                                                      species: table))
        #expect(result.diveUse == .refused(.missingResults) && result.verdicts.allSatisfy { $0.record == nil })
    }

    @Test func withoutBuilds() throws {
        let table = try gopvpsimSpecies(), id = SpeciesID(rawValue: "magikarp")
        let result = try #require(BuildRecommendation(Self.copies([[15, 15, 15], [0, 15, 15]]), as: id, in: .great,
                                                      preset: .allShields, builds: nil, vintage: nil, species: table))
        #expect(result.verdicts.allSatisfy { $0.reasons.contains(.noBuildsKnown) && $0.reasons.contains(.noStrictTargets)
            && $0.placement == nil })
        let twice = Self.copies([[1, 1, 1], [1, 1, 1]])
        #expect(BuildRecommendation(twice, as: id, in: .great, preset: .allShields, builds: nil, vintage: nil,
                                    species: table) == nil)
        #expect(BuildRecommendation([], as: SpeciesID(rawValue: "missingno"), in: .great, preset: .allShields,
                                    builds: nil, vintage: nil, species: table) == nil)
    }

    // MARK: Honesty

    /// Being in a build never makes a copy meet a strict target. For every bundled target of a species with
    /// builds: the verdict is `TargetChecker`'s, and a miss says by how much.
    @Test func buildsNeverMeetStrictTargets() throws {
        let table = try gopvpsimSpecies()
        var inBuildButMissing = 0, checked = 0, almostMet = 0
        for page in buildPages where !page.builds.isShadow || page.league == .ultra {
            let items = try Self.targets(page.id, page.league)
            guard !items.isEmpty else { continue }
            let checker = TargetChecker(species: table, league: page.league, maxLevel: page.league.maxLevel)
            let builds = try #require(page.builds.presets[.allShields])
            // Every build's best member, and a spread that meets each target if there is one.
            var ivs = builds.builds.map(\.best.ivs)
            let qualifying = items.map { item in
                item.target.map { Set(checker.qualifying($0, for: page.id).map(\.ivs)) } ?? []
            }
            ivs += qualifying.compactMap { set in set.min { $0.index < $1.index } }
            // And some that only just miss one.
            for (item, met) in zip(items, qualifying) {
                guard var easier = item.target else { continue }
                easier.attack -= 0.5
                easier.defense -= 0.5
                easier.stamina -= 1
                let almost = checker.qualifying(easier, for: page.id).map(\.ivs).filter { !met.contains($0) }
                almostMet += almost.count
                ivs += almost.prefix(5)
            }
            ivs = Set(ivs).sorted { $0.index < $1.index }
            let copies = ivs.enumerated().map { DiveCopy(id: "\($0)", ivs: $1, level: 1) }
            let result = try Self.recommend(copies, page, .allShields, targets: items)
            for verdict in result.verdicts {
                #expect(verdict.targets.map(\.strictTarget.name) == items.map(\.name))
                for (target, set) in zip(verdict.targets, qualifying) {
                    let label: Comment = "\(page.builds.page) \(target.strictTarget.name) \(verdict.copy.ivs)"
                    checked += 1
                    #expect(target.strictTarget.reachability.qualifying == set.count, label)
                    #expect(target.meetsStrictTarget == set.contains(verdict.copy.ivs), label)
                    #expect(target.misses.isEmpty == target.meetsStrictTarget, label)
                    for miss in target.misses {
                        switch miss {
                        case .attack(let needs, let has), .defense(let needs, let has), .stamina(let needs, let has):
                            #expect(needs > has, label)
                        case .rank(let needs, let has): #expect(has.map { $0 > needs } ?? true, label)
                        case .notListed: break
                        case .tooHigh: Issue.record(label)
                        }
                    }
                }
                let isInBuild = verdict.reasons.contains(.inBuild)
                #expect(verdict.reasons.contains(.meetsStrictTarget) == verdict.meetsStrictTarget)
                #expect(verdict.reasons.contains(.missesEveryStrictTarget) == !verdict.meetsStrictTarget)
                if isInBuild && !verdict.meetsStrictTarget { inBuildButMissing += 1 }
            }
        }
        #expect(checked > 500 && inBuildButMissing > 20 && almostMet > 100)  // the case this is about does occur
    }

    @Test func missesOfEveryKind() throws {
        let table = try gopvpsimSpecies(), id = SpeciesID(rawValue: "azumarill")
        let json = """
        {"attack": {"attack": 200}, "defense": {"defense": 200}, "stamina": {"stamina": 300}, "rank": {"onlytop": 1},
         "listed": {"ivs": [[15, 15, 15]]}, "any": {}, "both": {"attack": 200, "onlytop": 11}, "broken": {"attack": "x"}}
        """
        let items = try #require(TargetSet(stored: "{\"Azumarill\": {\"Great\": \(json)}}", species: table))[id]!
            .items(in: .great)!
        let checker = TargetChecker(species: table, league: .great, maxLevel: 50)
        let strict = try #require(StrictTargets(items, for: id, checker: checker))
        #expect(strict.targets.map(\.reachability.qualifying) == [0, 0, 0, 1, 1, 4096, 0])
        let stats = IVMath.stats(table[id]!.base, IVs(0, 11, 15)!, maxLevel: 50, maxCP: 1500, shadow: false)!.stats
        let verdicts = strict.verdicts(for: IVs(0, 11, 15)!)
        #expect(verdicts.map(\.misses) == [
            [.attack(needs: 200, has: stats.attack)], [.defense(needs: 200, has: stats.defense)],
            [.stamina(needs: 300, has: Double(stats.stamina))], [.rank(needs: 1, has: 11)], [.notListed], [],
            [.attack(needs: 200, has: stats.attack)],  // rank 11 is good enough
        ])
        #expect(verdicts.map(\.meetsStrictTarget) == [false, false, false, false, false, true, false])
        #expect(strict.verdicts(for: IVs(0, 15, 15)!)[3].meetsStrictTarget)
    }
}

/// SplitMix64: the same numbers on every run.
struct SeededGenerator: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
