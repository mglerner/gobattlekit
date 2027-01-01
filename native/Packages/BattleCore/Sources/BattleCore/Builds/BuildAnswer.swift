import Foundation

/// The card over the copies of a species: which one comes first, by what, and what else there is to know before choosing. Facts only:
/// it never says to power anything up.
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
    /// "Top score: 15/6/10."
    public let headline: String
    /// Of the copies in the first place, if they share it. Nil without builds, or if none fits.
    public let placement: BuildPlacement?
    public let rows: [Row]
    /// What `VerdictEngine` found for the copy that the headline names: "It misses all 4 targets." Always shown with the
    /// headline, because its score says nothing about targets. Nil if there is no such copy.
    public let targets: String?
    /// Why no copy fits, or that there are no builds.
    public let details: [String]
    /// "Tinkatink, 377 CP": what the copies that the headline names are now, in that order. Empty if a CP is not known.
    let nowShort: [String]

    public subscript(kind: Row.Kind) -> Row? { rows.first { $0.kind == kind } }

    /// Eyebrow, headline and build, for VoiceOver.
    public var spokenTitle: String {
        ([eyebrow.map { $0 + "." }, headline] + [placement.map { ($0.tier.isBuild ? "In " : "") + $0.chip + "." }] + details).compactMap(\.self).joined(separator: " ")
    }
    /// All of it.
    public var spoken: String { ([spokenTitle] + rows.map(\.spoken) + [targets].compactMap(\.self)).joined(separator: " ") }

    /// Nil without copies.
    ///
    /// - Parameters:
    ///   - checks: What `VerdictEngine` says of each copy, by the copy's id.
    ///   - advice: What `VerdictEngine` says of powering up each copy, by the copy's id. Nothing means `.asItIs`.
    ///   - isWithheld: Builds exist but are not shown; the page says so once.
    public init?(_ order: BuildRecommendation, species: String, league: League,
                 checks: [String: CopyVerdict], advice: [String: PowerUpAdvice] = [:], isWithheld: Bool = false) {
        let words = BuildWords(order, species: species, league: league, checks: checks, advice: advice)
        guard !order.verdicts.isEmpty else { return nil }
        guard let first = order.first else {
            (eyebrow, placement, targets) = (nil, nil, nil)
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

        let doubt = words.isDoubtful(first) ? ", if it still fits." : "."
        headline = if usable == 1 {
            (all == 1 ? "Your one copy: " : "The one copy that fits: ") + ivs + doubt
        } else if order.isTie {
            "Tied: " + (order.tops.count == 2 ? "\(ivs) and \(order.tops[1].text)." : "\(ivs), \(order.tops[1].text) and \(order.tops.count - 2) more.")
        } else if first.isReady {
            "Use \(ivs)."
        } else {
            switch order.mode {
            case .score: "Top score: " + ivs + doubt
            case .wins: "Most wins: " + ivs + doubt
            case .ivRank: "First by IV rank: " + ivs + doubt
            }
        }
        placement = Set(order.best.map { $0.placement?.chip }).count == 1 ? first.placement : nil
        targets = words.targetsOfFirst()
        details = first.placement == nil && !isWithheld ? [words.text(.noBuildsKnown, about: first)].compactMap(\.self) : []
        // Of a tie, those that the headline names.
        let named = order.isTie ? order.tops.prefix(2).compactMap { ivs in order.best.first { $0.copy.ivs == ivs } } : [first]
        let now = named.map { checks[$0.id]?.nowShort }
        nowShort = now.contains(nil) ? [] : now.compactMap(\.self)
        rows = words.results(ofFirst: first) + words.now(named) + (order.isTie ? [] : words.effort(first)) + words.others(first)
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
    /// - Parameter missing: Why there are no wins.
    public func row(_ recommendation: BuildRecommendation, missing: MissingWins?) -> String {
        guard recommendation.isFirstSure(missing) else { return "\(recommendation.usableCount) copies. Open the page to order them." }
        let now = nowShort.isEmpty ? "" : " Now \(nowShort.joined(separator: " and "))."
        guard let placement, placement.tier.isBuild else { return headline + now }
        return "\(headline.dropLast()) (\(placement.chip)).\(now)"
    }
}

extension BuildWords {
    /// What the first place rests on. "Each" of a tie.
    fileprivate func results(ofFirst first: BuildRecommendation.Verdict) -> [BuildAnswer.Row] {
        // "Use X." does not say by what it is first.
        let isUse = first.isReady && recommendation.usableCount > 1 && !recommendation.isTie, each = recommendation.isTie ? " each" : ""
        guard let record = first.record else {
            return first.rank.map { [.init(kind: .ivRank, label: isUse ? "Top IV rank" : "IV rank", value: "#\($0) of 4096", spoken: "\(isUse ? "Your top IV rank" : "IV rank"): number \($0) of 4096.")] } ?? []
        }
        var rows: [BuildAnswer.Row] = []
        if let score = first.score {
            rows.append(.init(kind: .score, label: isUse ? "Top score" : "Score", value: "\(score.mean.text) avg\(each), #\(score.rank) of 4096",
                              spoken: "\(isUse ? "Your top score: average" : "Average score") \(score.mean.text)\(each), number \(score.rank) of 4096 IV spreads."))
        }
        let isMost = isUse && recommendation.mode == .wins
        rows.append(.init(kind: .wins, label: isMost ? "Most wins" : "Wins", value: "\(record.wins) of \(record.total)\(each)",
                          spoken: isMost ? "Your most wins: \(record.wins) of \(record.total) simulated battles."
                              : recommendation.isTie ? "Each wins \(record.wins) of \(record.total) simulated battles." : "\(Self.wins(record).uppercasedStart)."))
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
        func row(_ label: String, _ value: String) -> BuildAnswer.Row { .init(kind: .cost, label: label, value: value, spoken: spoken) }
        if case .evolveFirst(let text) = advice[first.id] { return rows + [row("Power-up", text)] }
        guard let built = first.built else { return rows }
        let to = levelText(built.level)
        guard let level = first.copy.level else {
            return rows + [row("Level", checks[first.id]?.alwaysFits == true ? "Unknown; plays at \(to) at most" : "Unknown; fits at \(to) or lower")]
        }
        if let from = checks[first.id]?.scaledFrom { return rows + [row("Cost", "None: level \(levelText(from)), plays at \(to)")] }
        if level >= built.level { return rows + [row("Cost", "None: already at level \(levelText(level))")] }
        let kept = if case .ifKept(let name) = advice[first.id] { ", if kept as \(name)" } else { "" }, steps = "Level \(levelText(level)) to \(to)"
        guard let cost = first.cost else { return rows + [row("Power-up", steps + kept)] }
        return rows + [row("Cost", "\(steps): \(cost.isNothing ? "only as your best buddy" : cost.parts.joined(separator: ", "))\(kept)")]
    }

    /// Other copies that one should know of: those that win more or need nothing, and the first under other shields.
    fileprivate func others(_ first: BuildRecommendation.Verdict) -> [BuildAnswer.Row] {
        guard recommendation.usableCount > 1, first.record != nil else { return [] }
        let ivs = first.copy.ivs.text, ready = recommendation.firstReady, most = recommendation.mostWins
        var rows: [BuildAnswer.Row] = []
        /// It wins more, and nothing less.
        func covers(_ verdict: BuildRecommendation.Verdict) -> Bool { recommendation.coversFirst.contains(verdict.copy.ivs) }
        func wins(_ verdict: BuildRecommendation.Verdict) -> Int { verdict.record!.wins - first.record!.wins }

        var values: [String] = [], spoken: [String] = []
        let cover = recommendation.firstCover
        // A copy that the next row names says there how many more it wins.
        for verdict in [most, cover].compactMap(\.self) where verdict.copy.ivs != ready?.copy.ivs && !values.contains(where: { $0.hasPrefix(verdict.copy.ivs.text + " ") || $0.hasPrefix(verdict.copy.ivs.text + ":") }) {
            // One such copy is enough.
            if verdict.id == cover?.id, let most, covers(most), most.id != verdict.id { continue }
            let rank = verdict.score.map { ", score #\($0.rank)" } ?? "", all = covers(verdict)
            values.append("\(named(verdict.copy.ivs)): \(wins(verdict)) more\(rank)" + (all ? ", and all that \(ivs) wins" : ""))
            spoken.append("\(named(verdict.copy.ivs)) wins \(wins(verdict)) more\(all ? ", and all that \(ivs) wins" : "")\(verdict.score.map { ", at score rank \($0.rank)" } ?? "").")
        }
        if !values.isEmpty { rows.append(.init(kind: .moreWins, label: "More wins", value: values.joined(separator: ". "), spoken: spoken.joined(separator: " "))) }

        if let ready, let difference = Self.difference(ready, from: first) {
            let all = covers(ready) ? ", and all that \(ivs) wins" : "", isTied = ready.place == 1
            rows.append(.init(kind: .ready, label: "No power-up", value: "\(named(ready.copy.ivs)): " + (isTied ? "tied for the top" : (ready.score.map { "#\($0.rank), " } ?? "") + difference + all),
                              spoken: "No power-up: \(named(ready.copy.ivs)), " + (isTied ? "tied for the top." : (ready.score.map { "score rank \($0.rank), " } ?? "") + "\(difference)\(all).")))
        } else if recommendation.isTie, first.isReady {
            rows.append(.init(kind: .ready, label: "No power-up", value: ivs, spoken: "\(ivs) needs no power-up."))
        }

        if recommendation.otherTops.isEmpty {
            rows.append(.init(kind: .shields, label: "Shields", value: "\(recommendation.isTie ? "\(ivs) is top" : "Top") in all three settings", spoken: "\(ivs) is at the top with all three shields settings."))
        } else {
            let tops = recommendation.otherTops.map { "\($0.preset.short): \(named($0.ivs))." }
            rows.append(.init(kind: .shields, label: "Other shields", value: tops.joined(separator: " "),
                              spoken: "The top changes with shields. " + recommendation.otherTops.map { "\($0.preset.label): \(named($0.ivs))." }.joined(separator: " ")))
        }
        return rows
    }
}

extension BuildPreset {
    /// "All", "Even", "1v1"
    public var short: String { self == .oneShield ? label : String(label.prefix { $0 != " " }) }
}

extension String {
    fileprivate var uppercasedStart: String { prefix(1).uppercased() + dropFirst() }
}

extension BuildRecommendation {
    /// False if matchups that are not on this phone could still change which copy comes first.
    /// - Parameter missing: Why there are no wins.
    public func isFirstSure(_ missing: MissingWins?) -> Bool { missing != .notOnPhone || usableCount < 2 }

    /// "New top score: 0/14/6 (804 CP now). It was 1/15/8." After an import, for the same species, league and preset. Nil if the first is as
    /// before or not sure, if there was none, or if the two are not ordered by the same thing.
    /// - Parameter answer: Of this order.
    public func newFirstSentence(_ answer: BuildAnswer? = nil, since before: BuildRecommendation, missing: MissingWins?) -> String? {
        guard isFirstSure(missing), before.isFirstSure(missing), mode == before.mode, let now = tops.first, let old = before.tops.first,
              !before.tops.contains(now) else { return nil }
        let what = switch mode { case .score: "top score"; case .wins: "most wins"; case .ivRank: "first by IV rank" }
        return "New \(what): \(now.text)\(answer?.nowShort.first.map { " (\($0) now)" } ?? ""). It was \(old.text)."
    }
}
