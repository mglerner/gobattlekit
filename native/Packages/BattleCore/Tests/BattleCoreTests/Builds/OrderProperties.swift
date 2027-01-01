@testable import BattleCore
import Foundation
import Testing

/// The files that ship in the app.
enum AppFiles {
    static let resources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../../App/Resources").standardized
    static let manifest = try! DiveManifest(Data(contentsOf: resources.appending(path: "Dives/dives_manifest.json")))

    static func dive(_ builds: SpeciesBuilds, in league: League) throws -> (core: DiveCore, averages: DiveAverages) {
        let file = try #require(manifest.file(league: league, species: builds.diveSpecies, isShadow: builds.isShadow))
        return (try DiveCore(Data(contentsOf: resources.appending(path: "Dives/\(file.name)")), publishedAs: file),
                try #require(try DiveAverages.read(for: file, in: resources.appending(path: "Averages"))))
    }
}

/// One page as the app has it: the copies, what `VerdictEngine` says of them, and the order of each preset with its card.
struct OrderedPage {
    let verdict: SpeciesVerdict
    let builds: SpeciesBuilds?
    let core: DiveCore?
    let averages: DiveAverages?
    let ranking: CopyRanking
    let advice: [String: PowerUpAdvice]

    let checks: [String: CopyVerdict]
    var species: String { verdict.species.name }

