import Foundation

/// The card over the copies of a species: which one is best and by what, what it costs, and what else there is to know before choosing.
public struct BuildAnswer: Hashable, Sendable {
    /// One line of the card: a quiet label, and a value.
    public struct Row: Hashable, Sendable, Identifiable {
        public enum Kind: String, CaseIterable, Sendable {
            case score, wins, ivRank
            /// Another copy wins more.
            case moreWins
            /// What it is in the game today, to find it there.
            case now
            /// Of several copies with these IVs.
            case which
            case cost
            /// Another copy that needs nothing.
            case ready
            /// The other presets.
            case shields
            /// What `VerdictEngine` found for the copy that the headline names. Its score says nothing about targets, so a top copy that
            /// misses them all says so too.
            case targets
        }
        public let kind: Kind
        public let label: String
        public let value: String
        /// The same as a sentence, for VoiceOver and for `AskFacts`.
        public let spoken: String
        public var id: Kind { kind }
    }

    /// "Of your 16 copies, all shields": what the headline is about.
    public let eyebrow: String?
    /// "Your best by score: 15/6/10."
    public let headline: String
    /// Of the copies in the first place, if they share it. Nil without builds, or if none fits.
    public let placement: BuildPlacement?
    public let rows: [Row]
    /// Why no copy fits, or that there are no builds.
    public let details: [String]
    /// "Tinkatink, 377 CP": what the copies that the headline names are now, in that order. Empty if a CP is not known.
    let nowShort: [String]
    /// Of the simulations that the order rests on. Nil if none changed.
    public let changedOpponents: ChangedOpponents?

    public subscript(kind: Row.Kind) -> Row? { rows.first { $0.kind == kind } }

    /// Eyebrow, headline and build, for VoiceOver.
    public var spokenTitle: String {
        ([eyebrow.map { $0 + "." }, headline] + [placement?.chip.map { "In \($0)." }] + details).compactMap(\.self).joined(separator: " ")
    }
    /// All of it.
    public var spoken: String { ([spokenTitle, changedOpponents?.sentence].compactMap(\.self) + rows.map(\.spoken)).joined(separator: " ") }

    /// Nil without copies.
    ///
    /// - Parameters:
    ///   - checks: What `VerdictEngine` says of each copy, by the copy's id.
    ///   - advice: What `VerdictEngine` says of powering up each copy, by the copy's id. Nothing means `.asItIs`.
    ///   - isWithheld: Builds exist but are not shown; the page says so once.
    public init?(_ order: BuildRecommendation, species: String, league: League,
                 checks: [String: CopyVerdict], advice: [String: PowerUpAdvice] = [:], isWithheld: Bool = false, changedOpponents: ChangedOpponents? = nil) {
        let words = BuildWords(order, species: species, league: league, checks: checks, advice: advice)
        guard !order.verdicts.isEmpty else { return nil }
        self.changedOpponents = order.first == nil ? nil : changedOpponents
        guard let first = order.first else {
            (eyebrow, placement) = (nil, nil)
            (headline, details) = Self.noneFits(order.verdicts, words)
            let one = order.verdicts.count == 1 ? order.verdicts[0] : nil
            rows = one.map { words.now([$0]) } ?? []
            nowShort = [one.flatMap { checks[$0.id]?.nowShort }].compactMap(\.self)
            return
        }

        let all = order.verdicts.count, usable = order.usableCount, ivs = first.copy.ivs.text
        let shields = order.mode == .ivRank ? nil : order.preset == .oneShield ? order.preset.label : order.preset.label.lowercased()
        eyebrow = usable == 1 ? shields.map { _ in order.preset.label }
            : ["Of your \(usable) copies" + (usable < all ? " that fit" : ""), shields].compactMap(\.self).joined(separator: ", ")

        let doubt = words.isDoubtful(first) ? ", if it still fits \(words.league.maxCP) CP." : "."
        headline = if usable == 1 {
            (all == 1 ? "Your one copy: " : "The one copy that fits: ") + ivs + doubt
        } else if order.isTie {
            "Tied for your best \(order.mode.phrase): " + (order.tops.count == 2 ? "\(ivs) and \(order.tops[1].text)." : "\(ivs), \(order.tops[1].text) and \(order.tops.count - 2) more.")
        } else {
            "Your best \(order.mode.phrase): " + ivs + doubt
        }
        placement = Set(order.best.map { $0.placement?.chip }).count == 1 ? first.placement : nil
        details = first.placement == nil && !isWithheld ? [words.text(.noBuildsKnown, about: first)].compactMap(\.self) : []
        // Of a tie, those that the headline names.
        let named = order.isTie ? order.tops.prefix(2).compactMap { ivs in order.best.first { $0.copy.ivs == ivs } } : [first]
        let now = named.map { checks[$0.id]?.nowShort }
        nowShort = now.contains(nil) ? [] : now.compactMap(\.self)
        rows = words.results(ofFirst: first) + words.now(named) + (order.isTie ? [] : words.effort(first)) + words.others(first) + words.targets()
    }

