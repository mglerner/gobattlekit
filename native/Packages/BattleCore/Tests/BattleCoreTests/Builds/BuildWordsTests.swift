@testable import BattleCore
import Foundation
import Testing

@Suite struct BuildWordsTests {
    /// A recommendation with `VerdictEngine`'s answers beside it, as the Pokemon page has them.
    private struct Case {
        let recommendation: BuildRecommendation
        let checks: [String: CopyVerdict]
        let species: String
        let league: League

        var words: BuildWords { BuildWords(recommendation, species: species, league: league, checks: checks) }
        var answer: BuildAnswer? { BuildAnswer(recommendation, species: species, league: league, checks: checks) }
        subscript(ivs: String) -> BuildRecommendation.Verdict { recommendation.verdicts.first { $0.copy.ivs.text == ivs }! }
    }

    private static let table = try! gopvpsimSpecies()
    private static let engines: [League: VerdictEngine] = {
        let dex = DexNumbers(gamemaster: try! goldenData("gopvpsim_gamemaster"), species: table)!
        let source = TargetSource(BundledTargets(species: table)!)
        return Dictionary(uniqueKeysWithValues: League.allCases.map {
            ($0, VerdictEngine(species: table, dex: dex, league: $0, bestBuddy: false, sources: [source]))
        })
    }()

