import Foundation

// The words of "Which to keep". Facts only: it never says that a copy is good or bad, and never to transfer one.

extension KeepList.Item {
    /// "Tinkatink, level 20, 476 CP"
    public var state: String {
        let pokemon = copy.pokemon, level = isLevelUnknown ? "level not known" : "level \(levelText(pokemon.level))"
        return "\(pokemon.species), \(level), \(pokemon.cpText)"
    }

    /// Why nothing was said of it.
    public var uncheckedText: String {
        isLevelUnknown ? "Its level is not known." : facts == nil ? "The app has nothing to compare it with." : "Too high for Great and Ultra League."
    }
}

extension KeepList {
    /// A reason in a few words.
    public struct Phrase: Hashable, Sendable, Identifiable {
        public let kind: Reason.Kind
        /// Nil if it is about no league.
        public let league: League?
        public let text: String
        public var id: String { text }
    }

    /// Every reason of a kept copy. What is so of several forms in one league, or with several shields settings, is one phrase.
    public func phrases(_ item: Item) -> [Phrase] {
        struct Key: Hashable {
            let kind: Reason.Kind, league: League?, lead: String
            /// After the league.
            var shields = ""
        }
        struct Page: Hashable { let league: League, id: SpeciesID }
        var tops: [Page: [BuildPreset]] = [:]
        for case .score(let facts, let preset, place: 1) in item.reasons { tops[Page(league: facts.league, id: facts.species.id), default: []].append(preset) }

        var keys: [Key] = [], about: [Key: [Facts]] = [:]
        for reason in item.reasons {
            let facts = reason.facts, count = facts.map { Self.count(in: $0.league) } ?? 0
            var key: Key
            switch reason {
            case .evolved: key = Key(kind: .own, league: nil, lead: "Evolved")
            case .lucky: key = Key(kind: .own, league: nil, lead: "Lucky")
            case .level(let level): key = Key(kind: .own, league: nil, lead: "Level \(levelText(level))")
            case .score(let facts, let preset, let place):
                key = Key(kind: .list, league: facts.league, lead: place == 1 ? "Top score" : "Top \(count) by score")
                let all = place == 1 ? tops[Page(league: facts.league, id: facts.species.id)]! : []
                if all.count == BuildPreset.allCases.count {
                    key.shields = ", all three shields settings"
                } else if preset != .allShields {
                    key.shields = ", " + all.filter { $0 != .allShields }.map { $0 == .oneShield ? $0.label : $0.label.lowercased() }.joined(separator: " and ")
                }
            case .ivRank(let facts, let place): key = Key(kind: .list, league: facts.league, lead: place == 1 ? "Top IV rank" : "Top \(count) by IV rank")
            case .target(let facts, let target): key = Key(kind: .list, league: facts.league, lead: "Meets \(target.name)", shields: target.mayBeOutdated ? " (may be out of date)" : "")
            case .highestAttack(let facts): key = Key(kind: .hedge, league: facts.league, lead: "Hedge: highest attack of your copies")
            case .mostBulk(let facts): key = Key(kind: .hedge, league: facts.league, lead: "Hedge: most bulk of your copies")
            }
            if about[key] == nil { (about[key], keys) = ([], keys + [key]) }
            if let facts, !about[key]!.contains(facts) { about[key]!.append(facts) }
        }
        return keys.map { key in
            let pages = about[key]!, forms = Self.names(pages.map(\.species.name))
            var text = key.lead + (key.league.map { ", \($0.label)" } ?? "")
            if key.kind == .hedge {
                // What it is by today's numbers, always beside it.
                let ranks = pages.map { ($0.score.map { "score rank #\($0.rank)" } ?? "IV rank #\($0.ivRank ?? 0)") + (hasForms ? " as \($0.species.name)" : "") }
                text += " (\(Self.names(ranks)))"
            } else if hasForms && !pages.isEmpty { text += " as \(forms)" }
            return Phrase(kind: key.kind, league: key.league, text: text + key.shields)
        }
    }