    private static func noneFits(_ all: [BuildRecommendation.Verdict], _ words: BuildWords) -> (String, [String]) {
        let league = words.league, form = words.asForm
        // Best buddies above level 50 fit the league. Only the order here, like the builds, stops at 50.
        let buddies = all.filter { if case .fits = words.checks[$0.id]?.build { true } else { false } }
        if let buddy = buddies.first {
            if all.count == 1 {
                return ("Your one copy, \(buddy.copy.ivs.text), is a best buddy.",
                        [words.text(.tooHighForLeague, about: buddy), words.text(words.strictReason(buddy), about: buddy)].compactMap(\.self))
            }
            return ("None of your \(all.count) copies has a place in this order.",
                    ["\(buddies.count == 1 ? "One is" : "\(buddies.count) are") above level \(levelText(league.maxLevel)), which only a best buddy reaches"
                        + (buddies.count == all.count ? "." : "; the others are over \(league.maxCP) CP\(form).") + " The order is for level \(levelText(league.maxLevel))."])
        }
        let headline = if all.count == 1 {
            "Your one copy, \(all[0].copy.ivs.text), is \(form.isEmpty ? "too high for \(league.label) League" : "over \(league.maxCP) CP" + form)."
        } else {
            form.isEmpty ? "None of your \(all.count) copies fits \(league.label) League." : "Your \(all.count) copies are all over \(league.maxCP) CP\(form)."
        }
        let reasons = all.compactMap { words.text(.tooHighForLeague, about: $0) }
        return (headline, Set(reasons).count == 1 ? [reasons[0]]
            : [!form.isEmpty ? FormOverLimit.notKnownText : "Each is over \(league.maxCP) CP or above level \(levelText(league.maxLevel))."])
    }

    /// For a row in the Box, which never downloads matchups. If they could still change which copy comes first, it names none.
    /// A line each: the headline, the rank of that copy, and what it is now.
    /// - Parameter missing: Why there are no wins.
    public func row(_ recommendation: BuildRecommendation, missing: MissingWins?) -> String {
        guard recommendation.isFirstSure(missing) else { return "\(recommendation.usableCount) copies. Open the page to order them." }
        // "Best" is only of the player's own: the rank says how good that is.
        let first = recommendation.first, rank: String? = switch recommendation.mode {
        case .score: first?.score.map { "Score rank #\($0.rank) of 4096." }
        case .wins: nil
        case .ivRank: first?.rank.map { "IV rank #\($0) of 4096." }
        }
        return [placement?.chip.map { "\(headline.dropLast()) (\($0))." } ?? headline, rank, nowShort.isEmpty ? nil : "Now \(nowShort.joined(separator: " and ")).",
                missing == .gameDataChanged ? "Old battle results are not shown." : changedOpponents?.short].compactMap(\.self).joined(separator: "\n")
    }
}

extension BuildWords {
    /// What the first place rests on. "Each" of a tie.
    fileprivate func results(ofFirst first: BuildRecommendation.Verdict) -> [BuildAnswer.Row] {
        let each = recommendation.isTie ? " each" : ""
        guard let record = first.record else {
            return first.rank.map { [.init(kind: .ivRank, label: "IV rank", value: "#\($0) of 4096", spoken: "IV rank: number \($0) of 4096.")] } ?? []
        }
        var rows: [BuildAnswer.Row] = []
        if let score = first.score {
            rows.append(.init(kind: .score, label: "Score", value: "\(score.mean.text) avg\(each), #\(score.rank) of 4096",
                              spoken: "Average score \(score.mean.text)\(each), number \(score.rank) of 4096 IV spreads."))
        }
        rows.append(.init(kind: .wins, label: "Wins", value: "\(record.wins) of \(record.total)\(each)",
                          spoken: recommendation.isTie ? "Each wins \(record.wins) of \(record.total) simulated battles." : "\(Self.wins(record).uppercasedStart)."))
        return rows
    }

