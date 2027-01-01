@testable import BattleCore
import Foundation
import Testing

@Suite struct AskTests {
    // MARK: Made as the Pokemon page has it

    private struct Page {
        let input: AskInput
        let recommendation: BuildRecommendation
        let checks: [String: CopyVerdict]
        let advice: [String: PowerUpAdvice]
        let species: String
        let league: League
        let dive: DiveCore?

        func facts(_ question: String = "") -> AskFacts {
            let ids = input.copies(for: question), copies = recommendation.verdicts.map(\.copy).filter { ids.contains($0.id) }
            let matchups = dive.flatMap { DiveComparison(copies, in: $0, play: .pogodives) }.map { AskInput.Matchups($0, play: .pogodives, moveset: "Bubble and Play Rough") }
            return AskFacts(input, question: question, matchups: matchups)
        }
        func ask(_ question: String) -> AskAnswer { AskAnswer(byKeywordsFrom: facts(question)) }
        func ask(_ question: String, _ selection: AskSelection) -> AskAnswer? { AskAnswer(selection, from: facts(question), by: .model) }
        var words: BuildWords { BuildWords(recommendation, species: species, league: league, checks: checks, advice: advice) }
        var answer: BuildAnswer { BuildAnswer(recommendation, species: species, league: league, checks: checks, advice: advice)! }
    }

    private static let table = try! gopvpsimSpecies()
    private static func engine(_ league: League, bestBuddy: Bool) -> VerdictEngine {
        let dex = DexNumbers(gamemaster: try! goldenData("gopvpsim_gamemaster"), species: table)!
        return VerdictEngine(species: table, dex: dex, league: league, bestBuddy: bestBuddy, sources: [TargetSource(BundledTargets(species: table)!)])
    }

