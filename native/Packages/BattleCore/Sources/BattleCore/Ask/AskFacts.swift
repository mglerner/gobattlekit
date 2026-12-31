import Foundation

/// Something the app has worked out, in a finished sentence. The on-device model picks among these and writes nothing.
public struct AskFact: Hashable, Sendable, Identifiable {
    public enum Category: String, CaseIterable, Sendable {
        case order, build, wins, level, cost, targets, buddy, pair, matchups
        /// What another fact takes for granted. Never picked: it comes with the facts that need it.
        case caveat
    }

    /// The same for the same copies whatever is asked, such as "0/14/6.cost".
    public let id: String
    public let category: Category
    /// The copy, or copies, that the sentence is about: "0/14/6". Shown before the sentence, which can say "it". Nil if
    /// the sentence says so itself.
    public let subject: String?
    public let sentence: String
    /// The ids of the caveats that must be shown with it.
    public let caveats: [String]
}

/// What the Pokemon page and Compare know, to make facts of.
public struct AskInput: Sendable {
    /// Two to six copies in the simulated matchups.
    public struct Matchups: Sendable {
        let comparison: DiveComparison
        let play: DivePlay
        let moveset: String

        /// - Parameters:
        ///   - play: What `comparison` was made with.
        ///   - moveset: "Psycho Cut, Dynamic Punch and Ice Punch"
        public init(_ comparison: DiveComparison, play: DivePlay, moveset: String) {
            (self.comparison, self.play, self.moveset) = (comparison, play, moveset)
        }
    }

    let verdict: SpeciesVerdict
    let recommendations: [BuildPreset: BuildRecommendation]
    let recommendation: BuildRecommendation
    let advice: [String: PowerUpAdvice]
    let missing: MissingWins?
    let changedNames: String
    let basis: String?
    let typedIn: Set<String>
    /// Copies that the question is about unless it names others, by id.
    let focus: [String]
    let checks: [String: CopyVerdict]

    /// Nil without a recommendation for the preset.
    ///
    /// - Parameters:
    ///   - missing: Why there are no wins. Nil if they are counted.
    ///   - changedNames: The species whose game data changed, if builds and wins are withheld for that.
    ///   - basis: What builds and wins rest on: opponents, date and level. Nil without builds.
    ///   - typedIn: The copies that were typed in, by id. Whether those are lucky is not known.
    public init?(_ verdict: SpeciesVerdict, _ recommendations: [BuildPreset: BuildRecommendation], preset: BuildPreset,
                 advice: [String: PowerUpAdvice], missing: MissingWins?, changedNames: String = "", basis: String?,
                 typedIn: Set<String> = [], focus: [String] = []) {
        guard let recommendation = recommendations[preset] else { return nil }
        (self.verdict, self.recommendations, self.recommendation, self.advice) = (verdict, recommendations, recommendation, advice)
        (self.missing, self.changedNames, self.basis, self.typedIn, self.focus) = (missing, changedNames, basis, typedIn, focus)
        checks = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) })
    }

    /// By copy id, what a copy is called: "0/14/6", or "0/14/6 (2)" for the second one with these IVs.
    var names: [String: String] {
        var seen: [IVs: Int] = [:]
        return Dictionary(uniqueKeysWithValues: recommendation.verdicts.map { verdict in
            seen[verdict.copy.ivs, default: 0] += 1
            let count = seen[verdict.copy.ivs]!
            return (verdict.id, verdict.copy.ivs.text + (count > 1 ? " (\(count))" : ""))
        })
    }

    static let maxCopies = 5

    /// The copies to make facts about: those that the question names, those in `focus`, and then the first of the order.
    public func copies(for question: String) -> [String] {
        let named = AskWords.ivs(in: question)
        let all = recommendation.verdicts
        var ids: [String] = []
        for id in named.compactMap({ ivs in all.first { $0.copy.ivs == ivs }?.id }) + focus.filter({ id in all.contains { $0.id == id } }) + all.map(\.id)
        where !ids.contains(id) { ids.append(id) }
        return Array(ids.prefix(Self.maxCopies))
    }

    /// The two that a comparison is about, the one that is ahead first. Nil if fewer than two of them have a place.
    public func pair(for question: String) -> (String, String)? {
        let placed = copies(for: question).compactMap { id in recommendation.verdicts.firstIndex { $0.id == id && $0.place != nil } }.prefix(2).sorted()
        return placed.count == 2 ? (recommendation.verdicts[placed[0]].id, recommendation.verdicts[placed[1]].id) : nil
    }
}