    /// What the copies that the headline names are in the game today.
    fileprivate func now(_ copies: [BuildRecommendation.Verdict]) -> [BuildAnswer.Row] {
        let texts = copies.compactMap { verdict -> String? in
            guard let check = checks[verdict.id] else { return nil }
            return (copies.count > 1 ? verdict.copy.ivs.text + ": " : "") + check.now + (check.stillToEvolve == nil ? "" : ", still to evolve")
        }
        guard !texts.isEmpty else { return [] }
        let isUnknown = copies.count == 1 && checks[copies[0].id]?.nowShort == nil
        return [.init(kind: .now, label: "Now", value: texts.joined(separator: ". "), spoken: (isUnknown ? "" : "Now ") + texts.joined(separator: ". ") + ".")]
    }

    /// Which of several with the IVs of the first it is. They share the first place, and the one with the least to do comes first.
    private func which(_ first: BuildRecommendation.Verdict) -> BuildAnswer.Row? {
        let twins = recommendation.verdicts.filter { $0.copy.ivs == first.copy.ivs }
        guard twins.count > 1, let check = checks[first.id] else { return nil }
        let alike = twins.filter { checks[$0.id]?.now == check.now }, others = twins.filter { checks[$0.id]?.now != check.now }
        if others.isEmpty {
            return .init(kind: .which, label: "Which", value: "Any of the \(twins.count) with these IVs; they are alike", spoken: "Any of your \(twins.count) with these IVs, which are alike.")
        }
        // By its CP, unless another has the same.
        let cp = check.copy.pokemon.cp, isByCP = cp > 0 && !others.contains { checks[$0.id]?.copy.pokemon.cp == cp }
        let one = (alike.count == 1 ? "the one" : "one of the \(alike.count)") + (isByCP ? " at \(check.copy.pokemon.cpText)" : ": \(check.now)")
        return .init(kind: .which, label: "Which", value: "\(one.uppercasedStart), of \(twins.count) with these IVs", spoken: "Of your \(twins.count) with these IVs, \(one).")
    }

    /// The IVs of another copy, with what the game shows for it: "0/14/11 (1432 CP now)". The first of several with these IVs.
    private func named(_ ivs: IVs) -> String {
        recommendation.verdicts.first { $0.copy.ivs == ivs }.flatMap { checks[$0.id]?.copy.pokemon.ivsNow } ?? ivs.text
    }

    /// What it takes to use the first copy.
    fileprivate func effort(_ first: BuildRecommendation.Verdict) -> [BuildAnswer.Row] {
        let rows = [which(first)].compactMap(\.self)
        guard let spoken = cost(first) else { return rows }
        let final = advice[first.id]?.final.map { ". " + $0 } ?? ""
        func row(_ label: String, _ value: String) -> BuildAnswer.Row { .init(kind: .cost, label: label, value: value + final, spoken: spoken) }
        guard let built = first.built else { return rows }
        let to = levelText(built.level)
        guard let level = first.copy.level else {
            return rows + [row("Level", checks[first.id]?.alwaysFits == true ? "Unknown; plays at \(to) at most" : "Unknown; fits at \(to) or lower")]
        }
        if let from = checks[first.id]?.scaledFrom { return rows + [row("Cost", "None: level \(levelText(from)), plays at \(to)")] }
        if level >= built.level { return rows + [row("Cost", "None: already at level \(levelText(level))")] }
        let kept = advice[first.id]?.kept ?? "", steps = "Level \(levelText(level)) to \(to)"
        guard let cost = first.cost else { return rows + [row("Power-up", steps + kept)] }
        return rows + [row("Cost", "\(steps): \(cost.isNothing ? "only as your best buddy" : cost.parts.joined(separator: ", "))\(kept)")]
    }

    /// "0 of 4 met". Of two that are tied, both. Of a long tie, only the first by name. Empty without targets, or if they were not checked.
    fileprivate func targets() -> [BuildAnswer.Row] {
        let best = recommendation.tops.compactMap { ivs in recommendation.best.first { $0.copy.ivs == ivs } }, shown = best.count == 2 ? best : Array(best.prefix(1))
        func count(_ check: CopyVerdict) -> String {
            check.metCount == 0 && check.possibleCount > 0 ? "\(check.possibleCount) of \(check.targets.count) met, if it still fits \(league.maxCP) CP" : "\(check.metCount) of \(check.targets.count) met"
        }
        let checked = shown.compactMap { checks[$0.id] }.filter { !$0.targets.isEmpty }
        guard !checked.isEmpty, checked.count == shown.count, let spoken = targetsOfFirst() else { return [] }
        let counts = checked.map(count), notes = Set(checked.compactMap(\.outdatedNote)).sorted().map { ". " + $0 }.joined()
        let value = best.count == 1 || best.count == 2 && counts[0] == counts[1] ? counts[0] + (best.count == 2 ? " each" : "")
            : zip(shown, counts).map { "\($0.copy.ivs.text): \($1)" }.joined(separator: ". ")
        return [.init(kind: .targets, label: "Targets", value: value + notes, spoken: spoken)]
    }

