@testable import BattleCore
import Foundation
import Testing

@Suite struct BuildRecommendationTests {
    private static func copies(_ list: [[Int]], level: Double? = nil) -> [DiveCopy] {
        list.map { DiveCopy(id: $0.map(String.init).joined(separator: "/"), ivs: IVs($0), level: level) }
    }

    private static func recommend(_ copies: [DiveCopy], _ page: BuildPage, _ preset: BuildPreset,
                                  targets: [TargetSet.Item] = [], dive: DiveCore? = nil,
                                  vintage: BuildVintage? = bundledBuilds.vintage) throws -> BuildRecommendation {
        try #require(BuildRecommendation(copies, as: page.id, in: page.league, preset: preset, builds: page.builds,
                                         vintage: vintage, targets: targets, dive: dive, species: gopvpsimSpecies()))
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
        #expect(BuildTier.allCases.sorted() == BuildTier.allCases)
        #expect(BuildTier.allCases.filter(\.isBuild) == [.primary, .fork, .rankOne])
        // pogodives.com lists the builds in this order, and Build 1 wide last.
        for page in buildPages {
            for builds in page.builds.presets.values {
                let tiers = builds.builds.map { BuildTier($0.role) }
                #expect(tiers == tiers.sorted(), "\(page.builds.page)")
            }
        }
    }

    /// A copy in Build 2 comes before one that only Build 1 wide holds, whatever their wins.
    @Test func wideIsNoBuild() throws {
        var seen = 0
        for page in buildPages {
            let builds = try #require(page.builds.presets[.allShields])
            func first(_ tier: BuildTier) -> IVs? { IVs.all.first { builds.placement(of: $0).tier == tier } }
            guard let fork = first(.fork) ?? first(.rankOne), let wide = first(.wide) else { continue }
            let result = try Self.recommend([DiveCopy(id: "wide", ivs: wide), DiveCopy(id: "fork", ivs: fork)], page, .allShields)
            #expect(result.verdicts.map(\.id) == ["fork", "wide"])
            #expect(result.verdicts[1].reasons.contains(.inWideBuildOnly) && !result.verdicts[1].reasons.contains(.inBuild))
            seen += 1
        }
        #expect(seen > 20)
    }

    /// For every page: the order follows build, wins and stat product; it is the same for every input order;
    /// and copies share a place exactly when nothing separates them.
    @Test func orderIsTotalAndDeterministic() throws {
        var random = SeededGenerator(seed: 7)
        let table = try gopvpsimSpecies()
        var tiersSeen: Set<BuildTier> = [], reasonsSeen: Set<BuildReason> = []
        let dives = try [Fixture.azumarill, Fixture.talonflame].map(dive)
        for (index, page) in buildPages.enumerated() {
            let base = try #require(table[page.id]).base
            var ivs = (0..<12).map { _ in IVs.all.randomElement(using: &random)! }
            let families = page.builds.presets[.allShields]!.families
            ivs += families.compactMap { family in IVs.all.first(where: family.spreads.contains) }
            ivs.append(ivs[0])  // the same spread twice
            let copies = ivs.enumerated().map { DiveCopy(id: "\($0)", ivs: $1, level: $0 % 5 == 4 ? 51 : 1) }
            let dive = dives.first { $0.league == page.league
                && table.id(species: $0.species, shadow: $0.isShadow) == page.id }
            // One preset a page, to save time, but all for the pages with a dive.
            for (number, preset) in BuildPreset.allCases.enumerated() where dive != nil || index % 3 == number {
                let result = try Self.recommend(copies, page, preset, dive: dive)
                let again = try Self.recommend(copies.shuffled(using: &random), page, preset, dive: dive)
                let places = Dictionary(uniqueKeysWithValues: result.verdicts.map { ($0.id, $0.place) })
                #expect(places == Dictionary(uniqueKeysWithValues: again.verdicts.map { ($0.id, $0.place) }))
                #expect(places.count == copies.count)

                func key(_ verdict: BuildRecommendation.Verdict) -> [Double] {
                    let stats = IVMath.comparisonStats(species: page.id, base, verdict.copy.ivs, maxLevel: 50,
                                                       maxCP: page.league.maxCP, shadow: page.builds.isShadow)
                    return [Double(verdict.placement!.tier.rawValue), -Double(verdict.record?.wins ?? 0),
                            -stats!.stats.product]
                }
                let usable = result.verdicts.filter { $0.place != nil }
                #expect(result.verdicts.prefix(usable.count).allSatisfy { $0.place != nil })
                for verdict in usable {
                    let mine = key(verdict)
                    let ahead = usable.count { key($0).lexicographicallyPrecedes(mine) }
                    #expect(verdict.place == ahead + 1, "\(page.builds.page) \(preset)")
                    let twins = usable.count { key($0) == mine }
                    #expect(verdict.reasons.contains(.tied) == (twins > 1))
                    if let next = usable.first(where: { mine.lexicographicallyPrecedes(key($0)) }), twins == 1 {
                        let differs = zip(mine, key(next)).enumerated().first { $0.element.0 != $0.element.1 }!.offset
                        let reason: BuildReason = [.aheadByBuild, .aheadByWins, .aheadByStatProduct][differs]
                        #expect(verdict.reasons.last == reason)
                    }
                    tiersSeen.insert(verdict.placement!.tier)
                }
                for verdict in result.verdicts { reasonsSeen.formUnion(verdict.reasons) }
            }
        }
        #expect(tiersSeen == Set(BuildTier.allCases))
        #expect(reasonsSeen.isSuperset(of: [.aheadByBuild, .aheadByWins, .aheadByStatProduct, .tied, .needsPowerUp,
                                            .tooHighForLeague, .inBuild, .inWideBuildOnly, .inFamilyOnly, .inNoBuild]))
    }

    /// A copy in Build 1 comes before one that wins more, and wins come before rank.
    @Test func buildThenWinsThenRank() throws {
        let page = buildPage("shadow-talonflame-ultra-league"), dive = try dive(Fixture.talonflame)
        let builds = try #require(page.builds.presets[.allShields])
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: dive, .allShields)!.wins }
        let members = IVs.all.filter { builds.placement(of: $0).tier == .primary }
        let others = IVs.all.filter { builds.placement(of: $0).tier != .primary }
        let worst = members.min { wins($0) < wins($1) }!, best = others.max { wins($0) < wins($1) }!
        #expect(wins(best) > wins(worst))
        let result = try Self.recommend([DiveCopy(id: "outside", ivs: best), DiveCopy(id: "member", ivs: worst)],
                                        page, .allShields, dive: dive)
        #expect(result.verdicts.map(\.id) == ["member", "outside"])
        #expect(result.verdicts[0].reasons.contains(.aheadByBuild))

        // Two members, of which the lower ranked wins more.
        let ranks = Dictionary(uniqueKeysWithValues: dive.spreads.map { ($0.ivs, $0.rank) })
        let pair = try #require(members.lazy.flatMap { a in members.lazy.map { (a, $0) } }
            .first { wins($0) > wins($1) && ranks[$0]! > ranks[$1]! })
        let two = [DiveCopy(id: "rank", ivs: pair.1), DiveCopy(id: "wins", ivs: pair.0)]
        let byWins = try Self.recommend(two, page, .allShields, dive: dive)
        #expect(byWins.verdicts.map(\.id) == ["wins", "rank"])
        #expect(byWins.verdicts[0].reasons.contains(.aheadByWins))
        let byRank = try Self.recommend(two, page, .allShields)
        #expect(byRank.verdicts.map(\.id) == ["rank", "wins"] && byRank.verdicts.allSatisfy { $0.record == nil })
        #expect(byRank.verdicts[0].reasons.contains(.aheadByStatProduct))
    }

    /// Two copies with the same stats once built are a tie, although `RankTable` gives them different ranks.
    @Test func tooCloseToCall() throws {
        let page = buildPage("azumarill-great-league")
        let base = try #require(try gopvpsimSpecies()[page.id]).base
        let builds = try #require(page.builds.presets[.allShields])
        var first: [StatTriple: IVs] = [:]
        var pair: (IVs, IVs)?
        for ivs in IVs.all where pair == nil {
            let stats = IVMath.stats(base, ivs, maxLevel: 50, maxCP: 1500, shadow: false)!.stats
            if let twin = first[stats], builds.placement(of: twin).tier == builds.placement(of: ivs).tier {
                pair = (twin, ivs)
            }
            first[stats] = ivs
        }
        let (a, b) = try #require(pair)
        let result = try Self.recommend([DiveCopy(id: "b", ivs: b), DiveCopy(id: "a", ivs: a)], page, .allShields)
        #expect(result.isTooCloseToCall && result.best.map(\.id) == ["b", "a"])
        #expect(result.verdicts.allSatisfy { $0.reasons.contains(.tied) })
        #expect(result.verdicts[0].rank != result.verdicts[1].rank)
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
        let other = BuildVintage(stamps: old, gopvpsimCommit: "", rankingsDate: "", renderedDate: "", levelCap: 50)
        let result = try Self.recommend(two, page, .allShields, dive: dive(Fixture.azumarill), vintage: other)
        #expect(result.diveUse == .refused(.differentVintage(dive: mine.stamps, builds: old)))
        #expect(result.verdicts.allSatisfy { $0.record == nil })
        func with(_ moveset: DiveMoveset, _ page: BuildPage) -> BuildPage {
            let builds = page.builds
            return BuildPage(id: page.id, league: page.league, builds: SpeciesBuilds(
                diveSpecies: builds.diveSpecies, isShadow: builds.isShadow, moveset: moveset, page: builds.page,
                opponents: builds.opponents, decisionMatchups: builds.decisionMatchups, presets: builds.presets))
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
private struct SeededGenerator: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