    /// "Keep 28 of 620."
    public var headline: String {
        if kept.count == count { return "Keep all \(count)." }
        return "Keep \(kept.count) of \(count)" + (isMoreThanHalf ? ": more than half." : ".")
    }

    /// What is given up, a sentence for each page, in the order of the pages: "Of the 600 others, the top score in Great is #55 of 4096,
    /// 3.5 points under your top copy."
    public var givenUpTexts: [String] {
        givenUp.enumerated().map { index, each in
            let facts = each.facts, page = (facts.league.label) + (hasForms ? " as \(facts.species.name)" : "")
            let start = index > 0 ? "In \(page), the" : "Of the \(others.count) others, the", place = index > 0 ? "" : " in \(page)"
            guard let score = facts.score, let gap = each.gap else { return "\(start) top IV rank\(place) is #\(facts.ivRank ?? 0) of 4096." }
            let points = gap == 0 ? "as high as your top copy" : gap < 0.05 ? "less than 0.1 points under your top copy"
                : "\(gap.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Locale(identifier: "en_US")))) points under your top copy"
            return "\(start) top score\(place) is #\(score.rank) of 4096, \(points)."
        }
    }

    /// What else the card says of the numbers.
    public var notes: [String] {
        [
            others.isEmpty && unchecked.isEmpty ? "Every copy is on a list, so there is nothing to leave out." : nil,
            twins > 0 ? "\(twins) of the others \(twins == 1 ? "has" : "have") the same IVs as a copy on the list." : nil,
            !unchecked.isEmpty ? "\(unchecked.count) \(unchecked.count == 1 ? "was" : "were") not checked. Look at \(unchecked.count == 1 ? "it" : "them") yourself." : nil,
        ].compactMap(\.self)
    }

    /// "Scores are not available for Kommo-o, so this list is by IV rank, targets and hedges alone." Nil if every page has scores.
    public var withoutScoresText: String? {
        guard !withoutScores.isEmpty else { return nil }
        let pages = League.allCases.compactMap { league -> String? in
            let names = withoutScores.filter { $0.league == league }.map(\.species.name)
            return names.isEmpty ? nil : "\(league.label) (\(Self.names(names)))"
        }
        let reason = withoutScores.contains(where: \.isWithheld) ? " The game changed since some of them were simulated." : ""
        let everywhere = withoutScores.count == limitedPages, names = Set(withoutScores.map(\.species.name)).sorted()
        return (everywhere ? "Scores are not available for \(Self.names(names)), so this list is by IV rank, targets and hedges alone."
            : "Scores are not available in \(CopyVerdict.list(pages)), so there it is by IV rank, targets and hedges alone.") + reason
    }

    /// "Your 620 Tinkatink and Tinkaton"
    public static func title(_ copies: [OwnedCopy]) -> String {
        let counts = Dictionary(grouping: copies, by: \.pokemon.species).mapValues(\.count)
        return "Your \(copies.count) " + names(counts.keys.sorted { (counts[$1]!, $0) < (counts[$0]!, $1) })
    }

    private static func names(_ names: [String]) -> String {
        CopyVerdict.list(names.count > 4 ? Array(names.prefix(3)) + ["\(names.count - 3) more"] : names)
    }

    /// Over the others.
    public static let othersNote = "On none of the lists. That is no advice to transfer them."
    public static let uncheckedNote = "On no list, and not among the others either. Look at these yourself."

    /// "How this list is made", a paragraph each.
    public static let rules = [
        "For what it is: evolved, lucky or above level 35.",
        "By the numbers in Great and Ultra: the top \(count(in: .great)) by average score, the top \(count(in: .great)) by IV rank, and the top score with even shields and with 1v1. In Master: the top \(count(in: .master)) by IV rank.",
        "The first copy that meets each target.",
        "Hedges, which are no prediction: the highest attack and the most bulk (defense times HP) in Great and Ultra.",
        "Copies with the same IVs count once: one that is kept anyway, or else the one that takes the least stardust.",
        "All of it is from today's simulations and stats. It cannot know future moves or leagues.",
        "The app does not know which copies are shiny, have a costume, a background or a special move, or are marked for PvP in Poke Genie. Check those yourself before transferring any.",
    ]
}