/// The closed list of facts for one question. Every number of an answer is in one of these.
public struct AskFacts: Sendable {
    public let question: String
    public let all: [AskFact]
    /// What to call each copy that there are facts about, the first of the order first.
    public let copies: [String]
    /// The copies in the first place. More than one if it is too close to call.
    let best: [String]
    /// The copy that takes the least stardust. Nil if there is nothing to compare.
    let cheapest: String?
    /// The two copies compared, the one ahead first.
    let pair: (String, String)?
    /// Copies that the question names and that can be asked about.
    let named: [String]
    /// Caveats for every answer: such as that a copy that the question names is not there.
    let always: [String]

    public subscript(id: String) -> AskFact? { all.first { $0.id == id } }
    /// What can be picked.
    public var pickable: [AskFact] { all.filter { $0.category != .caveat } }

    /// - Parameter matchups: Of at least the two copies of `AskInput.pair(for:)`. Nil if there are none.
    public init(_ input: AskInput, question: String, matchups: AskInput.Matchups? = nil) {
        let maker = Maker(input, matchups)
        maker.addGlobal()
        var chosen = input.copies(for: question)
        // An answer about cost names it, so it needs the other facts as well.
        if AskWords.topic(of: question) == .cost, let id = maker.cheapest, !chosen.contains(id) { chosen.append(id) }
        let names = input.names, all = input.recommendation.verdicts
        let verdicts = all.filter { chosen.contains($0.id) }
        let pair = input.pair(for: question)

        for verdict in verdicts { maker.add(verdict, isClose: pair.map { $0 == verdict.id || $1 == verdict.id } ?? true) }
        let placed = verdicts.filter { $0.place != nil }
        for (index, first) in placed.enumerated() { for second in placed.dropFirst(index + 1) { maker.addPair(first, second) } }
        if let pair { maker.addMatchups(pair.0, pair.1) }

        let asked = AskWords.ivs(in: question)
        let strangers = asked.filter { ivs in !all.contains { $0.copy.ivs == ivs } }
        always = strangers.map { ivs in
            maker.caveat("caveat.stranger.\(ivs.text)", "You have no \(ivs.text) among your copies of \(input.verdict.species.name).")
        }
        self.question = question
        self.pair = pair.map { (names[$0]!, names[$1]!) }
        self.all = maker.facts
        cheapest = maker.cheapest.map { names[$0]! }
        copies = verdicts.map { names[$0.id]! }
        best = input.recommendation.best.map { names[$0.id]! }
        named = asked.compactMap { ivs in verdicts.first { $0.copy.ivs == ivs }.map { names[$0.id]! } }
    }
}

/// Makes the sentences, from the templates of the page wherever there is one.
private final class Maker {
    private(set) var facts: [AskFact] = []
    /// The id of the copy that takes the least stardust.
    private(set) var cheapest: String?
    private let input: AskInput
    private let matchups: AskInput.Matchups?
    private let names: [String: String]
    private let words: BuildWords
    private var order: BuildRecommendation { input.recommendation }
    private var species: Species { input.verdict.species }
    private var league: League { input.verdict.league }
    private var placed: [BuildRecommendation.Verdict] { order.verdicts.filter { $0.place != nil } }

    init(_ input: AskInput, _ matchups: AskInput.Matchups?) {
        (self.input, self.matchups) = (input, matchups)
        names = input.names
        words = BuildWords(input.recommendation, species: input.verdict.species.name, league: input.verdict.league, checks: input.checks,
                           advice: input.advice)
    }