    /// Copies as "0/14/8@20", "0/14/8@nan" for one typed in without a CP, or "Marill 0/14/8@20".
    private static func page(_ id: String, _ league: League = .great, preset: BuildPreset = .allShields, dive: DiveCore? = nil,
                             missing: MissingWins? = nil, bestBuddy: Bool = false, lucky: Bool = false, focus: [String] = [],
                             changedOpponents: ChangedOpponents? = nil, copies: [String]) throws -> Page {
        let id = SpeciesID(rawValue: id), species = try #require(table[id]), engine = engine(league, bestBuddy: bestBuddy)
        let owned = copies.map { text -> OwnedCopy in
            let words = text.split(separator: " "), now = words.count > 1 ? table[table.id(named: String(words[0]))!]! : species
            let parts = words.last!.split(separator: "@"), numbers = parts[0].split(separator: "/").map { Int($0)! }
            let ivs = IVs(numbers[0], numbers[1], numbers[2])!, level = Double(parts[1])!
            let cp = CPMultiplier.table.first { $0.level == level }.map { IVMath.cp(now.base, ivs, at: $0) } ?? 0
            return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(name: now.unshadowedName, form: "", cp: cp, ivs: ivs, level: level,
                                                                            isShadow: now.isShadow, isLucky: lucky, gender: nil))
        }
        let verdict = try #require(engine.verdict(for: id, copies: owned))
        let list = verdict.copies.map { DiveCopy(id: $0.id.uuidString, ivs: $0.ivs, level: $0.copy.pokemon.level) }
        let builds = missing == .gameDataChanged ? nil : bundledBuilds.builds(for: id, in: league)
        let advice = Dictionary(uniqueKeysWithValues: owned.map { ($0.id.uuidString, engine.powerUpAdvice(for: $0.pokemon, as: id, hasBuilds: builds != nil)) })
        let states = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, CopyState($0)) })
        // The bundled averages are of the bake of the test's own dive of Azumarill.
        let averages = try dive.flatMap { dive in try builds.flatMap { try AppFiles.dive($0, in: league) }.flatMap { $0.core.stamps == dive.stamps ? $0.averages : nil } }
        let recommendations = try #require(CopyRanking(list, states, as: id, in: league, builds: builds, vintage: bundledBuilds.vintage, dive: dive,
                                                       averages: averages, species: table)).orders
        let input = try #require(AskInput(verdict, recommendations, preset: preset, advice: advice, missing: missing,
                                          basis: builds.map { "Against \($0.opponents) opponents, for level 50." }, changedOpponents: changedOpponents, focus: focus))
        return Page(input: input, recommendation: recommendations[preset]!,
                    checks: Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) }),
                    advice: advice, species: species.name, league: league, dive: dive)
    }

    private static let copies = ["0/15/15@20", "1/14/11@20", "12/10/9@38", "15/0/14@20", "8/15/15@30", "15/15/15@50", "5/5/5@10"]
    private static func azumarill(_ preset: BuildPreset = .allShields) throws -> Page {
        try page("azumarill", preset: preset, dive: dive(Fixture.azumarill), copies: copies)
    }
    /// Pages in every state that the app can be in.
    private static let all = Result { try made() }
    private static func pages() throws -> [Page] { try all.get() }
    private static func made() throws -> [Page] {
        try [azumarill(), azumarill(.evenShields), azumarill(.oneShield),
             page("azumarill", dive: dive(Fixture.azumarill), copies: ["1/14/11@20", "1/14/12@30"]),
             page("azumarill", dive: dive(Fixture.azumarill), copies: ["0/14/8@20", "0/14/8@25", "Marill 3/3/3@20"]),
             page("azumarill", missing: .offline, copies: ["0/15/15@nan", "15/0/0@20"]),
             page("azumarill", missing: .gameDataChanged, copies: copies),
             page("medicham", bestBuddy: true, copies: ["7/15/13@47", "0/15/15@20", "0/14/14@51"]),
             page("medicham", missing: .notOnPhone, copies: ["7/15/13@47", "0/14/14@51"]),
             page("gyarados", missing: .notPublished, copies: ["0/15/15@10"]),
             page("quagsire_shadow", missing: .notOnPhone, copies: ["0/15/15@10", "3/3/3@12"]),
             page("florges", .master, missing: .notPublished, copies: ["15/15/15@30", "10/12/13@35"]),
             page("baxcalibur", .ultra, missing: .notPublished, copies: ["1/15/15@20", "8/12/3@20"]),
             page("talonflame_shadow", .ultra, dive: dive(Fixture.talonflame), copies: ["12/13/13@25", "2/14/15@30", "11/6/8@25"]),
             page("wooper", missing: .notPublished, copies: ["12/1/8@23", "0/15/15@22"]),
             page("aegislash_blade", missing: .notOnPhone, copies: ["0/15/15@10"]),
             page("azumarill", copies: ["15/15/15@50"])]
    }

    private static let questions = [
        "Which one should I power up first?", "which should I power up first if I'm short on stardust?", "is any of these worth a best buddy?",
        "Which targets do they meet?", "why is 0/15/15 ahead of 1/14/11?", "What changes with 0/15/15 instead of 12/10/9?", "How do they rank?",
        "what level does 12/10/9 go to", "is 8-15-15 in a build", "what's the weather like", "", "is 9/9/9 any good",
    ]

    /// Every run of digits, with its separators: "0/14/6", "225,000", "43.5".
    private static func numbers(in text: String) -> Set<String> {
        Set(text.matches(of: /\d+(?:[.,\/]\d+)*/).map { String($0.output) })
    }

    // MARK: The facts are the page's

    @Test func sentencesAreThoseOfThePage() throws {
        for page in try Self.pages() {
            let facts = page.facts(), names = page.input.names, words = page.words
            let card = page.answer
            #expect(facts["headline"]?.sentence == card.headline && facts["shields"]?.sentence == card[.shields]?.spoken)
            #expect(facts["caveat.morewins"]?.sentence == card[.moreWins]?.spoken && facts["ready"]?.sentence == card[.ready]?.spoken)
            #expect(facts["headline.cost"]?.sentence == (page.recommendation.isTie ? nil : card[.cost].map { "\(card.headline) \($0.spoken)" }))
            for (index, verdict) in page.recommendation.verdicts.enumerated() where facts.copies.contains(names[verdict.id]!) {
                let name = names[verdict.id]!
                let build = facts["\(name).build"], standing = facts["\(name).standing"], targets = facts["\(name).targets"], level = facts["\(name).level"]!
                #expect(build == nil || page.recommendation.verdicts[index].reasons.contains { words.text($0, about: verdict) == build!.sentence })
                // What the row of a copy says, or the answer about the first one.
                let row = [words.text(.tooHighForLeague, about: verdict), words.levelFact(verdict), words.cost(verdict), words.text(.levelUnknown, about: verdict)]
                let final = page.advice[verdict.id]?.final.map { " " + $0 } ?? ""
                #expect(row.contains(level.sentence) || (words.levelFact(verdict) ?? "") + final == level.sentence)
                #expect(targets == nil || targets!.sentence == words.text(words.strictReason(verdict), about: verdict) ?? words.mayMeet(verdict))
                if let record = verdict.record {
                    #expect(standing!.sentence.contains("It wins \(record.wins) of \(record.total) simulated battles"))
                    #expect(facts["\(name).wins.\(page.recommendation.preset.rawValue)"].map { $0.sentence.contains(": \(record.wins) wins, \(record.ties) tie") } != false)
                }
                for result in page.checks[verdict.id]!.targets {
                    guard let fact = facts["\(name).target.\(result.target.id)"] else { continue }
                    #expect(fact.sentence.hasSuffix(". " + page.input.verdict.rarity(of: result.target)))
                    #expect(fact.sentence.localizedCaseInsensitiveContains(": \(result.sentence). "))
                }
            }
        }
    }

    /// What puts one ahead of the next is what the copies are ranked by, and no sentence is said of the wrong copy.
    @Test func pairsAgreeWithTheOrder() throws {
        var seen: Set<String> = []
        for page in try Self.pages() {
            let facts = page.facts(), names = page.input.names, placed = page.recommendation.verdicts.filter { $0.place != nil }
            for (a, b) in zip(placed, placed.dropFirst()) where facts.copies.contains(names[a.id]!) && facts.copies.contains(names[b.id]!) {
                let fact = try #require(facts["pair.\(names[a.id]!)>\(names[b.id]!)"])
                #expect(facts["pair.\(names[b.id]!)>\(names[a.id]!)"] == nil && fact.subject == names[a.id])
                let expected = a.copy.ivs == b.copy.ivs ? "Has the same IVs as " : a.place == b.place ? "Tied with "
                    : a.score?.rank != b.score?.rank ? " by average score: " : a.record != nil ? " by wins: " : " by IV rank: "
                #expect(fact.sentence.contains(expected), "\(fact.sentence)")
                seen.insert(expected)
                if let mine = a.record?.wins, let its = b.record?.wins, its > mine { #expect(fact.sentence.contains(" wins \(its - mine) more.")) }
                #expect(!fact.sentence.contains("build"))
            }
        }
        #expect(seen.isSuperset(of: ["Has the same IVs as ", " by average score: ", " by IV rank: "]), "\(seen)")
    }

    @Test func matchupsAreThoseOfCompare() throws {
        let page = try Self.azumarill(), facts = page.facts("0/15/15 or 12/10/9"), core = try dive(Fixture.azumarill)
        func result(_ ivs: IVs) -> DiveCopyResult { DiveCopyResult(DiveCopy(id: ivs.text, ivs: ivs), in: core, play: .pogodives) }
        let differences = try result(IVs(12, 10, 9)!).differences(to: result(IVs(0, 15, 15)!)).changes
        let gains = differences.count(where: \.isGain)
        #expect(facts["matchups"]!.subject == "0/15/15 instead of 12/10/9")
        #expect(facts["matchups"]!.sentence == "\(differences.count) of 603 simulated battles end differently.")
        #expect(facts["matchups.better"]!.sentence.hasPrefix("Better in \(gains), your shields first: "))
        #expect(facts["matchups.worse"]!.sentence.hasPrefix("Worse in \(differences.count - gains), your shields first: "))
        #expect(facts["matchups"]!.caveats.contains("caveat.matchups"))
        // The wins of the two differ by as much.
        #expect(facts["0/15/15.wins.flat"]!.sentence.hasPrefix("All shields: \(result(IVs(0, 15, 15)!).record(in: .standard)!.wins) wins, "))
    }

    @Test func costs() throws {
        let facts = try Self.azumarill().facts()
        #expect(facts["0/15/15.cost"]!.sentence == "From level 20 to 45.5 it takes \(PowerUpCost(from: 20, to: 45.5)!.text).")
        let now = try #require(Self.azumarill().checks.values.first { $0.ivText == "12/10/9" }).copy.pokemon.cp
        #expect(facts["least"]!.sentence.hasPrefix("Of the 6 copies whose cost is known, 12/10/9 (\(now) CP now) takes the least stardust to its level for Great League: "))
        #expect(facts["0/15/15.cost"]!.caveats == ["caveat.cost"])
        let marill = try Self.page("azumarill", copies: ["Marill 0/15/15@20"]).facts()
        #expect(marill["0/15/15.cost"]!.caveats.contains("caveat.evolving.Marill"))
        let mega = try Self.page("sableye_mega", copies: ["Sableye 4/13/15@20"]).facts()
        #expect(mega["4/13/15.cost"]!.caveats == ["caveat.cost", "caveat.form"] && mega["caveat.form"]!.sentence == "The Mega Evolution itself costs Mega Energy, which is not counted.")
        #expect(mega["4/13/15.level"]!.sentence.hasSuffix(" CP as Sableye (Mega)."))
        let lucky = try Self.page("azumarill", lucky: true, copies: ["0/15/15@20"]).facts()
        #expect(lucky["0/15/15.cost"]!.sentence.contains(PowerUpCost(from: 20, to: 45.5, isLucky: true)!.text))
        let shadow = try Self.page("quagsire_shadow", copies: ["0/15/15@10"]).facts()
        let level = try #require(shadow["0/15/15.level"]!.sentence.firstMatch(of: /to ([\d.]+), for/)).1
        #expect(shadow["0/15/15.cost"]!.sentence.contains(PowerUpCost(from: 10, to: Double(level)!, kind: .shadow)!.text))
        #expect(!shadow["caveat.cost"]!.sentence.contains("purified"))
        // No price without a level or above what can be paid for.
        #expect(try Self.page("azumarill", copies: ["0/15/15@nan"]).facts()["0/15/15.cost"] == nil)
        #expect(try Self.page("wooper", missing: .notPublished, copies: ["12/1/8@23"]).facts()["12/1/8.level"]!.sentence.contains(" CP. As Quagsire it "))
        #expect(try Self.page("florges", .master, copies: ["15/15/15@30"]).facts()["15/15/15.cost"]!.sentence.hasPrefix("From level 30 to 50 it takes "))
        #expect(try Self.page("florges", .master, copies: ["15/15/15@30"]).facts()["15/15/15.cost"]!.caveats.contains("caveat.lastlevel"))
        #expect(try Self.page("medicham", copies: ["0/14/14@51"]).facts()["0/14/14.cost"] == nil)
    }

    @Test func bestBuddies() throws {
        let none = try Self.azumarill().facts()
        #expect(none["buddies"]!.sentence == "A best buddy's extra level is of no use to any of your 6 copies that fit: the limit of 1500 CP comes first.")
        #expect(none["buddies"]!.caveats.isEmpty)
        let some = try Self.page("medicham", copies: ["0/15/15@20", "15/15/15@20", "7/15/13@47"]).facts()
        let sentence = try #require(some["0/15/15.buddy"]?.sentence)
        #expect(sentence.hasPrefix("As your best buddy it could go to level "), "\(sentence)")
        #expect(some["buddies"]!.sentence.contains("0/15/15") && some["buddies"]!.caveats.contains("caveat.buddy"))
        let master = try Self.page("florges", .master, copies: ["15/15/15@30"]).facts()
        #expect(master["15/15/15.buddy"]!.sentence.contains("Only as your best buddy does it reach level 51") && master["buddies"] == nil)
    }

    /// Limits and counts are those of Ultra League, whatever is asked.
    @Test func ultra() throws {
        let page = try Self.page("talonflame_shadow", .ultra, dive: dive(Fixture.talonflame), copies: ["12/13/13@25", "2/14/15@30", "11/6/8@25"])
        let high = try Self.page("florges", .ultra, copies: ["0/14/14@20", "15/15/15@50"])
        for question in Self.questions {
            for fact in page.facts(question).all + high.facts(question).all {
                #expect(!fact.sentence.contains("1500") && !fact.sentence.contains("Great League"), "\(fact.sentence)")
            }
        }
        #expect(page.facts()["12/13/13.standing"]!.sentence.contains(" of 684 simulated battles"))
        #expect(page.facts()["least"]!.sentence.contains("for Ultra League"))
        // Shadow Talonflame stops at level 50 and not at the limit, Florges at the limit.
        #expect(page.facts()["buddies"]!.sentence.hasPrefix("A best buddy's extra level would let "))
        #expect(high.facts()["15/15/15.level"]!.sentence.hasSuffix(" CP. The limit is 2500."))
        #expect(high.facts()["buddies"]!.sentence == "A best buddy's extra level is of no use to your one copy that fits: the limit of 2500 CP comes first.")
    }

    // MARK: What a pick can do

    @Test func unknownFactsAreDropped() throws {
        let page = try Self.azumarill()
        let answer = try #require(page.ask("Tell me", AskSelection(.explain, ["nonsense", "0/15/15.cost", "0/15/15.cost", "caveat.cost", "9/9/9.build"])))
        #expect(answer.facts.map(\.id) == ["0/15/15.cost"] && answer.caveats.map(\.id) == ["caveat.cost"] && answer.picker == .model)
        #expect(page.ask("Tell me", AskSelection(.explain, ["nonsense", "caveat.cost"])) == nil)
        #expect(page.ask("Tell me", AskSelection(.recommend("0/15/15"), [])) == nil)
        #expect(page.ask("Tell me", AskSelection(.recommend("9/9/9"), ["bogus"])) == nil)
        let many = page.facts().pickable.filter { $0.category != .order }.map(\.id)
        #expect(page.ask("Tell me", AskSelection(.explain, many))!.facts.map(\.id) == Array(many.prefix(5)))
    }

    /// Whatever copy is recommended, the first of the app's order is what the answer names.
    @Test func thePickCannotGoAgainstTheOrder() throws {
        for page in try Self.pages() {
            let facts = page.facts("Which is best?")
            for copy in facts.copies {
                guard let some = facts.all.first(where: { $0.subject == copy && $0.category != .caveat }),
                      let answer = AskAnswer(AskSelection(.recommend(copy), [some.id]), from: facts, by: .model) else { Issue.record("no answer"); continue }
                let isBest = page.recommendation.best.contains { page.input.names[$0.id] == copy }
                #expect(answer.isOverruled == !isBest)
                // How the copy does on targets is never left out.
                if let best = facts.best.first, let targets = facts["\(isBest ? copy : best).targets"] { #expect(answer.facts.contains(targets)) }
                if isBest { #expect(answer.pickerText == "Chosen by Apple Intelligence from the app's numbers.") }
                if isBest { #expect(answer.title == page.answer.headline) }
                else if let order = facts["order"] {
                    #expect(answer.pickerText == nil)
                    #expect(answer.title == page.answer.headline && answer.facts.first == order && order.sentence.hasPrefix("The app's own order is "))
                } else { #expect(answer.title == page.answer.headline) }
            }
        }
        // Nor by leaving out that there is an order.
        let quiet = try #require(try Self.azumarill().ask("Which one should I build?", AskSelection(.explain, ["12/10/9.cost"])))
        #expect(quiet.facts.map(\.id) == ["12/10/9.cost", "order"])
    }

    @Test func bothSidesOfAComparisonAreTold() throws {
        for (one, both) in [("matchups.better", ["matchups.better", "matchups.worse"]), ("matchups.worse", ["matchups.worse", "matchups.better"])] {
            #expect(try Self.azumarill().ask("0/15/15 against 12/10/9", AskSelection(.explain, [one]))?.facts.map(\.id) == both)
        }
    }

    /// The on-device model reads all that can be picked, and has room for 4096 tokens: a token is about three characters.
    @Test func theFactsFitTheModel() throws {
        for page in try Self.pages() {
            for question in Self.questions {
                let length = page.facts(question).pickable.reduce(0) { $0 + $1.sentence.count + ($1.subject?.count ?? 0) + 8 }
                #expect(length < 10_000, "\(page.species): \(length)")
            }
        }
    }

    /// Also if it is far down the order.
    @Test func theCheapestCopyIsSetAgainstTheFirst() throws {
        let copies = ["0/15/15@20", "0/14/15@20", "0/15/14@20", "0/13/15@20", "0/15/13@20", "15/0/14@30"]
        let page = try Self.page("azumarill", copies: copies), answer = page.ask("Which should I power up first if I'm short on stardust?")
        #expect(!page.facts().copies.contains("15/0/14") && answer.facts.contains { $0.id.hasPrefix("pair.") && $0.id.hasSuffix(">15/0/14") }, "\(answer.text)")
    }

    @Test func comparisonsSayWhichIsAhead() throws {
        let page = try Self.azumarill(), question = "0/15/15 against 12/10/9"
        for (a, b) in [("0/15/15", "12/10/9"), ("12/10/9", "0/15/15")] {
            let answer = try #require(page.ask(question, AskSelection(.compare(a, b), ["12/10/9.standing"])))
            #expect(answer.facts.map(\.id) == ["pair.0/15/15>12/10/9", "12/10/9.standing"])
        }
        #expect(page.ask(question, AskSelection(.compare("1/1/1", "2/2/2"), ["12/10/9.standing"]))!.facts.count == 1)
    }

    @Test func caveatsAlwaysCome() throws {
        for page in try Self.pages() {
            for question in Self.questions {
                let facts = page.facts(question)
                #expect(Set(facts.all.map(\.id)).count == facts.all.count)
                for fact in facts.pickable {
                    #expect(fact.caveats.allSatisfy { facts[$0]?.category == .caveat })
                    let answer = try #require(AskAnswer(AskSelection(.explain, [fact.id]), from: facts, by: .model))
                    #expect(Set(answer.caveats.map(\.id)).isSuperset(of: fact.caveats))
                }
            }
        }
        // A copy is named with what the game shows for it, unless nobody knows.
        let asked = try Self.page("azumarill", copies: ["0/15/15@nan", "15/0/0@20"]).facts("Which one first?")
        #expect(asked["15/0/0.targets"]!.title!.wholeMatch(of: /15\/0\/0, now \d+ CP, level 20/) != nil && asked["0/15/15.targets"]!.title == "0/15/15")
        let offline = try Self.page("azumarill", missing: .offline, copies: ["0/15/15@nan", "15/0/0@20"]).ask("Which one first?")
        #expect(offline.caveats.contains { $0.sentence == MissingWins.offline.sentence(species: "Azumarill", league: .great) })
        #expect(offline.caveats.contains { $0.sentence.hasPrefix("0/15/15: Its level is unknown.") })
        #expect(try Self.azumarill().ask("is 9/9/9 any good").caveats.first?.sentence == "You have no 9/9/9 among your copies of Azumarill.")
    }

    /// An answer has no number that is not in a fact which was picked, or in a caveat of one.
    @Test func everyNumberIsFromAFact() throws {
        for page in try Self.pages() {
            for question in Self.questions + page.facts().suggestions {
                let facts = page.facts(question), ids = facts.pickable.map(\.id)
                var selections = [facts.selectionByKeywords, AskSelection(.cannotAnswer, ids)]
                for (index, id) in ids.enumerated() {
                    let copy = facts.copies[index % facts.copies.count], other = facts.copies[(index + 1) % facts.copies.count]
                    selections += [AskSelection(.recommend(copy), [id, "777"]), AskSelection(.compare(copy, other), [id]), AskSelection(.explain, Array(ids[index...]))]
                }
                for selection in selections {
                    guard let answer = AskAnswer(selection, from: facts, by: .model) else { continue }
                    let shown = answer.facts + answer.caveats + facts.all.filter { $0.id.hasPrefix("headline") && $0.sentence == answer.title }
                    let known = shown.reduce(into: Set<String>()) { $0.formUnion(Self.numbers(in: ($1.title ?? "") + " " + $1.sentence)) }
                    #expect(Self.numbers(in: answer.text).isSubset(of: known), "\(answer.text)")
                    #expect(shown.allSatisfy { facts[$0.id] == $0 })
                }
            }
        }
    }

    /// Of a copy in a build nobody says that it meets the build, and a loose target is not called strict.
    @Test func honestWords() throws {
        for page in try Self.pages() {
            for fact in page.facts().all {
                let text = fact.sentence
                if fact.category == .build { #expect(!text.localizedCaseInsensitiveContains("meet")) }
                if fact.id.hasSuffix(".targets"), text.hasPrefix("It meets") { #expect(page.checks.values.contains { $0.ivText == fact.subject!.prefix { $0 != " " } && $0.metCount > 0 }) }
                #expect(!text.contains("  ") && !text.contains("..") && !text.contains("nan") && text.hasSuffix("."), "\(text)")
                for word in ["perfect", "optimal", "guarantee"] { #expect(!text.localizedCaseInsensitiveContains(word)) }
            }
        }
        let loose = try Self.page("baxcalibur", .ultra, missing: .notPublished, copies: ["1/15/15@20"]).facts()
        #expect(loose.all.contains { $0.id.contains(".target.") } && !loose.all.contains { $0.sentence.contains("Strict") })
        let withheld = try Self.page("azumarill", missing: .gameDataChanged, copies: Self.copies).facts()
        #expect(!withheld.all.contains { $0.sentence.contains("Build 1") || $0.sentence.contains("has no builds") })
    }

    /// Everything that rests on simulated battles says that some opponents changed since.
    @Test func changedOpponents() throws {
        let changed = try #require(ChangedOpponents(["Medicham"], of: 67, simulatedOn: "Dec 19, 2026"))
        let facts = try Self.page("azumarill", dive: dive(Fixture.azumarill), changedOpponents: changed, copies: Self.copies).facts()
        #expect(facts["caveat.basis"]?.sentence.hasPrefix(changed.sentence + " ") == true)
        for fact in facts.all where fact.id == "headline" || [.wins, .build, .matchups].contains(fact.category) { #expect(fact.caveats.contains("caveat.basis"), "\(fact.id)") }
    }

    // MARK: The keyword match

    @Test func readsIVs() {
        #expect(AskWords.ivs(in: "why is 0/14/6 ahead of 1-15-8, or 0/14/6?") == [IVs(0, 14, 6)!, IVs(1, 15, 8)!])
        #expect(AskWords.ivs(in: "16/0/0, 1/2 and 1/2/3/4 on 12/29/2026").isEmpty)
    }

    @Test(arguments: [
        ("Which one should I power up first?", ["0/15/15.targets", "0/15/15.level", "0/15/15.build", "0/15/15.standing", "pair.0/15/15>1/14/11"]),
        ("which should I power up first if I'm short on stardust?", ["0/15/15.targets", "0/15/15.cost", "least", "pair.0/15/15>12/10/9", "12/10/9.targets"]),
        ("How much candy does 12/10/9 need?", ["12/10/9.cost", "12/10/9.level"]),
        ("why is 0/15/15 ahead of 12/10/9?", ["pair.0/15/15>12/10/9", "matchups", "matchups.better", "matchups.worse"]),
        ("What changes with 0/15/15 instead of 12/10/9?", ["pair.0/15/15>12/10/9", "matchups", "matchups.better", "matchups.worse"]),
        ("is any of these worth a best buddy?", ["buddies"]),
        ("Which targets do they meet?", ["0/15/15.targets", "1/14/11.targets", "8/15/15.targets", "5/5/5.targets", "12/10/9.targets"]),
        ("How many shields battles does 1/14/11 win?", ["1/14/11.standing", "1/14/11.wins.flat", "1/14/11.wins.even", "1/14/11.wins.one_one"]),
        ("Is 15/0/14 in a build?", ["15/0/14.build"]),
        ("What's the weather like?", []),
    ])
    func keywords(_ question: String, _ expected: [String]) throws {
        let page = try Self.azumarill(), answer = page.ask(question)
        #expect(answer.facts.map(\.id) == expected && answer.picker == .keywords && !answer.isOverruled)
        #expect(answer.title == (expected.isEmpty ? AskAnswer.cannotAnswer : question.hasPrefix("Which one") ? page.answer.headline
            : question.hasPrefix("which should") ? page.facts()["headline.cost"]?.sentence : nil))
    }

    /// Who is short on stardust hears the price at once, and which copy needs nothing.
    @Test func headlineWithTheCost() throws {
        let question = "Which should I power up first if I'm short on stardust?"
        let page = try Self.page("azumarill", dive: dive(Fixture.azumarill), copies: ["0/15/15@20", "12/10/9@39.5"]), answer = page.ask(question)
        let first = page.recommendation.verdicts[0].copy.ivs.text
        #expect(answer.title == page.answer.headline + " " + page.answer[.cost]!.spoken && !answer.facts.contains { $0.id == "headline" })
        #expect(answer.facts.contains { $0.id == "\(first).targets" } && answer.caveats.contains { $0.id == "caveat.cost" })
        #expect(first != "0/15/15" || answer.facts.contains { $0.id == "ready" })
        let unsure = try Self.page("azumarill", copies: ["0/15/15@nan", "12/10/9@38", "5/5/5@10"]).ask(question)
        #expect(unsure.title!.contains("0/15/15, if it still fits 1500 CP. Its level is unknown."), "\(unsure.title!)")
    }

    /// Every question that the app proposes has an answer.
    @Test func suggestionsAreAnswered() throws {
        for page in try Self.pages() {
            let suggestions = page.facts().suggestions
            #expect(suggestions.count <= 6 && Set(suggestions).count == suggestions.count)
            for question in suggestions { #expect(!page.ask(question).facts.isEmpty || page.ask(question).title != AskAnswer.cannotAnswer, "\(question)") }
        }
        #expect(try Self.azumarill().facts().suggestions.count == 6)
    }

    @Test func namedCopiesComeFirst() throws {
        let page = try Self.azumarill()
        #expect(page.facts().copies.count == 5 && !page.facts().copies.contains("15/0/14"))
        #expect(page.facts("15/0/14?").copies.contains("15/0/14") && page.input.pair(for: "15/0/14?") != nil)
        let twins = try Self.page("azumarill", copies: ["0/14/8@20", "0/14/8@25"]).facts()
        #expect(Set(twins.copies) == ["0/14/8", "0/14/8 (2)"])
    }
}