    init(_ engine: VerdictEngine, _ id: SpeciesID, _ owned: [OwnedCopy], builds: SpeciesBuilds?, vintage: BuildVintage?, core: DiveCore? = nil,
         averages: DiveAverages? = nil, table: SpeciesTable) throws {
        let verdict = try #require(engine.verdict(for: id, copies: owned))
        let advice = Dictionary(uniqueKeysWithValues: verdict.copies.map {
            ($0.id.uuidString, engine.powerUpAdvice(for: $0.copy.pokemon, as: id, hasBuilds: builds != nil))
        })
        let states = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, CopyState($0, advice[$0.id.uuidString])) })
        ranking = try #require(CopyRanking(verdict.copies.map(\.diveCopy), states, as: id, in: verdict.league, builds: builds, vintage: vintage,
                                           dive: core, averages: averages, species: table))
        checks = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) })
        (self.verdict, self.builds, self.core, self.averages, self.advice) = (verdict, builds, core, averages, advice)
    }

    func words(_ preset: BuildPreset) -> BuildWords {
        BuildWords(ranking.orders[preset]!, species: species, league: verdict.league, checks: checks, advice: advice)
    }
    func answer(_ preset: BuildPreset = .allShields) -> BuildAnswer? {
        BuildAnswer(ranking.orders[preset]!, species: species, league: verdict.league, checks: checks, advice: advice)
    }

    /// What must be so on every page, worked out again from the dive, the averages and `PowerUpCost`. Gives what is not.
    func violations() -> [String] {
        var found: [String] = []
        for preset in BuildPreset.allCases { found += violations(preset).map { "\(species) \(verdict.league) \(preset): \($0)" } }
        return found
    }

    private func violations(_ preset: BuildPreset) -> [String] {
        let order = ranking.orders[preset]!, usable = order.verdicts.filter { $0.place != nil }
        var found: [String] = []
        func check(_ holds: Bool, _ what: @autoclosure () -> String) { if !holds { found.append(what()) } }
        guard let answer = answer(preset) else { return order.verdicts.isEmpty ? [] : ["no card"] }
        let outcomes = Dictionary(uniqueKeysWithValues: Set(usable.map(\.copy.ivs)).map { ivs in
            (ivs, core.map { core in core.outcomes(of: ivs, play: .pogodives, setting: .standard)!.enumerated().filter { preset.counts(core.shields[$0.offset % core.shields.count]) }.map(\.element) })
        })
        let sums = averages.map { averages in IVs.all.map { averages.mean(of: $0, preset)!.sum } }
        func sum(_ ivs: IVs) -> Int? { sums?[ivs.index] }
        let won = outcomes.mapValues { $0?.count { $0 == .win } }, ranks = Dictionary(usable.map { ($0.copy.ivs, checks[$0.id]!.rank!) }, uniquingKeysWith: { a, _ in a })
        func wins(_ ivs: IVs) -> Int? { won[ivs]! }

        /// As the card names it, with its CP now. Without a CP, only the IVs.
        func shown(_ ivs: IVs) -> String { checks[usable.first { $0.copy.ivs == ivs }!.id]!.copy.pokemon.ivsNow }

        // The mode, and every number.
        check(usable.isEmpty || order.mode == (core == nil ? .ivRank : averages == nil ? .wins : .score), "mode \(order.mode)")
        for copy in usable {
            let ivs = copy.copy.ivs
            check(copy.record?.wins == wins(ivs) && copy.record?.ties == outcomes[ivs]!?.count { $0 == .tie }, "wins of \(ivs.text)")
            check(copy.score?.mean.sum == sum(ivs), "score of \(ivs.text)")
            if let sums, let mine = sum(ivs) { check(copy.score?.rank == 1 + sums.count { $0 > mine }, "score rank of \(ivs.text)") }
            let state = checks[copy.id]!
            if let level = copy.copy.level, let built = copy.built, let cost = copy.cost {
                let again = PowerUpCost(from: min(level, 50), to: min(built.level, 50), kind: verdict.species.isShadow ? .shadow : .normal, isLucky: state.copy.pokemon.isLucky)
                check(cost == again, "cost of \(ivs.text)")
            }
            check(copy.isReady == (copy.copy.level.map { $0 >= copy.built!.level } == true && state.stillToEvolve == nil && !isTrap(copy)), "ready \(ivs.text)")
            check(!(copy.isReady && copy.cost?.isNothing == false), "\(ivs.text) is ready and costs something")
        }

        // Places: 1 and how many are ahead on what the mode ranks by.
        func isAhead(_ a: IVs, _ b: IVs) -> Bool {
            if let a = sum(a), let b = sum(b), a != b { return a > b }
            if let a = wins(a), let b = wins(b) { return a > b }
            return ranks[a]! < ranks[b]!
        }
        let counts = Dictionary(grouping: usable, by: \.copy.ivs).mapValues(\.count)
        for copy in Dictionary(usable.map { ($0.copy.ivs, $0) }, uniquingKeysWith: { a, _ in a }).values {
            let ahead = counts.reduce(0) { $0 + (isAhead($1.key, copy.copy.ivs) ? $1.value : 0) }
            check(copy.place == ahead + 1, "place of \(copy.copy.ivs.text)")
        }
        for group in Dictionary(grouping: usable, by: \.copy.ivs).values { check(Set(group.map(\.place)).count == 1, "the same IVs, other places") }
        check(usable.map { $0.place! } == usable.map { $0.place! }.sorted(), "not in the order of the places")
        check(order.verdicts.dropFirst(usable.count).allSatisfy { $0.place == nil }, "a copy without a place is not last")

        // The card.
        guard let first = usable.first else { return found }
        check(answer[.now]?.value.contains(checks[first.id]!.now) == true, "what the first is now")
        let ivs = first.copy.ivs, mine = wins(ivs)
        check(first.place == 1 && order.first?.id == first.id, "the first is not in place 1")
        check(!usable.contains { isAhead($0.copy.ivs, ivs) }, "something is ahead of the first")
        check(answer.headline.contains(ivs.text), "the headline names another copy")
        let tops = Set(usable.filter { $0.place == 1 }.map(\.copy.ivs))
        check(answer.headline.hasPrefix("Tied for ") == (tops.count > 1), "tied: \(answer.headline)")
        // "Best" always says by what, which is what the copies are ranked by.
        check((usable.count == 1) != answer.headline.contains("our best by \(order.mode == .score ? "score" : order.mode == .wins ? "wins" : "IV rank"): "), "best by: \(answer.headline)")

        if let mine {
            // Whoever wins more is named, with how many.
            let most = usable.compactMap { wins($0.copy.ivs) }.max()!
            let others = [answer[.moreWins]?.spoken, answer[.ready]?.spoken].compactMap(\.self).joined(separator: " ")
            if most > mine {
                let named = Set(usable.map(\.copy.ivs)).filter { wins($0) == most && others.contains($0.text) }
                check(!named.isEmpty && others.contains(/\b(\d+) more/) && others.contains("\(most - mine) more"), "\(most - mine) more wins are not told: \(others)")
            } else { check(!others.contains(" more"), "more wins of nobody: \(others)") }

            let ready = usable.first(where: \.isReady)
            if let ready, !first.isReady {
                let row = answer[.ready]!.spoken, its = wins(ready.copy.ivs)!
                check(row.hasPrefix("No power-up: \(shown(ready.copy.ivs)), "), row)
                if ready.place != 1 { check(row.contains(its == mine ? "as many wins" : "\(abs(its - mine)) \(its < mine ? "fewer" : "more") win"), row) }
            } else { check(answer[.ready] == nil || order.isTie, "a row of no power-up") }

            // The other presets.
            let isOnTop = BuildPreset.allCases.allSatisfy { ranking.orders[$0]!.best.contains { $0.copy.ivs == ivs } }
            if usable.count > 1 {
                check(answer[.shields]!.spoken.lowercased().contains("also best with ") == isOnTop, answer[.shields]!.spoken)
                for other in order.otherTops {
                    let its = ranking.orders[other.preset]!
                    check(its.best.contains { $0.copy.ivs == other.ivs } && !its.best.contains { $0.copy.ivs == ivs }, "\(other)")
                    check(answer[.shields]!.value.contains(": \(shown(other.ivs)) is best.") && answer[.shields]!.value.contains(other.preset.phrase), answer[.shields]!.value)
                }
            }
        }

        // The Box, Check and Ask say the same.
        let row = answer.row(order, missing: nil), words = words(preset)
        check(row.hasPrefix(answer.headline.dropLast()), "Box: \(row)")
        // "Your best" can be poor: its rank is beside it.
        check(order.mode != .score || row.contains("\nScore rank #\(order.first!.score!.rank) of 4096."), "Box: \(row)")
        for copy in usable { check(words.placeOnPage(copy)!.contains(usable.count == 1 && order.verdicts.count == 1 ? "only" : "\(BuildWords.ordinal(copy.place!)) of"), "Check of \(copy.copy.ivs.text)") }
        // Check compares with the page's first other copy, by the average score where there is one.
        if order.mode == .score, usable.count > 1, let first = order.first, usable[1].copy.ivs != first.copy.ivs, checks[first.id]?.rank != nil {
            let text = words.comparison(first) ?? "nothing"
            check(text.contains(" your \(usable[1].copy.ivs.text)") && (usable[1].score!.rank == first.score!.rank || text.contains(": #\(first.score!.rank) against #\(usable[1].score!.rank)"))
                || text.hasPrefix("You already have"), "beside the first: \(text)")
        }
        if let input = AskInput(verdict, ranking.orders, preset: preset, advice: advice, missing: core == nil ? .offline : nil, basis: nil) {
            let facts = AskFacts(input, question: "")
            check(facts["headline"]?.sentence == answer.headline, "Ask: headline")
            check(facts["caveat.morewins"]?.sentence == answer[.moreWins]?.spoken, "Ask: more wins")
            check(facts["ready"]?.sentence == answer[.ready]?.spoken, "Ask: ready")
            check(facts["shields"]?.sentence == answer[.shields]?.spoken, "Ask: shields")
            check(order.isTie || facts["headline.cost"]?.sentence == answer[.cost].map { "\(answer.headline) \($0.spoken)" }, "Ask: cost")
        }

        // The list: by build, a copy is under every build that it is in, and under "Not in a build" if there is none. What the card names
        // is not folded away.
        if let builds = builds?.presets[preset], let page = self.builds, !usable.isEmpty {
            let sections = order.sections(page)
            for build in builds.proper {
                let copies = sections.first { $0.title == build.region.title }?.copies.map(\.id)
                check(copies == usable.filter { build.region.spreads.contains($0.copy.ivs) }.map(\.id), "the copies in \(build.region.title)")
            }
            check(sections.filter { !$0.isBuild }.flatMap(\.copies).map(\.id) == usable.filter { copy in !builds.proper.contains { $0.region.spreads.contains(copy.copy.ivs) } }.map(\.id), "not in a build")
        }
        let short = Set(order.shortList.map(\.copy.ivs))
        for other in Set(usable.map(\.copy.ivs)) where answer[.moreWins]?.spoken.contains("\(shown(other)) wins ") == true {
            check(short.contains(other), "\(other.text) is named and folded away")
        }
        return found
    }

    private func isTrap(_ copy: BuildRecommendation.Verdict) -> Bool { if case .evolveFirst = advice[copy.id] { true } else { false } }
}