    private func add(_ id: String, _ category: AskFact.Category, about subject: String? = nil, _ sentence: String?, _ caveats: [String?] = []) {
        guard let sentence else { return }
        facts.append(AskFact(id: id, category: category, subject: subject, sentence: sentence,
                             caveats: (caveats + [speciesNote]).compactMap(\.self)))
    }

    /// Adds it once, and gives its id.
    @discardableResult
    func caveat(_ id: String, _ sentence: String) -> String {
        if !facts.contains(where: { $0.id == id }) { facts.append(AskFact(id: id, category: .caveat, subject: nil, sentence: sentence, caveats: [])) }
        return id
    }

    // MARK: Caveats

    private var speciesNote: String? { input.verdict.caveat.map { caveat("caveat.species", $0) } }

    /// Why there are no wins, or nil.
    private var missingNote: String? {
        input.missing.map { missing in
            caveat("caveat.missing", missing.sentence(species: species.name, league: league)
                + (input.changedNames.isEmpty ? "" : " Changed: \(input.changedNames)."))
        }
    }

    /// Under everything that rests on builds or simulated battles.
    private var basisNote: String? { input.basis.map { caveat("caveat.basis", "\(order.preset.explanation) \($0)") } }

    /// The order says so when a copy further down wins more.
    private var moreWinsNote: String? {
        order.best.first.flatMap { words.moreWins(than: $0, isNextNamed: false) }.map { caveat("caveat.morewins", $0) }
    }

    private func levelNote(_ verdict: BuildRecommendation.Verdict) -> String? {
        words.text(.levelUnknown, about: verdict).map { caveat("\(names[verdict.id]!).caveat.level", "\(names[verdict.id]!): \($0)") }
    }

    // MARK: Facts about all copies

    func addGlobal() {
        let all = order.verdicts
        let answer = BuildAnswer(order, species: species.name, league: league, checks: input.checks, advice: input.advice,
                                 isWithheld: input.missing == .gameDataChanged)
        let doubts = order.best.map(levelNote)
        add("headline", .order, answer?.headline, [missingNote, moreWinsNote, basisNote] + doubts)

        if placed.count > 1 {
            let shown = 5
            let places = Dictionary(grouping: placed.prefix(shown), by: { $0.place! }).sorted { $0.key < $1.key }.map { _, same in
                CopyVerdict.list(same.map { names[$0.id]! }) + (same.count > 1 ? " (tied)" : "")
            }
            let more = placed.count > shown ? ", then \(placed.count - shown) more" : ""
            add("order", .order, "The app's own order is \(places.joined(separator: ", then "))\(more).", [missingNote, moreWinsNote, basisNote])
        }

        let costs = placed.compactMap { verdict in cost(verdict).map { (verdict: verdict, cost: $0) } }
        if costs.count > 1, let least = costs.min(by: { $0.cost.stardust < $1.cost.stardust }) {
            let which = costs.count == all.count ? "Of your \(all.count) copies" : "Of the \(costs.count) copies whose cost is known"
            cheapest = least.verdict.id
            let same = costs.count { $0.cost.stardust == least.cost.stardust }
            add("least", .cost, "\(which), \(names[least.verdict.id]!) takes the least stardust to its level for \(league.label) League: "
                + "\(PowerUpCost.grouped(least.cost.stardust))\(same > 1 ? ", as \(same - 1 == 1 ? "does one other" : "do \(same - 1) others")" : "").",
                costNotes(least.verdict) + costs.map { luckyNote($0.verdict) })
            // For a question about cost. Only of a first choice in a build.
            if order.best.count == 1, let first = costs.first(where: { $0.verdict.id == order.best[0].id }), first.verdict.placement?.tier.isBuild == true {
                let cheapest = costs.count == placed.count ? "The cheapest" : "The cheapest whose cost is known"
                add("headline.cost", .order, "First choice: \(names[first.verdict.id]!). It takes \(PowerUpCost.grouped(first.cost.stardust)) stardust to its level. "
                    + (first.cost.stardust == least.cost.stardust ? "None costs less\(costs.count == placed.count ? "" : " as far as is known")."
                        : "\(cheapest) is \(names[least.verdict.id]!), for \(PowerUpCost.grouped(least.cost.stardust))."),
                    [missingNote, moreWinsNote, basisNote] + costNotes(first.verdict) + costNotes(least.verdict) + costs.map { luckyNote($0.verdict) })
            }
        }

        let built = placed.filter { !evolvesFirst($0) }
        if league != .master, !built.isEmpty {
            let helped = built.filter { bestBuddy($0) != nil }
            let stop = "the limit of \(league.maxCP) CP comes first"
            let list = CopyVerdict.list(helped.prefix(4).map { names[$0.id]! } + (helped.count > 4 ? ["\(helped.count - 4) more"] : []))
            let sentence = if helped.isEmpty {
                built.count == 1 ? "A best buddy's extra level is of no use to your one copy that fits: \(stop)."
                    : "A best buddy's extra level is of no use to any of your \(built.count) copies that fit: \(stop)."
            } else {
                "A best buddy's extra level would let \(list) go higher." + (helped.count < built.count ? " For the others that fit, \(stop)." : "")
            }
            add("buddies", .buddy, sentence, [helped.isEmpty ? nil : buddyNote])
        }
    }

