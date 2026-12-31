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
                      withBuilds: Bool = true, copies: [String]) throws -> Case {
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
        let list = owned.map { DiveCopy(id: $0.uid.uuidString, ivs: $0.pokemon.ivs, level: $0.pokemon.level) }
        let recommendation = try #require(BuildRecommendation(
            list, as: id, in: league, preset: preset, builds: withBuilds ? bundledBuilds.builds(for: id, in: league) : nil,
            vintage: bundledBuilds.vintage, dive: dive, species: Self.table))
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

    // MARK: Every reason

    @Test func placement() throws {
        let primary = try spread(.primary, of: "medicham"), wide = try spread(.wide, of: "medicham")
        let bulk = try spread(.rankOne, of: "medicham"), outside = try spread(.outside, of: "medicham")
        let a = try make("medicham", copies: [primary, wide, bulk, outside])
        #expect(a.words.text(.inBuild, about: a[primary]) == "It is in Build 1 (all shields).")
        #expect(a.words.text(.inBuild, about: a[bulk]) == "It is in Build 3 (all shields).")
        #expect(a.words.text(.inWideBuildOnly, about: a[wide])
                == "It is in no build, but shares some of Build 1's wins (all shields).")
        #expect(a[wide].placement!.note == "Not in a build, but shares some of Build 1's wins.")
        #expect([primary, bulk, outside].allSatisfy { a[$0].placement!.note == nil })
        let page = try #require(buildPages.first { $0.builds.presets[.allShields]?.families.isEmpty == false && $0.league == .great })
        let loose = try make("medicham", copies: [wide, outside])
        #expect(loose.answer!.headline == "None of your 2 copies is in a build. Closest: \(wide).")
        let family = try make(page.id.rawValue, copies: [try spread(.family, of: page.id.rawValue), try spread(.outside, of: page.id.rawValue)])
        #expect(family.answer!.headline.hasPrefix("None of your 2 copies is in a build. Closest: "))
        // One that is in no region is not close to a build.
        let far = try make("medicham", copies: [outside, try spread(.outside, of: "medicham", skip: 1)])
        #expect(far.answer!.headline == "None of your 2 copies is in a build.")
        #expect(loose.answer!.action == nil || loose.answer!.action!.hasPrefix("Power up \(wide) from"))
        #expect(try make("medicham", copies: [wide]).answer!.headline == "Your one copy, \(wide), is in no build.")
        #expect(a.words.text(.inNoBuild, about: a[outside]) == "It is in no build (all shields).")
        #expect(a.words.text(.inBuild, about: a[outside]) == nil)  // never what is not so
        #expect([primary, wide, bulk, outside].map { a[$0].placement!.chip }
                == ["Build 1", "Near Build 1", "Build 3", "In no build"])
        let even = try make("medicham", .great, .evenShields, copies: [try spread(.primary, of: "medicham", .great, .evenShields)])
        #expect(even.answer!.details.contains("It is in Build 1 (even shields)."))

        let member = try make(page.id.rawValue, copies: [try spread(.family, of: page.id.rawValue)])
        let text = try #require(member.words.text(.inFamilyOnly, about: member.recommendation.verdicts[0]))
        #expect(text.hasPrefix("It is in no build (all shields). Its IVs are similar to "))
        #expect(member.answer!.headline.hasSuffix("is in no build."))

        let none = try make("baxcalibur", .ultra, copies: ["1/15/15", "15/15/15"])
        #expect(none.words.text(.noBuildsKnown, about: none["1/15/15"]) == "The app has no builds for Baxcalibur in Ultra League.")
        #expect(none.answer!.headline == "First by IV rank: 1/15/15.")
    }

    @Test func levels() throws {
        let a = try make("azumarill", copies: ["0/15/15@20", "15/15/15@50", "8/15/15@nan", "0/14/15@51", "15/0/0@nan"])
        #expect(a.words.text(.needsPowerUp, about: a["0/15/15"])! == "Power it up from level 20 to 45.5, for 1499 CP.")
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
        #expect(try make("azumarill", copies: ["0/15/15@nan", "15/0/0@20"]).answer!.headline == "First choice: 0/15/15, if it still fits.")
        #expect(try make("azumarill", copies: ["0/15/15@20", "15/0/0@nan"]).answer!.headline == "Power up 0/15/15.")
        #expect(try make("azumarill", copies: ["0/15/15@45.5", "15/0/0@nan"]).answer!.headline == "Use 0/15/15.")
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
        #expect(a.answer!.headline == "Power up \(primary)." && a.words.text(.inBuild, about: a[primary]) == "It is in Build 1 (all shields).")
        let record = try #require(a[primary].record)
        #expect(record.total == 76 * 9 && a.answer!.details.contains { $0.hasPrefix("It wins \(record.wins) of 684 simulated battles") })
        #expect(a[primary].built!.cp > 1500 && a[primary].built!.cp <= 2500 && a.answer!.action!.hasSuffix(" for \(a[primary].built!.cp) CP."))
        // Many species of this league stop at level 50, not at the limit: no word of the limit then.
        let capped = try make(id, .ultra, dive: talonflame, copies: ["15/15/15@50"])
        #expect(capped.answer!.headline == "Use 15/15/15." && !capped.answer!.spoken.contains("limit"))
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
        #expect(MissingWins.notPublished.sentence(species: "Medicham", league: .ultra) == "No simulated matchups are published for Medicham in Ultra League.")
    }

    @Test func order() throws {
        let azumarill = try dive(Fixture.azumarill)
        let builds = try #require(bundledBuilds.builds(for: SpeciesID(rawValue: "azumarill"), in: .great)?.presets[.allShields])
        let members = IVs.all.filter { builds.placement(of: $0).tier == .primary }
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: azumarill, .allShields)!.wins }
        let most = members.max { wins($0) < wins($1) }!, fewest = members.min { wins($0) < wins($1) }!
        let outside = try spread(.outside, of: "azumarill")

        let a = try make("azumarill", dive: azumarill, copies: [most.text, fewest.text, outside])
        let difference = wins(most) - wins(fewest)
        #expect(a.words.text(.aheadByWins, about: a[most.text])
                == "Second: \(fewest.text), with \(difference) fewer \(difference == 1 ? "win" : "wins").")
        #expect(a.words.text(.aheadByBuild, about: a[fewest.text])!.hasPrefix("Second: \(outside), in no build"))
        #expect(a.answer!.headline == "Power up \(most.text).")
        #expect(a.answer!.details.contains { $0.hasPrefix("It wins \(wins(most)) of 603 simulated battles") && $0.contains(". IV rank ") && $0.hasSuffix(" of 4096.") })

        let twin = members.first { $0 != most && wins($0) == wins(most) }!
        let b = try make("azumarill", dive: azumarill, copies: [most.text, twin.text])
        let first = b.recommendation.verdicts[0], second = b.recommendation.verdicts[1]
        if !b.recommendation.isTooCloseToCall {
            #expect(b.words.text(.aheadByStatProduct, about: first)
                    == "Second: \(second.copy.ivs.text): same build, same wins, worse IV rank.")
        }
        let noDive = try make("azumarill", copies: [most.text, twin.text])
        #expect(!noDive.answer!.spoken.contains("wins"))
    }

    /// Two spreads with the same stats once built.
    @Test func ties() throws {
        let id = SpeciesID(rawValue: "azumarill"), base = Self.table[id]!.base
        let builds = bundledBuilds.builds(for: id, in: .great)!.presets[.allShields]!
        for tier in [BuildTier.primary, .outside] {
            var seen: [StatTriple: IVs] = [:], pair: (IVs, IVs)?
            for ivs in IVs.all where pair == nil && builds.placement(of: ivs).tier == tier {
                let stats = IVMath.stats(base, ivs, maxLevel: 50, maxCP: 1500, shadow: false)!.stats
                if let twin = seen[stats] { pair = (twin, ivs) }
                seen[stats] = ivs
            }
            guard let (a, b) = pair else { Issue.record("no pair"); continue }
            let made = try make("azumarill", dive: dive(Fixture.azumarill), copies: [a.text, b.text])
            let place = tier == .primary ? "Same build" : "Also in no build"
            let tie = "Tied: \(a.text) and \(b.text). \(place), same wins, same stat product."
            let answer = try #require(made.answer)
            if tier == .primary {
                #expect(answer.headline == "Tied: \(a.text) and \(b.text).")
                #expect(Array(answer.details.prefix(2)) == ["Same build, same wins, same stat product.", "Both are in Build 1 (all shields)."])
            } else {
                #expect(answer.headline == "None of your 2 copies is in a build." && answer.details.first == tie)
            }
            #expect(!answer.spoken.contains("Second:"))
            #expect(made.words.text(.tied, about: made[a.text])!.hasPrefix("Tied with \(b.text): "))
        }
        let same = try make("azumarill", copies: ["0/14/8", "0/14/8"])
        #expect(same.answer!.spoken.contains("Tied: 2 copies with the same IVs, 0/14/8."))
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

    /// A copy that is nearly finished is worth knowing about, with what it gives up.
    @Test func leastPowerUp() throws {
        let made = try make("azumarill", dive: dive(Fixture.azumarill), copies: ["0/15/15@15", "12/10/9@38"])
        let record = { (ivs: String) in made[ivs].record!.wins }
        let difference = record("0/15/15") - record("12/10/9")
        #expect(made.answer!.action == "Power it up from level 15 to 45.5, for 1499 CP.")
        let place = "in no build, with \(difference) fewer wins."
        #expect(Array(made.answer!.details.suffix(2)) == ["Second: 12/10/9, \(place)", "12/10/9 has the fewest levels to go, 38 to 39.5."])
        let three = try make("azumarill", dive: dive(Fixture.azumarill), copies: ["0/15/15@15", "1/15/15@15", "12/10/9@38"])
        #expect(three.answer!.details.last!.hasPrefix("12/10/9 has the fewest levels to go, 38 to 39.5. In no build, "))
        #expect(!(try make("azumarill", copies: ["0/15/15@35", "12/10/9@38"]).answer!.spoken.contains("fewest levels")))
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
        let (first, rows) = answer(.evolveFirst("Evolve first: test."))
        #expect(first.action == "Evolve first: test." && !first.spoken.contains("Power") && !first.headline.hasPrefix("Use"))
        #expect(!first.spoken.contains("fewest levels") && Set(rows) == ["Level 23 now.", "Level 50 now."])
        #expect(answer(nil).1.contains("Level 23 to 50, for 624 CP."))

        let one = try make("charjabug", copies: ["0/15/15@20"]), id = one.recommendation.verdicts[0].id
        let kept = BuildAnswer(one.recommendation, species: "Charjabug", league: .great, checks: one.checks, advice: [id: .ifKept(as: "Charjabug")])!
        #expect(kept.action!.hasPrefix("Power it up from level 20 to ") && kept.action!.hasSuffix(" CP, if you keep it as Charjabug."))
    }

    // MARK: Honesty

    /// Builds come before wins, so a copy further down can win more. Whenever one does, the answer says so.
    @Test func saysWhenAnotherWinsMore() throws {
        let id = "azumarill", azumarill = try dive(Fixture.azumarill)
        let builds = try #require(bundledBuilds.builds(for: SpeciesID(rawValue: id), in: .great)?.presets[.allShields])
        func wins(_ ivs: IVs) -> Int { BuildRecommendation.record(of: ivs, in: azumarill, .allShields)!.wins }
        let sorted = IVs.all.sorted { wins($0) < wins($1) }
        let isIn = { (ivs: IVs) in builds.placement(of: ivs).tier == .primary }, isOut = { (ivs: IVs) in builds.placement(of: ivs).tier == .outside }
        let low = sorted.first(where: isIn)!, high = sorted.last(where: isOut)!
        let more = wins(high) - wins(low)
        try #require(more > 1)
        let two = try make(id, dive: azumarill, copies: [low.text, high.text])
        #expect(two.answer!.headline == "Power up \(low.text).")
        #expect(two.answer!.spoken.contains("Second: \(high.text), in no build. It wins \(more) more, but builds rank first here."))
        let tied = try make(id, dive: azumarill, copies: [low.text, low.text, high.text])
        #expect(tied.answer!.details.last == "\(high.text), in no build, wins \(more) more, but builds rank first here.")
        // Named even when it is not next.
        let wide = sorted.first { builds.placement(of: $0).tier == .wide }!
        let three = try make(id, dive: azumarill, copies: [low.text, wide.text, high.text])
        #expect(three.answer!.spoken.contains("Second: \(wide.text), near Build 1 but in no build"))
        #expect(three.answer!.spoken.contains("\(high.text), in no build, wins \(more) more"))
        #expect(three.answer!.spoken.contains("but builds rank first here."))
    }

    // MARK: Shown, and only spoken

    /// What a row beside the answer says is not shown twice, but every reservation is.
    @Test func shownLeavesOutOnlyWhatRowsSay() throws {
        let azumarill = try dive(Fixture.azumarill)
        let primary = try spread(.primary, of: "azumarill"), outside = try spread(.outside, of: "azumarill")
        let a = try #require(try make("azumarill", dive: azumarill, copies: [primary + "@20", outside + "@20"]).answer)
        #expect(a.shown.allSatisfy(a.details.contains))
        #expect(a.shown.contains { $0.hasPrefix("Second: \(outside)") })
        #expect(!a.shown.contains { $0.hasPrefix("It is in Build") || $0.hasPrefix("It wins") || $0.hasPrefix("It miss") })
        // But what it is to the targets is always said.
        #expect(a.targets!.hasPrefix("It m") && a.targets!.hasSuffix("."))
        #expect(a.details.contains { $0.hasPrefix("It is in Build") })
        let unknown = try #require(try make("azumarill", copies: ["0/15/15@nan"]).answer)
        #expect(unknown.shown.contains { $0.hasPrefix("Its level is unknown.") })
        let picked = try #require(try make("baxcalibur", .ultra, copies: ["1/15/15"]).answer)
        #expect(picked.targets!.contains("may be out of date") && picked.shown.contains { $0.hasPrefix("The app has no builds") })
        let tie = try #require(try make("azumarill", copies: ["0/14/8", "0/14/8"]).answer)
        #expect(tie.shown.allSatisfy { !$0.hasPrefix("Both") } && tie.details.contains { $0.hasPrefix("Both") })
    }

    /// The headline never stands without what the targets say of its copy.
    @Test func targetsBesideTheHeadline() throws {
        #expect(try make("medicham", copies: ["8/8/8"]).answer!.targets == "It misses all 4 targets.")
        #expect(try make("azumarill", copies: ["15/0/0"]).answer!.targets == "It meets 1 of 4 targets, Attack 101.32.")
        #expect(try make("azumarill", copies: ["15/0/0@nan"]).answer!.targets == "It may meet 1 of 4 targets, if it still fits 1500 CP.")
        #expect(try make("gyarados", copies: ["0/15/15"]).answer!.targets == "There are no targets for Gyarados in Great League.")
        #expect(try make("azumarill", copies: ["15/15/15@50"]).answer!.targets == nil)
        let outside = try spread(.outside, of: "medicham"), other = try spread(.outside, of: "medicham", skip: 1)
        let none = try #require(try make("medicham", copies: [outside, other]).answer?.targets)  // "it" would be nobody
        #expect(none.hasPrefix(outside) || none.hasPrefix(other))
        let tie = try #require(try make("azumarill", copies: ["0/14/8", "0/14/8"]).answer)
        #expect(tie.targets?.isEmpty == false && !tie.shown.contains(tie.targets!))
    }

    @Test func placeOnThePage() throws {
        let primary = try spread(.primary, of: "azumarill"), outside = try spread(.outside, of: "azumarill")
        let a = try make("azumarill", copies: [primary, outside, "15/15/15@50"])
        #expect(a.words.placeOnPage(a[primary]) == "Would be #1 of your 3 Azumarill.")
        #expect(a.words.placeOnPage(a[outside], isSaved: true) == "#2 of your 3 Azumarill.")
        #expect(a.words.placeOnPage(a["15/15/15"]) == nil)
        let one = try make("azumarill", copies: [primary])
        #expect(one.words.placeOnPage(one[primary]) == "Would be your only Azumarill.")
        #expect(a.words.placeFigure(a[outside]) == .init(figure: "#2 of 3", caption: "among your Azumarill, if you save it", doubt: nil))
        #expect(a.words.placeFigure(a["15/15/15"]) == nil && one.words.placeFigure(one[primary])!.figure == "Only copy")
        let same = try make("azumarill", copies: ["0/14/8", "0/14/8"])
        #expect(same.words.placeFigure(same["0/14/8"])!.caption == "tied among your Azumarill, if you save it")
        #expect(same.words.placeOnPage(same["0/14/8"]) == "Would tie for #1 of your 2 Azumarill.")
        let unknown = try make("azumarill", copies: ["0/15/15@nan"])
        #expect(unknown.words.placeOnPage(unknown["0/15/15"]) == "Would be your only Azumarill, if it still fits.")
        #expect(unknown.words.placeFigure(unknown["0/15/15"])!.doubt == "Only if it still fits: enter its CP to check.")
    }

    /// The Box does not download matchups, so it must not name a first copy that they could change.
    @Test func boxRowWithoutMatchups() throws {
        let a = try spread(.primary, of: "azumarill"), b = try spread(.primary, of: "azumarill", skip: 1), outside = try spread(.outside, of: "azumarill")
        let two = try make("azumarill", copies: [a, b, outside]), answer = try #require(two.answer)
        #expect(answer.row(two.recommendation, missing: .notOnPhone) == "2 copies are in Build 1. Open the page to see which wins more.")
        #expect(answer.row(two.recommendation, missing: nil) == answer.headline.dropLast() + " (Build 1).")
        #expect(answer.row(two.recommendation, missing: .gameDataChanged) == answer.headline.dropLast() + " (Build 1).")
        let one = try make("azumarill", copies: [a, outside])
        #expect(one.answer!.row(one.recommendation, missing: .notOnPhone) == "Power up \(a) (Build 1).")
        let none = try make("azumarill", copies: [outside, try spread(.outside, of: "azumarill", skip: 1)])
        #expect(none.answer!.row(none.recommendation, missing: .notOnPhone) == "None of your 2 copies is in a build.")
    }

    @Test func newFirstChoice() throws {
        let a = try spread(.primary, of: "azumarill"), b = try spread(.primary, of: "azumarill", skip: 1), outside = try spread(.outside, of: "azumarill")
        let before = try make("azumarill", copies: [outside]).recommendation, after = try make("azumarill", copies: [outside, a]).recommendation
        #expect(after.newFirstSentence(since: before, missing: nil) == "New first choice: \(a). It was \(outside).")
        #expect(after.newFirstSentence(since: before, missing: .notOnPhone) == "New first choice: \(a). It was \(outside).")
        #expect(after.newFirstSentence(since: after, missing: nil) == nil)
        // Matchups that are not on this phone could put the other one first.
        let both = try make("azumarill", copies: [outside, a, b]).recommendation
        #expect(both.newFirstSentence(since: before, missing: .notOnPhone) == nil)
    }

    @Test func winsBesideTheFirst() throws {
        let azumarill = try dive(Fixture.azumarill)
        let a = try make("azumarill", dive: azumarill, copies: [try spread(.primary, of: "azumarill"), try spread(.outside, of: "azumarill")])
        let first = a.recommendation.verdicts[0], second = a.recommendation.verdicts[1]
        #expect(a.words.winsBesideFirst(first) == nil)
        let gap = first.record!.wins - second.record!.wins
        #expect(a.words.winsBesideFirst(second) == (gap == 0 ? "as many as #1" : "\(abs(gap)) \(gap > 0 ? "fewer" : "more") than #1"))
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

    /// What a card is titled and promises, over every bundled page: only a build proper is called one, and the numbers are those of
    /// pogodives.com.
    @Test func cardsInPlainWords() throws {
        var kinds: Set<String> = []
        for page in buildPages {
            for preset in page.builds.presets.values {
                for region in preset.builds.map(\.region) + preset.families {
                    let build = preset.builds.first { $0.region == region }, isBuild = build.map { $0.role != .wide } ?? false
                    #expect(region.title.hasSuffix(" (not a build)") == !isBuild && !region.title.contains("wide"), "\(region.title)")
                    #expect(region.shortName.hasPrefix("Build ") == isBuild)
                    kinds.insert(region.title.replacing(/\d+\/\d+\/\d+/, with: "x"))
                    let promise = build?.promise(in: preset, of: page.builds) ?? region.promise(of: page.builds)
                    #expect(!promise.contains(/material|--/))
                    #expect(promise.contains("\(region.guaranteed) of \(preset.preset == .allShields || build == nil ? "the " : "")\(page.builds.decisionMatchups)"), "\(promise)")
                    if let build, preset.preset != .allShields { #expect(promise.contains("\(build.guaranteedInPreset) of the \(preset.decisionMatchups) ")) }
                    if let caveat = region.plainCaveat { #expect(caveat.hasPrefix("Close, not exact: the rule ") && !caveat.contains(/extra|%/)) }
                }
            }
        }
        #expect(kinds == ["Build 1 (main)", "Build 2 (alternative)", "Build 3 (bulky)", "Near Build 1 (not a build)", "Similar to x (not a build)"])
    }

    /// Over every bundled page and every preset: "meets" is said exactly of floors that `VerdictEngine` found
    /// met, no gap is 0, a headline says what to power up or use only of a copy in a build, and no word promises too much.
    @Test func neverOverclaims() throws {
        var state: UInt64 = 3
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        var reasons: Set<BuildReason> = [], inBuildButMissing = 0, choices: Set<String> = []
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
            #expect(!answer.headline.hasPrefix("Build "))
            if ["Power up ", "Use ", "First choice: ", "Tied: "].contains(where: answer.headline.hasPrefix) {
                #expect(best.allSatisfy { $0.placement!.tier.isBuild })
                choices.insert(String(answer.headline.prefix(3)))
            }
            if answer.headline.hasPrefix("Power up ") { #expect(best[0].copy.level! < best[0].built!.level && answer.action != nil) }
            if answer.headline.hasPrefix("Use ") { #expect(best[0].copy.level! == best[0].built!.level && answer.action == nil) }
            if best.allSatisfy({ made.checks[$0.id]!.metCount == 0 }) { #expect(!answer.spoken.localizedCaseInsensitiveContains("meets")) }
        }
        #expect(inBuildButMissing > 5 && choices.isSuperset(of: ["Pow", "Fir"]))
        #expect(reasons.isSuperset(of: Set(BuildReason.allCases).subtracting([.tied, .noBuildsKnown, .noStrictTargets, .aheadByWins])))
    }

    @Test func missingWinsAlwaysSaysWhy() {
        for reason in MissingWins.allCases {
            for league in League.allCases { #expect(reason.sentence(species: "Medicham", league: league).hasSuffix(".")) }
            #expect(!reason.short.isEmpty && !reason.short.contains("0"))
        }
        #expect(MissingWins.notPublished.sentence(species: "Medicham", league: .master)
                == "No simulated matchups are published for Master League.")
        #expect(Set(MissingWins.allCases.map(\.short)).count == MissingWins.allCases.count)
    }
}