    /// Copies as "0/14/8" or, with a level, "0/14/8@20", or of what evolves into it, "Marill 0/14/8@20".
    private func make(_ id: String, _ league: League = .great, _ preset: BuildPreset = .allShields, dive: DiveCore? = nil,
                      averages: DiveAverages? = nil, withBuilds: Bool = true, copies: [String]) throws -> Case {
        let id = SpeciesID(rawValue: id), species = try #require(Self.table[id])
        let owned = copies.map { text -> OwnedCopy in
            let words = text.split(separator: " "), name = words.count > 1 ? String(words[0]) : species.name
            let species = Self.table[Self.table.id(named: name)!]!
            let parts = words.last!.split(separator: "@"), ivs = parts[0].split(separator: "/").map { Int($0)! }
            let level = parts.count > 1 ? Double(parts[1])! : 1
            let known = CPMultiplier.table.first { $0.level == level }
            return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(
                species: species.name, cp: known.map { IVMath.cp(species.base, IVs(ivs), at: $0) } ?? 0, ivs: IVs(ivs), level: level))
        }
        let verdict = try #require(Self.engines[league]!.verdict(for: id, copies: owned))
        let list = verdict.copies.map(\.diveCopy), states = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, CopyState($0)) })
        let recommendation = try #require(BuildRecommendation(
            list, states, as: id, in: league, preset: preset, builds: withBuilds ? bundledBuilds.builds(for: id, in: league) : nil,
            vintage: bundledBuilds.vintage, dive: dive, averages: averages, species: Self.table))
        return Case(recommendation: recommendation,
                    checks: Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.copy.uid.uuidString, $0) }),
                    species: species.name, league: league)
    }

    /// The first spread, in the order of `IVs.all`, that is placed there.
    private func spread(_ tier: BuildTier, of id: String, _ league: League = .great, _ preset: BuildPreset = .allShields,
                        skip: Int = 0) throws -> String {
        let builds = try #require(bundledBuilds.builds(for: SpeciesID(rawValue: id), in: league)?.presets[preset])
        return try #require(IVs.all.lazy.filter { builds.placement(of: $0).tier == tier }.dropFirst(skip).first).text
    }

    /// What the game shows.
    private func cp(_ species: String, _ ivs: String, _ level: Double) -> Int {
        IVMath.cp(Self.table[Self.table.id(named: species)!]!.base, IVs(ivs.split(separator: "/").map { Int($0)! }), at: CPMultiplier.table.first { $0.level == level }!)
    }

    // MARK: The card

    private static let mega = Result { try AppFiles.dive(buildPages.first { $0.id.rawValue == "sableye_mega" }!.builds, in: .great) }

    /// The four Sableye of the app's `builds` fixture, as Mega Sableye: by average score, and by wins alone.
    @Test func theCard() throws {
        let (dive, averages) = try Self.mega.get(), copies = ["Sableye 0/14/11@51", "Sableye 1/14/14@40", "Sableye 14/3/8@25", "Sableye 4/15/14@20"]
        let page = try make("sableye_mega", dive: dive, averages: averages, copies: copies), card = try #require(page.answer)
        #expect(card.spoken == """
            Of your 4 copies, all shields. Your best by score: 14/3/8. Average score 525.9, number 216 of 4096 IV spreads. \
            Wins 330 of 603 simulated battles and ties 3. Now Sableye, 981 CP, level 25. Level 25 to 28.5, for 1495 CP as Sableye (Mega): 29,500 stardust and 26 candy. \
            No power-up: 0/14/11 (1501 CP now), score rank #669, 4 fewer wins. With 1v1: 0/14/11 (1501 CP now) is best. It misses all 4 targets.
            """)
        #expect(card.rows.map { "\($0.label): \($0.value)" } == ["Score: 525.9 avg, #216 of 4096", "Wins: 330 of 603", "Now: Sableye, 981 CP, level 25", "Cost: Level 25 to 28.5: 29,500 stardust, 26 candy",
                                                                "No power-up: 0/14/11 (1501 CP now): score rank #669, 4 fewer wins", "Other shields: With 1v1: 0/14/11 (1501 CP now) is best.", "Targets: 0 of 4 met"])
        let wins = try #require(try make("sableye_mega", dive: dive, copies: copies).answer)
        #expect(wins.eyebrow == "Of your 4 copies, all shields" && wins.headline == "Your best by wins: 14/3/8." && wins.placement != nil && wins.placement?.chip == nil)
        #expect(wins.rows.map { "\($0.label): \($0.value)" } == ["Wins: 330 of 603", "Now: Sableye, 981 CP, level 25", "Cost: Level 25 to 28.5: 29,500 stardust, 26 candy",
                                                                "No power-up: 0/14/11 (1501 CP now): 4 fewer wins", "Other shields: With 1v1: 0/14/11 (1501 CP now) is best.", "Targets: 0 of 4 met"])
        #expect(wins[.cost]!.spoken == "Level 25 to 28.5, for 1495 CP as Sableye (Mega): 29,500 stardust and 26 candy.")
        let none = try #require(try make("sableye_mega", copies: copies).answer)
        #expect(none.eyebrow == "Of your 4 copies" && none.rows.map(\.kind) == [.ivRank, .now, .cost, .targets] && none.headline.hasPrefix("Your best by IV rank: "))
    }

    @Test func tooHighNote() throws {
        #expect(try make("azumarill", copies: ["0/15/15@20", "15/15/15@50"]).words.tooHighNote == "1 fits; 1 is over 1500 CP or above level 50 and comes last.")
        #expect(try make("azumarill", copies: ["0/15/15@20"]).words.tooHighNote == nil)
        #expect(try make("azumarill", copies: ["15/15/15@50"]).words.tooHighNote == nil)
    }

    /// One copy is not compared with anything.
    @Test func oneCopy() throws {
        let (mega, averages) = try Self.mega.get()
        for (level, last) in [("20", "Cost: Level 20 to 29: "), ("51", "Cost: None: level 51, plays at 29"), ("nan", "Level: Unknown; plays at 29 at most")] {
            let card = try #require(try make("sableye_mega", dive: mega, averages: averages, copies: ["Sableye 4/15/14@\(level)"]).answer)
            #expect(card.eyebrow == "All shields" && card.headline == "Your one copy: 4/15/14." && card.rows.map(\.kind) == [.score, .wins, .now, .cost, .targets])
            #expect("\(card.rows[3].label): \(card.rows[3].value)".hasPrefix(last), "\(card.rows[3])")
            #expect(card[.now]!.value == (level == "nan" ? "Sableye, CP and level not known" : "Sableye, \(cp("Sableye", "4/15/14", Double(level)!)) CP, level \(level)"))
            #expect(card[.now]!.spoken.hasPrefix("Now ") == (level != "nan"))
        }
        let one = try #require(try make("azumarill", dive: dive(Fixture.azumarill), copies: ["0/15/15@20", "15/15/15@50"]).answer)
        #expect(one.eyebrow == "All shields" && one.headline == "The one copy that fits: 0/15/15.")
        // No comparison with others, nor a word of them.
        #expect(!one.spoken.contains("best") && !one.spoken.contains("Other"))
    }

    // MARK: Every reason

    @Test func placement() throws {
        let primary = try spread(.primary, of: "medicham"), wide = try spread(.wide, of: "medicham")
        let bulk = try spread(.rankOne, of: "medicham"), outside = try spread(.outside, of: "medicham")
        let a = try make("medicham", copies: [primary, wide, bulk, outside])
        #expect(a.words.text(.inBuild, about: a[primary]) == "It is in Build 1 (all shields).")
        #expect(a.words.text(.inBuild, about: a[bulk]) == "It is in Build 3 (all shields).")
        // A region around a build is not one, and nothing says "near".
        for none in [wide, outside] {
            #expect(a.words.text(.notInBuild, about: a[none]) == "It is not in a build (all shields).")
            #expect(a[none].placement!.note == "Not in a build.")
        }
        #expect([primary, bulk].allSatisfy { a[$0].placement!.note == nil })
        let page = try #require(buildPages.first { $0.builds.presets[.allShields]?.families.isEmpty == false && $0.league == .great })
        #expect(a.words.text(.inBuild, about: a[outside]) == nil)  // never what is not so
        #expect([primary, wide, bulk, outside].map { a[$0].placement!.chip }
                == ["Build 1", nil, "Build 3", nil])
        let even = try make("medicham", .great, .evenShields, copies: [try spread(.primary, of: "medicham", .great, .evenShields)])
        #expect(even.words.text(.inBuild, about: even.recommendation.verdicts[0])!.contains(/^It is in Build 1( and Build \d)* \(even shields\)\.$/))
        #expect(even.answer!.spokenTitle.contains(/\ In Build 1(, \d)*\.$/))

        let member = try make(page.id.rawValue, copies: [try spread(.family, of: page.id.rawValue)])
        #expect(member.words.text(.notInBuild, about: member.recommendation.verdicts[0]) == "It is not in a build (all shields).")
        #expect(!member.answer!.spokenTitle.contains("uild"))

        let none = try make("baxcalibur", .ultra, copies: ["1/15/15", "15/15/15"])
        #expect(none.words.text(.noBuildsKnown, about: none["1/15/15"]) == "The app has no builds for Baxcalibur in Ultra League.")
        #expect(none.answer!.headline == "Your best by IV rank: 1/15/15.")
    }

    @Test func levels() throws {
        let a = try make("azumarill", copies: ["0/15/15@20", "15/15/15@50", "8/15/15@nan", "0/14/15@51", "15/0/0@nan"])
        #expect(a.words.levelFact(a["0/15/15"]) == "Level 20 to 45.5, for 1499 CP.")
        #expect(a.words.cost(a["0/15/15"]) == "Level 20 to 45.5, for 1499 CP: \(PowerUpCost(from: 20, to: 45.5)!.text).")
        #expect(a.words.text(.tooHighForLeague, about: a["15/15/15"])!.hasSuffix(" CP. The limit is 1500."))
        #expect(a.words.text(.tooHighForLeague, about: a["0/14/15"]) == "It already has 1597 CP. The limit is 1500.")
        // Without a CP: a miss is one at any level, a hit only if the copy is not past the cap.
        #expect(a.words.strictReason(a["15/0/0"]) == nil)
        #expect(a.words.mayMeet(a["15/0/0"]) == "It may meet 1 of 4 targets, if it still fits 1500 CP.")
        #expect(a.words.strictShort(a["15/0/0"]) == "May meet 1 of 4 targets")
        #expect(a.words.strictReason(a["8/15/15"]) == .missesEveryStrictTarget)
        // A best buddy under the CP cap fits the league, though not this order.
        let buddy = try make("medicham", copies: ["0/14/14@51"])
        #expect(buddy.answer!.headline == "Your one copy, 0/14/14, is a best buddy.")
        #expect(buddy.answer!.details.count == 2 && ["It m", "Its"].contains { buddy.answer!.details[1].hasPrefix($0) })
        #expect(buddy.words.text(.tooHighForLeague, about: buddy["0/14/14"])
                == "It is level 51, which only a best buddy reaches. The order here is for level 50.")
        #expect(a.words.text(.levelUnknown, about: a["8/15/15"])!.hasPrefix("Its level is unknown. It fits only if it is not above level "))
        // Whether it fits at all is not known, so the headline does not promise it.
        #expect(try make("azumarill", copies: ["0/15/15@nan", "15/0/0@20"]).answer!.headline == "Your best by IV rank: 0/15/15, if it still fits 1500 CP.")
        #expect(try make("azumarill", copies: ["0/15/15@20", "15/0/0@nan"]).answer!.headline == "Your best by IV rank: 0/15/15.")
        #expect(try make("azumarill", copies: ["0/15/15@45.5", "15/0/0@nan"]).answer!.headline == "Your best by IV rank: 0/15/15.")
        // A Marill at level 50 is nowhere near 1500 CP itself.
        let marill = try make("azumarill", copies: ["Marill 15/15/15@50"])
        let text = try #require(marill.words.text(.tooHighForLeague, about: marill["15/15/15"]))
        #expect(text.hasPrefix("As Azumarill it would have ") && text.hasSuffix(" CP. The limit is 1500.") && !text.contains("already"))
        let high = try make("azumarill", copies: ["15/15/15@50", "14/15/15@50"])
        #expect(high.answer!.headline == "None of your 2 copies fits Great League.")
        let one = try make("azumarill", copies: ["15/15/15@50"])
        #expect(one.answer!.headline == "Your one copy, 15/15/15, is too high for Great League.")
        #expect(try make("azumarill", copies: []).answer == nil)
    }

    /// Every limit, count and name is that of Ultra League.
    @Test func ultra() throws {
        let talonflame = try dive(Fixture.talonflame), id = "talonflame_shadow"
        let primary = try spread(.primary, of: id, .ultra), wide = try spread(.wide, of: id, .ultra), outside = try spread(.outside, of: id, .ultra)
        let a = try make(id, .ultra, dive: talonflame, copies: [primary + "@25", wide + "@25", outside + "@25"])
        #expect(a.recommendation.diveUse == .used)
        #expect(a.answer!.headline.hasPrefix("Your best by wins: ") && a.words.text(.inBuild, about: a[primary]) == "It is in Build 1 (all shields).")
        let record = try #require(a[primary].record)
        #expect(record.total == 76 * 9 && a.words.standing(a[primary]).hasPrefix("It wins \(record.wins) of 684 simulated battles") && a.answer![.wins]!.value.hasSuffix(" of 684"))
        #expect(a[primary].built!.cp > 1500 && a[primary].built!.cp <= 2500 && a.words.cost(a[primary])!.contains(" for \(a[primary].built!.cp) CP: "))
        // Many species of this league stop at level 50, not at the limit: no word of the limit then.
        let capped = try make(id, .ultra, dive: talonflame, copies: ["15/15/15@50"])
        #expect(capped.answer!.headline == "Your one copy: 15/15/15." && !capped.answer!.spoken.contains("limit"))
        let high = try make("florges", .ultra, copies: ["15/15/15@50"])
        #expect(high.answer!.headline == "Your one copy, 15/15/15, is too high for Ultra League.")
        #expect(high.words.text(.tooHighForLeague, about: high["15/15/15"])!.hasSuffix(" CP. The limit is 2500."))
        #expect(try make(id, .ultra, .evenShields, dive: talonflame, copies: [primary]).recommendation.verdicts[0].record!.total == 76 * 3)
        // A dive of one league counts for no copy in the other.
        #expect(try make(id, .great, dive: talonflame, copies: [primary]).recommendation.diveUse == .refused(.differentDive))
        #expect(try make("azumarill", .ultra, copies: ["0/15/15"]).answer!.details.contains("The app has no builds for Azumarill in Ultra League."))
        for reason in MissingWins.allCases {
            for text in [reason.sentence(species: "Talonflame", league: .ultra), reason.comparison(species: "Talonflame", league: .ultra)] {
                #expect(!text.contains("Great") && !text.contains("Master"))
            }
        }
        #expect(MissingWins.notPublished.sentence(species: "Medicham", league: .ultra) == "No battle results are published for Medicham in Ultra League. Copies are ordered by IV rank.")
    }

    /// By wins, with what it takes and the first copy that takes nothing.
    @Test func order() throws {
        let azumarill = try dive(Fixture.azumarill)
        func wins(_ ivs: String) -> Int { BuildRecommendation.record(of: IVs(ivs.split(separator: "/").map { Int($0)! }), in: azumarill, .allShields)!.wins }
        let made = try make("azumarill", dive: azumarill, copies: ["Marill 0/15/15@15", "12/10/9@39.5", "5/5/5@10"]), card = try #require(made.answer)
        let gap = wins("0/15/15") - wins("12/10/9"), shown = cp("Azumarill", "12/10/9", 39.5)
        try #require(gap > 0 && wins("0/15/15") > wins("5/5/5"))
        #expect(card.headline == "Your best by wins: 0/15/15." && card[.wins]!.value == "\(wins("0/15/15")) of 603" && card[.moreWins] == nil)
        #expect(card[.now]!.value == "Marill, \(cp("Marill", "0/15/15", 15)) CP, level 15, still to evolve" && card[.cost]!.value.hasPrefix("Level 15 to 45.5: ") && !card[.cost]!.value.contains(" and "))
        #expect(card[.ready]!.value == "12/10/9 (\(shown) CP now): \(gap) fewer wins" && card[.ready]!.spoken == "No power-up: 12/10/9 (\(shown) CP now), \(gap) fewer wins.")
        let ready = try #require(try make("azumarill", dive: azumarill, copies: ["0/15/15@45.5", "5/5/5@10"]).answer)
        #expect(ready.headline == "Your best by wins: 0/15/15." && ready[.cost]!.value == "None: already at level 45.5" && ready[.ready] == nil)
        // Two with the same IVs: the one with less to do.
        let twins = try #require(try make("azumarill", dive: azumarill, copies: ["0/15/15@15", "0/15/15@30", "5/5/5@10"]).answer)
        #expect(twins.headline == "Your best by wins: 0/15/15." && twins[.which]!.spoken == "Of your 2 with these IVs, the one at \(cp("Azumarill", "0/15/15", 30)) CP.")
        #expect(twins[.which]!.value == "The one at \(cp("Azumarill", "0/15/15", 30)) CP, of 2 with these IVs" && twins[.now]!.value == "\(cp("Azumarill", "0/15/15", 30)) CP, level 30")
        let three = try #require(try make("azumarill", dive: azumarill, copies: ["0/15/15@15", "0/15/15@30", "0/15/15@30"]).answer)
        #expect(three[.which]!.value == "One of the 2 at \(cp("Azumarill", "0/15/15", 30)) CP, of 3 with these IVs")
        #expect(try !make("azumarill", copies: ["0/15/15@20", "5/5/5@10"]).answer!.spoken.contains("wins"))
        #expect(!made.words.results(made["12/10/9"])!.contains("Average") && made.words.results(made["12/10/9"])!.hasSuffix(", \(gap) fewer than your best."))
    }

    @Test func ties() throws {
        let azumarill = try dive(Fixture.azumarill)
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: azumarill, .allShields)!.wins }
        let same = Array(IVs.all.filter { wins($0) == wins(IVs(0, 15, 15)!) }.prefix(4)).map(\.text)
        let two = try make("azumarill", dive: azumarill, copies: [same[0], same[1]]), four = try make("azumarill", dive: azumarill, copies: same)
        let first = two.recommendation.verdicts[0].copy.ivs.text, second = two.recommendation.verdicts[1].copy.ivs.text
        #expect(two.answer!.headline == "Tied for your best by wins: \(first) and \(second)." && two.answer![.cost] == nil)
        #expect(two.answer![.wins]!.spoken.hasPrefix("Each wins ") && two.answer![.wins]!.value.hasSuffix(" each"))
        #expect(two.words.text(.tied, about: two[first]) == "Tied with \(second): same wins.")
        #expect(four.answer!.headline.hasSuffix(" and 2 more.") && four.answer![.targets]?.spoken.hasPrefix(four.recommendation.verdicts[0].copy.ivs.text) == true)
        // A build is only named if all of them are in it.
        #expect(four.answer!.placement == nil || Set(four.recommendation.best.map { $0.placement!.chip }).count == 1)
        let twins = try make("azumarill", dive: azumarill, copies: ["0/14/8", "0/14/8"])
        #expect(twins.answer!.headline == "Your best by wins: 0/14/8." && twins.answer![.which]!.value == "Any of the 2 with these IVs; they are alike")
        // What each of a tie is now, of those that the headline names.
        let shown = try make("azumarill", dive: azumarill, copies: [same[0] + "@20", same[1] + "@20"]).answer!
        #expect([first, second].map { "\($0): \(cp("Azumarill", $0, 20)) CP, level 20" }.joined(separator: ". ") == shown[.now]!.value)
        let order = try make("azumarill", dive: azumarill, copies: [same[0] + "@20", same[1] + "@20"]).recommendation
        #expect(shown.row(order, missing: nil).hasSuffix("\nNow \(cp("Azumarill", first, 20)) CP and \(cp("Azumarill", second, 20)) CP."))
    }

    @Test func strictFloors() throws {
        let a = try make("medicham", copies: ["15/0/0", "0/15/15"])
        #expect(a.words.strictReason(a["0/15/15"]) == .meetsStrictTarget)
        #expect(a.words.text(.meetsStrictTarget, about: a["0/15/15"])! == "It meets 3 of 4 targets.")
        let none = try make("gyarados", copies: ["0/15/15"])
        #expect(none.words.text(.noStrictTargets, about: none["0/15/15"]) == "There are no targets for Gyarados in Great League.")
        #expect(none.words.strictShort(none["0/15/15"]) == nil)
        // Hand-picked targets are loose, or lists of IVs, and old: neither "strict" nor without a caveat.
        let picked = try make("baxcalibur", .ultra, copies: ["1/15/15", "8/12/3"])
        #expect(picked.words.text(.meetsStrictTarget, about: picked["1/15/15"]) == "It meets 2 of 2 targets. Those targets may be out of date.")
        #expect(picked.words.text(.meetsStrictTarget, about: picked["8/12/3"])
                == "It meets 1 of 2 targets, General Bulk. That target may be out of date.")
        #expect(!picked.answer!.spoken.localizedCaseInsensitiveContains("strict"))
        let miss = try make("medicham", copies: ["8/8/8"])
        #expect(miss.words.text(.missesEveryStrictTarget, about: miss["8/8/8"])!.hasPrefix("It misses all 4 targets. Closest: "))
    }

    /// The answer and the rows of a species that evolves further.
    @Test func evolvesFirst() throws {
        let made = try make("wooper", withBuilds: false, copies: ["12/1/8@23", "0/15/15@50"])
        func answer(_ advice: PowerUpAdvice?) -> (BuildAnswer, [String]) {
            let all = Dictionary(uniqueKeysWithValues: made.recommendation.verdicts.compactMap { copy in advice.map { (copy.id, $0) } })
            let words = BuildWords(made.recommendation, species: "Wooper", league: .great, checks: made.checks, advice: all)
            return (BuildAnswer(made.recommendation, species: "Wooper", league: .great, checks: made.checks, advice: all)!,
                    made.recommendation.verdicts.map { words.levelFact($0)! })
        }
        let (first, rows) = answer(.ifKept(as: "Wooper", final: "As Quagsire it fits up to level 29."))
        #expect(first[.cost]!.value.hasSuffix("if kept as Wooper. As Quagsire it fits up to level 29.") || first[.cost]!.value == "None: already at level 50. As Quagsire it fits up to level 29.")
        #expect(first[.cost]!.spoken.hasSuffix(" As Quagsire it fits up to level 29."))
        #expect(rows == answer(nil).1)
        #expect(answer(nil).1.contains("Level 23 to 50, for 624 CP."))

        let one = try make("charjabug", copies: ["0/15/15@20"]), id = one.recommendation.verdicts[0].id
        let kept = BuildAnswer(one.recommendation, species: "Charjabug", league: .great, checks: one.checks, advice: [id: .ifKept(as: "Charjabug", final: nil)])!
        #expect(kept[.cost]!.value.hasPrefix("Level 20 to ") && kept[.cost]!.value.hasSuffix(" candy, if kept as Charjabug"))
        #expect(kept[.cost]!.spoken.contains(" CP, if kept as Charjabug: "))
    }

    // MARK: Honesty

    /// By average score, a copy further down can win more. Whenever one does, the card says so, with its score rank.
    @Test func saysWhenAnotherWinsMore() throws {
        let (dive, averages) = try Self.mega.get(), sample = stride(from: 0, to: 4096, by: 19).map { IVs.all[$0] }
        func score(_ ivs: IVs) -> Int { averages.mean(of: ivs, .allShields)!.sum }
        let won = Dictionary(uniqueKeysWithValues: sample.map { ivs in (ivs, Set(dive.outcomes(of: ivs, play: .pogodives, setting: .standard)!.enumerated().filter { $0.element == .win }.map(\.offset))) })
        var found: (IVs, IVs)?
        for a in sample {
            for b in sample where score(a) > score(b) && won[a]!.count < won[b]!.count {
                found = found ?? (a, b)
            }
        }
        func card(_ pair: (IVs, IVs)) throws -> BuildAnswer { try #require(try make("sableye_mega", dive: dive, averages: averages, copies: ["Sableye \(pair.0.text)", "Sableye \(pair.1.text)"]).answer) }
        let one = try #require(found)
        let more = won[one.1]!.count - won[one.0]!.count, rank = averages.ranks(.allShields)!.rank(of: averages.mean(of: one.1, .allShields)!)
        let shown = cp("Sableye", one.1.text, 1)
        #expect(try card(one)[.moreWins]!.value == "\(one.1.text) (\(shown) CP now): \(more) more, score rank #\(rank)" && card(one).headline == "Your best by score: \(one.0.text).")
        #expect(try card(one)[.moreWins]!.spoken == "\(one.1.text) (\(shown) CP now) wins \(more) more, score rank #\(rank).")
    }

    // MARK: Targets

    /// The headline never stands without what the targets say of its copy.
    @Test func targetsBesideTheHeadline() throws {
        #expect(try make("medicham", copies: ["8/8/8"]).answer![.targets]?.spoken == "It misses all 4 targets.")
        #expect(try make("medicham", copies: ["8/8/8"]).answer![.targets]!.value == "0 of 4 met" && make("azumarill", copies: ["15/0/0"]).answer![.targets]!.value == "1 of 4 met")
        #expect(try make("azumarill", copies: ["15/0/0@nan"]).answer![.targets]!.value == "1 of 4 met, if it still fits 1500 CP")
        #expect(try make("azumarill", copies: ["15/0/0"]).answer![.targets]?.spoken == "It meets 1 of 4 targets, Attack 101.32.")
        #expect(try make("azumarill", copies: ["15/0/0@nan"]).answer![.targets]?.spoken == "It may meet 1 of 4 targets, if it still fits 1500 CP.")
        #expect(try make("gyarados", copies: ["0/15/15"]).answer![.targets] == nil)
        #expect(try make("azumarill", copies: ["15/15/15@50"]).answer![.targets]?.spoken == nil)
        #expect(try make("azumarill", copies: ["0/14/8", "0/14/8"]).answer![.targets]?.spoken.hasPrefix("It ") == true)
    }

    @Test func placeOnThePage() throws {
        let primary = try spread(.primary, of: "azumarill"), outside = try spread(.outside, of: "azumarill")
        let a = try make("azumarill", copies: [primary, outside, "15/15/15@50"])
        #expect(a.words.placeOnPage(a[primary]) == "Would be 1st of your 3 Azumarill.")
        #expect(a.words.placeOnPage(a[outside], isSaved: true) == "2nd of your 3 Azumarill.")
        #expect(a.words.placeOnPage(a["15/15/15"]) == nil)
        let one = try make("azumarill", copies: [primary])
        #expect(one.words.placeOnPage(one[primary]) == "Would be your only Azumarill.")
        #expect(a.words.placeFigure(a[outside]) == .init(figure: "2nd of 3", caption: "among your Azumarill, if you save it", doubt: nil))
        #expect(a.words.placeFigure(a["15/15/15"]) == nil && one.words.placeFigure(one[primary])!.figure == "Only copy")
        let same = try make("azumarill", copies: ["0/14/8", "0/14/8"])
        #expect(same.words.placeOnPage(same["0/14/8"]) == "Would be 1st of your 2 Azumarill.")
        let azumarill = try dive(Fixture.azumarill), wins = BuildRecommendation.record(of: IVs(0, 15, 15)!, in: azumarill, .allShields)!.wins
        let equal = IVs.all.first { $0.text != "0/15/15" && BuildRecommendation.record(of: $0, in: azumarill, .allShields)!.wins == wins }!.text
        let tied = try make("azumarill", dive: azumarill, copies: ["0/15/15", equal])
        #expect(tied.words.placeFigure(tied[equal])!.caption == "tied among your Azumarill, if you save it")
        #expect(tied.words.placeOnPage(tied[equal]) == "Would tie for 1st of your 2 Azumarill.")
        let unknown = try make("azumarill", copies: ["0/15/15@nan"])
        #expect(unknown.words.placeOnPage(unknown["0/15/15"]) == "Would be your only Azumarill, if it still fits 1500 CP.")
        #expect(unknown.words.placeFigure(unknown["0/15/15"])!.doubt == "Only if it still fits 1500 CP: enter its CP to check.")
    }

    /// Check says by what a copy is ahead of the page's first one, or behind it, which is what the page is ordered by.
    @Test func besideTheFirst() throws {
        func text(_ new: String, _ others: [String], dive: DiveCore? = nil) throws -> String? {
            let made = try make("azumarill", dive: dive, copies: [new] + others)
            return made.words.comparison(made[String(new.prefix { $0 != "@" })])
        }
        func rank(_ ivs: String) throws -> Int { try #require(make("azumarill", copies: [ivs])[String(ivs.prefix { $0 != "@" })].rank) }
        let cp = cp("Azumarill", "0/15/15", 20), cp2 = self.cp("Azumarill", "7/7/7", 20)
        #expect(try text("7/7/7@20", []) == nil)
        #expect(try text("7/7/7@20", ["0/15/15@20"]) == "Your 0/15/15 (\(cp) CP now) has a better IV rank: #\(rank("0/15/15")) against #\(rank("7/7/7")).")
        #expect(try text("0/15/15@20", ["7/7/7@20"]) == "It has a better IV rank than your 7/7/7 (\(cp2) CP now): #\(rank("0/15/15")) against #\(rank("7/7/7")).")
        #expect(try text("7/7/7@20", ["7/7/7@20", "0/15/15@20"]) == "You already have one with these IVs, at \(cp2) CP.")
        // Only the one that is ahead needs to fit.
        #expect(try text("7/7/7@nan", ["0/15/15@20"])?.hasSuffix(", if it still fits 1500 CP.") == false)
        #expect(try text("15/15/15@50", ["0/15/15@20"]) == nil)  // not checked
        #expect(try text("0/15/15@20", ["15/15/15@50"]) == "Your other copies have no place in this order.")
        // With wins.
        let core = try dive(Fixture.azumarill)
        func wins(_ ivs: String) -> Int { BuildRecommendation.record(of: IVs(ivs.split(separator: "/").map { Int($0)! }), in: core, .allShields)!.wins }
        let (high, low) = wins("0/15/15") > wins("15/0/0") ? ("0/15/15", "15/0/0") : ("15/0/0", "0/15/15")
        #expect(try text(high + "@20", [low + "@20"], dive: core) == "It wins more than your \(low) (\(self.cp("Azumarill", low, 20)) CP now): \(wins(high)) against \(wins(low)).")
        #expect(try text(low + "@20", [high + "@20"], dive: core) == "Your \(high) (\(self.cp("Azumarill", high, 20)) CP now) wins more: \(wins(high)) against \(wins(low)).")
    }

    /// The Box does not download matchups, so it must not name a first copy that they could change.
    @Test func boxRowWithoutMatchups() throws {
        let a = try spread(.primary, of: "azumarill"), outside = try spread(.outside, of: "azumarill")
        let two = try make("azumarill", copies: [a, outside]), answer = try #require(two.answer), first = two.recommendation.verdicts[0]
        #expect(answer.row(two.recommendation, missing: .notOnPhone) == "2 copies. Open the page to order them.")
        #expect(answer.row(two.recommendation, missing: nil) == (first.placement!.tier.isBuild ? answer.headline.dropLast() + " (Build 1)." : answer.headline) + "\nIV rank #\(first.rank!) of 4096.\nNow \(cp("Azumarill", first.copy.ivs.text, 1)) CP.")
        let one = try make("azumarill", copies: [a]), none = try make("azumarill", copies: [outside])
        #expect(one.answer!.row(one.recommendation, missing: .notOnPhone) == "Your one copy: \(a) (Build 1).\nIV rank #\(one[a].rank!) of 4096.\nNow \(cp("Azumarill", a, 1)) CP.")
        #expect(none.answer!.row(none.recommendation, missing: nil) == "Your one copy: \(outside).\nIV rank #\(none[outside].rank!) of 4096.\nNow \(cp("Azumarill", outside, 1)) CP.")
        // Without the battle results that newer game data hides.
        #expect(none.answer!.row(none.recommendation, missing: .gameDataChanged).hasSuffix(" CP.\nOld battle results are not shown."))
        let young = try make("azumarill", copies: ["Marill \(a)@20"])
        #expect(young.answer!.row(young.recommendation, missing: nil).hasSuffix("\nNow Marill, \(cp("Marill", a, 20)) CP."))
    }

    /// Results against opponents of which some changed since: shown, with how many and since when.
    @Test func changedOpponents() throws {
        let day = "Dec 19, 2026", many = try #require(ChangedOpponents((1...12).map { "Name \($0)" }, of: 67, simulatedOn: day))
        #expect(many.sentence == "Simulated Dec 19, 2026. 12 of 67 opponents have changed since." && many.short == "12 of 67 opponents changed since Dec 19, 2026.")
        #expect(many.namesText == "PvPoke's data has changed since for Name 1, Name 2, Name 3, and 9 more.")
        let one = try #require(ChangedOpponents(["Medicham"], of: 67, simulatedOn: day)), undated = try #require(ChangedOpponents(["Medicham"], of: 67, simulatedOn: nil))
        #expect(one.sentence == "Simulated Dec 19, 2026. 1 of 67 opponents has changed since." && one.namesText == "PvPoke's data has changed since for Medicham.")
        #expect(undated.sentence == "1 of 67 opponents has changed since the battles were simulated." && undated.short == "1 of 67 opponents changed since the battles were simulated.")
        #expect(ChangedOpponents([], of: 67, simulatedOn: day) == nil)

        let azumarill = try dive(Fixture.azumarill)
        func made(_ copies: [String]) throws -> (order: BuildRecommendation, answer: BuildAnswer) {
            let made = try make("azumarill", dive: azumarill, copies: copies)
            return try (made.recommendation, #require(BuildAnswer(made.recommendation, species: made.species, league: made.league, checks: made.checks, changedOpponents: many)))
        }
        let before = try made(["5/5/5"]), after = try made(["5/5/5", "0/15/15"])
        #expect(after.answer[.wins] != nil && after.answer.spoken.contains(" " + many.sentence + " Wins "))
        #expect(after.answer.row(after.order, missing: nil).hasSuffix("\n" + many.short))
        #expect(after.order.newFirstSentence(after.answer, since: before.order, missing: nil)?.hasSuffix(" It was 5/5/5. " + many.short) == true)
        // None fits, so nothing of the simulations is said.
        #expect(try made(["15/15/15@50"]).answer.changedOpponents == nil)
    }

    @Test func newFirst() throws {
        let azumarill = try dive(Fixture.azumarill)
        func order(_ copies: [String], _ dive: DiveCore?) throws -> BuildRecommendation { try make("azumarill", dive: dive, copies: copies).recommendation }
        let before = try order(["5/5/5"], azumarill), after = try order(["5/5/5", "0/15/15"], azumarill)
        #expect(after.newFirstSentence(since: before, missing: nil) == "New best by wins: 0/15/15. It was 5/5/5.")
        let answer = try make("azumarill", dive: azumarill, copies: ["5/5/5", "0/15/15"]).answer
        #expect(after.newFirstSentence(answer, since: before, missing: nil) == "New best by wins: 0/15/15 (\(cp("Azumarill", "0/15/15", 1)) CP now). It was 5/5/5.")
        #expect(after.newFirstSentence(since: after, missing: nil) == nil)
        let without = try order(["5/5/5", "0/15/15"], nil)
        #expect(try without.newFirstSentence(since: order(["5/5/5"], nil), missing: .offline) == "New best by IV rank: 0/15/15. It was 5/5/5.")
        // Ordered by something else, or matchups that are not on this phone could put the other one first.
        #expect(without.newFirstSentence(since: before, missing: .offline) == nil)
        #expect(try without.newFirstSentence(since: order(["5/5/5"], nil), missing: .notOnPhone) == nil)
    }

    /// Sections in the site's order, only a build proper with a promise, and one without a copy is there too.
    @Test func sections() throws {
        for page in buildPages {
            let builds = page.builds.presets[.allShields]!
            let two = try make(page.id.rawValue, page.league, copies: [builds.builds[0].best.ivs.text, "15/0/0"])
            guard two.recommendation.verdicts.allSatisfy({ $0.placement != nil }), Self.table[page.id]!.name == page.builds.diveSpecies else { continue }
            let sections = two.recommendation.sections(page.builds)
            #expect(sections.filter(\.isBuild).map(\.title) == builds.builds.filter { $0.role != .wide }.map(\.region.title), "\(page.id)")
            #expect(sections.allSatisfy { ($0.promise != nil) == $0.isBuild && ($0.isBuild || !$0.copies.isEmpty) })
            #expect(Set(sections.flatMap(\.copies).map(\.id)).count == two.recommendation.usableCount)
        }
        // Builds overlap: a copy is under each that it is in, and its chip names them all.
        func inBoth(_ page: BuildPage) -> IVs? { IVs.all.first { page.builds.presets[.allShields]?.placement(of: $0).builds.map(\.shortName) == ["Build 1", "Build 3"] } }
        let page = try #require(buildPages.first { inBoth($0) != nil }), both = inBoth(page)!
        let one = try make(page.id.rawValue, page.league, copies: [both.text]), copy = one.recommendation.verdicts[0]
        #expect(copy.placement?.chip == "Build 1, 3" && one.words.text(.inBuild, about: copy) == "It is in Build 1 and Build 3 (all shields).")
        #expect(one.recommendation.sections(page.builds).filter { !$0.copies.isEmpty }.map(\.title) == ["Build 1 (main)", "Build 3 (bulky)"])
    }

    @Test func winsBesideTheFirst() throws {
        let azumarill = try dive(Fixture.azumarill)
        let a = try make("azumarill", dive: azumarill, copies: [try spread(.primary, of: "azumarill"), try spread(.outside, of: "azumarill")])
        let first = a.recommendation.verdicts[0], second = a.recommendation.verdicts[1]
        #expect(a.words.winsBesideFirst(first) == nil)
        let gap = first.record!.wins - second.record!.wins
        #expect(a.words.winsBesideFirst(second) == (gap == 0 ? "as many as your best" : "\(gap) fewer than your best"))
        #expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 103, 111].map(BuildWords.ordinal) == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "103rd", "111th"])
    }

    /// No rule of a bundled build is left in the site's shorthand.
    @Test func rulesInPlainWords() {
        for page in buildPages {
            for preset in page.builds.presets.values {
                for region in preset.builds.map(\.region) + preset.families {
                    #expect(!region.plainRule.contains(/Atk|Def |>=|<=|\*/), "\(region.rule ?? "none")")
                    #expect(region.plainRule.hasPrefix("No simple stat rule: ") == (region.rule == nil))
                    // The short form has as many bounds, or there is none.
                    if let pills = region.pills { #expect(pills.count == region.plainRule.split(separator: " and ").count && !pills.contains { $0.contains(/[<>*]/) }) }
                }
            }
        }
    }

    @Test func whereItIsFrom() {
        let builds = buildPage("altaria-great-league").builds, vintage = bundledBuilds.vintage
        #expect(builds.basis(date: "Dec 19, 2026", levelCap: 50) == "Simulated Dec 19, 2026 by pogodives.com: 67 opponents, its own battle AI, level 50 at most.")
        #expect(builds.basis(date: nil, levelCap: 50) == "Simulated by pogodives.com: 67 opponents, its own battle AI, level 50 at most.")
        #expect(builds.countsNote(date: "Dec 19, 2026", levelCap: 50)
            == "These counts are only of simulated battles that IVs decide, against top opponents. Simulated Dec 19, 2026 by pogodives.com, level 50 at most.")
        #expect(builds.countsNote(date: nil, levelCap: 50).hasSuffix(" Simulated by pogodives.com, level 50 at most."))
        #expect(vintage.simulated(from: "Dec 19, 2026", to: "Dec 19, 2026") == "Simulated Dec 19, 2026, for level 50")
        #expect(vintage.simulated(from: "Dec 19, 2026", to: "Dec 20, 2026") == "Simulated Dec 19, 2026 to Dec 20, 2026, for level 50")
    }

    /// What a card is titled and promises, over every build of every bundled page: the numbers are those of pogodives.com.
    @Test func cardsInPlainWords() throws {
        var kinds: Set<String> = []
        for page in buildPages {
            for preset in page.builds.presets.values {
                for build in preset.proper {
                    let region = build.region, promise = build.promise(in: preset), details = build.promiseDetails(in: preset, of: page.builds)
                    kinds.insert(region.title)
                    #expect(!promise.contains(/material|--/))
                    #expect(promise.hasPrefix("Any IVs here win \(build.guaranteedInPreset) of the \(preset.decisionMatchups) "), "\(promise)")
                    #expect(build.promise(in: preset, isOld: true) == promise.replacing(" win ", with: " won ").replacing(" depend ", with: " depended "))
                    if preset.preset == .allShields { #expect(build.guaranteedInPreset == region.guaranteed && preset.decisionMatchups == page.builds.decisionMatchups) }
                    else { #expect(details!.hasPrefix("Over all shields it is \(region.guaranteed) of \(page.builds.decisionMatchups).")) }
                    if let caveat = region.plainCaveat { #expect(caveat.contains(/^[0-9]+ (other IV spreads? also fits? these numbers\.( [0-9]+ in this group do(es)? not\.)?|in this group do(es)? not fit these numbers\.)$/), "\(caveat)") }
                }
            }
        }
        #expect(kinds == ["Build 1 (main)", "Build 2 (alternative)", "Build 3 (bulky)"])
    }

    /// Over every bundled page and every preset: "meets" is said exactly of floors that `VerdictEngine` found
    /// met, no gap is 0, and no word promises too much.
    @Test func neverOverclaims() throws {
        var state: UInt64 = 3
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        var reasons: Set<BuildReason> = [], inBuildButMissing = 0
        for (index, page) in buildPages.enumerated() {
            let preset = BuildPreset.allCases[index % 3]
            let builds = try #require(page.builds.presets[preset])
            var ivs = (0..<5).map { _ in IVs.all[next(4096)].text } + [builds.builds[0].best.ivs.text]
            ivs = Array(Set(ivs)).sorted().enumerated().map { "\($1)@\([1, 20, 51, Double.nan][$0 % 4])" }
            let made = try make(page.id.rawValue, page.league, preset, copies: ivs)
            for verdict in made.recommendation.verdicts {
                let check = made.checks[verdict.id]!, strict = made.words.strictReason(verdict)
                if let strict {
                    #expect((strict == .meetsStrictTarget) == (check.metCount > 0))
                    #expect(made.words.text(strict, about: verdict) != nil)
                }
                for reason in verdict.reasons where ![.meetsStrictTarget, .missesEveryStrictTarget, .noStrictTargets].contains(reason) {
                    #expect(made.words.text(reason, about: verdict)?.isEmpty == false, "\(reason) \(page.id)")
                }
                for reason in BuildReason.allCases {
                    guard let text = made.words.text(reason, about: verdict) else { continue }
                    reasons.insert(reason)
                    #expect(text.localizedCaseInsensitiveContains("meets") == (reason == .meetsStrictTarget))
                    #expect(reason != .meetsStrictTarget || check.metCount > 0)
                    #expect(!text.contains("by 0 ") && !text.contains("by 0.00 "))
                }
                if check.metCount == 0 { #expect(made.words.strictShort(verdict)?.contains("Meets") != true) }
                if verdict.reasons.contains(.inBuild), strict == .missesEveryStrictTarget { inBuildButMissing += 1 }
            }
            let answer = try #require(made.answer), best = made.recommendation.best
            let other = page.league == .great ? ["Ultra League", "2500 CP", "limit is 2500"] : ["Great League", "1500 CP", "limit is 1500"]
            for text in [answer.spoken] + made.recommendation.verdicts.flatMap({ verdict in BuildReason.allCases.compactMap { made.words.text($0, about: verdict) } }) {
                #expect(other.allSatisfy { !text.contains($0) }, "\(page.league) \(text)")
            }
            for word in ["best possible", "perfect", "optimal", "guarantee"] {
                #expect(!answer.spoken.localizedCaseInsensitiveContains(word))
            }
            if best.allSatisfy({ made.checks[$0.id]!.metCount == 0 }) { #expect(!answer.spoken.localizedCaseInsensitiveContains("meets")) }
        }
        #expect(inBuildButMissing > 5)
        #expect(reasons.isSuperset(of: Set(BuildReason.allCases).subtracting([.tied, .noBuildsKnown, .noStrictTargets])))
    }

    @Test func missingWinsAlwaysSaysWhy() {
        for reason in MissingWins.allCases {
            for league in League.allCases { #expect(reason.sentence(species: "Medicham", league: league).lowercased().hasSuffix("copies are ordered by iv rank.")) }
            #expect(!reason.short.isEmpty && !reason.short.contains("0"))
        }
        #expect(MissingWins.notPublished.sentence(species: "Medicham", league: .master)
                == "No battle results are published for Master League. Copies are ordered by IV rank.")
        #expect(MissingWins.notPublished.comparison(species: "Medicham", league: .ultra)
                == "No battle results are published for Medicham in Ultra League. So what changes between these copies cannot be shown.")
        #expect(Set(MissingWins.allCases.map(\.short)).count == MissingWins.allCases.count)
    }
}