    // MARK: Facts about one copy

    /// - Parameter isClose: One of the two that a comparison is about, or the only one: with every target and preset.
    func add(_ verdict: BuildRecommendation.Verdict, isClose: Bool) {
        let name = names[verdict.id]!, check = input.checks[verdict.id], doubt = levelNote(verdict)
        func add(_ id: String, _ category: AskFact.Category, _ sentence: String?, _ caveats: [String?] = []) {
            self.add("\(name).\(id)", category, about: name, sentence, caveats)
        }

        if verdict.place != nil {
            let place = [BuildReason.inBuild, .inWideBuildOnly, .inFamilyOnly, .inNoBuild].first { verdict.reasons.contains($0) }
            add("build", .build, words.text(place, about: verdict), [basisNote, doubt])
            add("standing", .wins, words.standing(verdict), [verdict.record == nil ? missingNote : basisNote, doubt])
            if isClose {
                for preset in BuildPreset.allCases {
                    guard let record = input.recommendations[preset]?.verdicts.first(where: { $0.id == verdict.id })?.record else { continue }
                    add("wins.\(preset.rawValue)", .wins, "\(preset.label): \(record.wins) wins, \(record.ties) \(record.ties == 1 ? "tie" : "ties"), \(record.losses) losses.",
                        [basisNote, doubt])
                }
            }
        }

        add("level", .level, words.text(.tooHighForLeague, about: verdict) ?? words.powerUp(verdict)
            ?? words.text(.levelUnknown, about: verdict) ?? words.levelFact(verdict))
        if let cost = cost(verdict) {
            let from = levelText(verdict.copy.level!), to = levelText(min(verdict.built!.level, PowerUpCost.maxLevel))
            add("cost", .cost, cost.isNothing ? "It needs no stardust or candy: " + (check?.scaledNote?.lowercasedFirst ?? "it is at level \(from) already.")
                : "From level \(from) to \(to) it takes \(cost.text).", costNotes(verdict))
        }
        add("buddy", .buddy, buddySentence(verdict, check), [bestBuddy(verdict) != nil ? buddyNote : nil, doubt])

        add("targets", .targets, words.text(words.strictReason(verdict), about: verdict) ?? words.mayMeet(verdict), [targetNote(check)])
        if isClose, let check {
            for result in check.targets {
                add("target.\(result.target.id)", .targets,
                    "\(result.target.name): \(result.sentence.lowercasedFirst). \(input.verdict.rarity(of: result.target))",
                    [targetNote(check), result.target.mayBeOutdated
                        ? caveat("caveat.outdated.\(result.target.id)", "\(result.target.name) may be out of date.") : nil])
            }
        }
    }