    /// Other copies that one should know of: those that win more or need nothing, and the first under other shields.
    fileprivate func others(_ first: BuildRecommendation.Verdict) -> [BuildAnswer.Row] {
        guard recommendation.usableCount > 1, first.record != nil else { return [] }
        let ivs = first.copy.ivs.text, ready = recommendation.firstReady
        func scoreRank(_ verdict: BuildRecommendation.Verdict) -> String? { verdict.score.map { "score rank #\($0.rank)" } }
        var rows: [BuildAnswer.Row] = []
        // If it is the one that needs nothing, the next row says how many more it wins.
        if let most = recommendation.mostWins, most.copy.ivs != ready?.copy.ivs {
            let more = most.record!.wins - first.record!.wins, name = named(most.copy.ivs), rank = scoreRank(most).map { ", \($0)" } ?? ""
            rows.append(.init(kind: .moreWins, label: "More wins", value: "\(name): \(more) more\(rank)", spoken: "\(name) wins \(more) more\(rank)."))
        }

        if let ready, let difference = Self.difference(ready, from: first) {
            let name = named(ready.copy.ivs)
            let what = ready.place == 1 ? "tied for your best" : [scoreRank(ready), difference].compactMap(\.self).joined(separator: ", ")
            rows.append(.init(kind: .ready, label: "No power-up", value: "\(name): \(what)", spoken: "No power-up: \(name), \(what)."))
        } else if recommendation.isTie, first.isReady {
            rows.append(.init(kind: .ready, label: "No power-up", value: ivs, spoken: "\(ivs) needs no power-up."))
        }

        // The same copy for two choices of shields is named once.
        let others = recommendation.otherTops, tops = others.map(\.ivs).reduce(into: [IVs]()) { if !$0.contains($1) { $0.append($1) } }
        func list(_ presets: [BuildPreset]) -> String { CopyVerdict.list(presets.map(\.phrase)) }
        let text = others.isEmpty ? "\(recommendation.isTie ? "\(ivs) is also" : "Also") best with \(list(BuildPreset.allCases.filter { $0 != preset }))."
            : tops.map { ivs in "With \(list(others.filter { $0.ivs == ivs }.map(\.preset))): \(named(ivs)) is best." }.joined(separator: " ")
        rows.append(.init(kind: .shields, label: "Other shields", value: text, spoken: text))
        return rows
    }
}

extension BuildPreset {
    /// "With even shields"
    var phrase: String { self == .oneShield ? label : label.lowercased() }
}

extension BuildRecommendation.Mode {
    /// After "best", which never stands without it.
    var phrase: String {
        switch self {
        case .score: "by score"
        case .wins: "by wins"
        case .ivRank: "by IV rank"
        }
    }
}

extension String {
    fileprivate var uppercasedStart: String { prefix(1).uppercased() + dropFirst() }
}

extension BuildRecommendation {
    /// False if matchups that are not on this phone could still change which copy comes first.
    /// - Parameter missing: Why there are no wins.
    public func isFirstSure(_ missing: MissingWins?) -> Bool { missing != .notOnPhone || usableCount < 2 }

    /// "New best by score: 0/14/6 (804 CP now). It was 1/15/8." After an import, for the same species, league and preset. Nil if the first is as
    /// before or not sure, if there was none, or if the two are not ordered by the same thing.
    /// - Parameter answer: Of this order.
    public func newFirstSentence(_ answer: BuildAnswer? = nil, since before: BuildRecommendation, missing: MissingWins?) -> String? {
        guard isFirstSure(missing), before.isFirstSure(missing), mode == before.mode, let now = tops.first, let old = before.tops.first,
              !before.tops.contains(now) else { return nil }
        return "New best \(mode.phrase): \(now.text)\(answer?.nowShort.first.map { " (\($0) now)" } ?? ""). It was \(old.text)."
            + (answer?.changedOpponents.map { " " + $0.short } ?? "")
    }
}