    /// If its targets were checked at another level than the order is for.
    private func targetNote(_ check: CopyVerdict?) -> String? {
        if let note = check?.bestBuddyNote { return caveat("\(check!.ivText).caveat.buddy", "\(check!.ivText): \(note)") }
        guard input.verdict.maxLevel > league.maxLevel else { return nil }
        return caveat("caveat.level", "Best buddy levels is on: targets count to level \(levelText(input.verdict.maxLevel)), the order of the copies to level \(levelText(league.maxLevel)).")
    }

    /// Powering it up as it is would be a mistake.
    private func evolvesFirst(_ verdict: BuildRecommendation.Verdict) -> Bool {
        if case .evolveFirst = input.advice[verdict.id] { true } else { false }
    }

    // MARK: Cost

    /// Nil if the level is not known or if it should evolve first.
    private func cost(_ verdict: BuildRecommendation.Verdict) -> PowerUpCost? {
        guard verdict.place != nil, !evolvesFirst(verdict), PowerUpCost.isKnown(for: species.id), let level = verdict.copy.level, let built = verdict.built else { return nil }
        return PowerUpCost(from: level, to: min(built.level, PowerUpCost.maxLevel), kind: species.isShadow ? .shadow : .normal,
                           isLucky: input.checks[verdict.id]?.copy.pokemon.isLucky == true)
    }

    private func luckyNote(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard input.typedIn.contains(verdict.id), !species.isShadow else { return nil }
        return caveat("caveat.lucky", "A lucky one costs half the stardust. The app does not know whether one that was typed in is lucky.")
    }

    private func costNotes(_ verdict: BuildRecommendation.Verdict) -> [String?] {
        guard cost(verdict)?.isNothing == false else { return [] }
        return [
            caveat("caveat.cost", species.isShadow
                ? "One that is your best buddy now costs more than this. The app does not know whether it is."
                : "A purified one costs about a tenth less than this, and one that is your best buddy now costs more. The app knows neither."),
            luckyNote(verdict),
            verdict.built!.level > PowerUpCost.maxLevel
                ? caveat("caveat.lastlevel", "The last level, to \(levelText(verdict.built!.level)), cannot be paid for: only your best buddy gets it.") : nil,
            input.checks[verdict.id]?.stillToEvolve.map { caveat("caveat.evolving.\($0)", "Evolving from \($0) costs candy too, which is not counted.") },
            species.temporary.map { caveat("caveat.form", "The \($0.noun) itself costs \($0.isPrimal ? "Primal" : "Mega") Energy, which is not counted.") },
        ]
    }

    // MARK: Best buddies

    /// What a best buddy's extra level would make of it. Nil if nothing.
    private func bestBuddy(_ verdict: BuildRecommendation.Verdict) -> LeveledStats? {
        guard league != .master, verdict.place != nil, let built = verdict.built,
              let more = IVMath.stats(species.base, verdict.copy.ivs, maxLevel: League.bestBuddyMaxLevel, maxCP: league.maxCP, shadow: species.isShadow),
              more.level > built.level else { return nil }
        return more
    }

    private func buddySentence(_ verdict: BuildRecommendation.Verdict, _ check: CopyVerdict?) -> String? {
        if check?.isBestBuddy == true { return words.text(.tooHighForLeague, about: verdict) }
        guard verdict.place != nil, !evolvesFirst(verdict), let built = verdict.built else { return nil }
        if league == .master { return "You can power it up to level \(levelText(PowerUpCost.maxLevel)). Only as your best buddy does it reach level \(levelText(built.level)), which the numbers here count on." }
        if let more = bestBuddy(verdict) { return "As your best buddy it could go to level \(levelText(more.level)), for \(more.cp) CP\(species.asForm) instead of \(built.cp)." }
        return "A best buddy's extra level is of no use to it: it stops at level \(levelText(built.level)), because of the limit of \(league.maxCP) CP."
    }

    private var buddyNote: String {
        caveat("caveat.buddy", "The builds and wins here are for level \(levelText(league.maxLevel)), so what the extra level wins is not known."
            + (input.verdict.maxLevel > league.maxLevel ? "" : " Best buddy levels in the settings checks the targets with it."))
    }

    // MARK: Facts about two copies

    /// - Parameter first: The one that is ahead, or level with the other.
    func addPair(_ first: BuildRecommendation.Verdict, _ second: BuildRecommendation.Verdict) {
        let a = names[first.id]!, b = names[second.id]!
        let mine = first.record?.wins, theirs = second.record?.wins
        var usesBattles = true
        let sentence: String
        if first.place == second.place {
            sentence = "Tied with \(b): the app finds nothing that puts one ahead."
        } else if let tier = first.placement?.tier, let other = second.placement?.tier, tier != other {
            let more = if let mine, let theirs, theirs > mine {
                " \(b) wins \(theirs - mine) more, but builds rank first here."
            } else { "" }
            sentence = "Comes before \(b) by build: \(first.placement!.chip) against \(other == .outside ? "no build" : second.placement!.chip).\(more)"
        } else if let mine, let theirs, mine != theirs {
            sentence = "Comes before \(b) by wins: \(mine) against \(theirs) of \(first.record!.total) simulated battles."
        } else {
            usesBattles = first.placement != nil || mine != nil
            let ranks = first.rank.flatMap { mine in second.rank.map { ": \(mine) against \($0)" } } ?? ""
            sentence = "Comes before \(b) only by IV rank\(ranks)."
        }
        add("pair.\(a)>\(b)", .pair, about: a, sentence, [usesBattles ? basisNote : nil, first.record == nil ? missingNote : nil, levelNote(first), levelNote(second)])
    }

    /// What changes with the first copy instead of the second, as Compare counts it.
    func addMatchups(_ first: String, _ second: String) {
        guard let matchups, let from = matchups.comparison.copies.first(where: { $0.copy.id == second }),
              let to = matchups.comparison.copies.first(where: { $0.copy.id == first }),
              let differences = try? from.differences(to: to), let total = to.record(preset: order.preset)?.total else { return }
        let subject = "\(names[first]!) instead of \(names[second]!)"
        func isFirm(_ change: DiveDifference) -> Bool { change.bySetting.count > 1 && change.holdsInEverySetting }
        // As in Compare: those that hold in every setting first.
        let counted = differences.changes.filter { order.preset.counts($0.matchup.shields) }
            .sorted { (isFirm($0) ? 0 : 1, $0.matchup.opponent) < (isFirm($1) ? 0 : 1, $1.matchup.opponent) }
        let count = counted.count
        let note = caveat("caveat.matchups", """
            What changes between two copies assumes \(species.name) with \(matchups.moveset), whatever moves yours know, against opponents with \
            PvPoke's moves and default IVs, and no switching. Both sides use the \(matchups.play.label) battle AI.
            """)
        let notes = [basisNote, note, levelNote(order.verdicts.first { $0.id == first }!), levelNote(order.verdicts.first { $0.id == second }!)]
        add("matchups", .matchups, about: subject, count == 0 ? "Nothing changes: all \(total) simulated battles end the same way."
            : "\(count) of \(total) simulated battles \(count == 1 ? "ends" : "end") differently.", notes)
        for isGain in [true, false] {
            let changes = counted.filter { $0.isGain == isGain }
            guard !changes.isEmpty else { continue }
            let shown = 4
            let list = changes.prefix(shown).map { "\($0.matchup.opponent) (\($0.matchup.shields.label))" } + (changes.count > shown ? ["\(changes.count - shown) more"] : [])
            let firm = changes.count(where: isFirm)
            let sure = firm == changes.count ? "" : firm == 0 ? " None is the same in every setup tested: each changes with their IVs or baiting, or was tested one way only."
                : " \(firm) of the \(changes.count) \(firm == 1 ? "is" : "are") the same in every setup tested."
            add(isGain ? "matchups.better" : "matchups.worse", .matchups, about: subject,
                "\(isGain ? "Better" : "Worse") in \(changes.count), your shields first: \(CopyVerdict.list(list)).\(sure)", notes)
        }
    }
}
