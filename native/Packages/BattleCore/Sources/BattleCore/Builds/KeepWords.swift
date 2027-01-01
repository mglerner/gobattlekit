import Foundation

// The words of "Which to keep". It says what the app cannot see, and never to transfer a copy.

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
            case .highestAttack(let facts): key = Key(kind: .hedge, league: facts.league, lead: "Highest attack")
            case .mostBulk(let facts): key = Key(kind: .hedge, league: facts.league, lead: "Most bulk")
            }
            if about[key] == nil { (about[key], keys) = ([], keys + [key]) }
            if let facts, !about[key]!.contains(facts) { about[key]!.append(facts) }
        }
        return keys.map { key in
            let pages = about[key]!, forms = Self.names(pages.map(\.species.name))
            var text = key.lead + (key.league.map { ", \($0.label)" } ?? "")
            if hasForms && !pages.isEmpty { text += " as \(forms)" }
            return Phrase(kind: key.kind, league: key.league, text: text + key.shields)
        }
    }

    /// "Keep 28 of 620."
    public var headline: String {
        if kept.count == count { return count == 1 ? "Keep it." : count == 2 ? "Keep both." : "Keep all \(count)." }
        return "Keep \(kept.count) of \(count)."
    }

    /// The best of the others, a line for each page, in the order of the pages: "Great: score rank #55 at best, 3.5 points under your top copy."
    public var givenUpTexts: [String] {
        givenUp.map { each in
            let facts = each.facts, page = (facts.league.label) + (hasForms ? " as \(facts.species.name)" : "")
            guard let score = facts.score, let gap = each.gap else { return "\(page): IV rank #\(facts.ivRank ?? 0) at best." }
            let points = gap == 0 ? "as high as your top copy" : gap < 0.05 ? "less than 0.1 points under your top copy"
                : "\(gap.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Locale(identifier: "en_US")))) points under your top copy"
            return "\(page): score rank #\(score.rank) at best, \(points)."
        }
    }

    /// What else the card says of the numbers.
    public var notes: [String] {
        [
            twins > 0 ? "\(twins) of the others \(twins == 1 ? "has" : "have") the same IVs as a copy on the list." : nil,
            !unchecked.isEmpty ? "\(unchecked.count) \(unchecked.count == 1 ? "was" : "were") not checked. Look at \(unchecked.count == 1 ? "it" : "them") yourself." : nil,
        ].compactMap(\.self)
    }

    /// "No scores for Kommo-o in Great and Ultra, so IV rank and targets decide there." Nil if every page has scores.
    public var withoutScoresText: String? {
        guard !withoutScores.isEmpty else { return nil }
        let pages = League.allCases.compactMap { league -> (league: String, names: String)? in
            let names = withoutScores.filter { $0.league == league }.map(\.species.name)
            return names.isEmpty ? nil : (league.label, Self.names(names))
        }
        let isSame = Set(pages.map(\.names)).count == 1
        return "No scores " + (isSame ? "for \(pages[0].names) in \(CopyVerdict.list(pages.map(\.league)))" : "in \(CopyVerdict.list(pages.map { "\($0.league) (\($0.names))" }))")
            + ", so IV rank and targets decide there." + (withoutScores.contains(where: \.isWithheld) ? " PvPoke's data changed since the battles were simulated." : "")
    }

    /// "Great: Simulated Dec 19, 2026. 12 of 67 opponents have changed since." A line for each league with such scores, and for each form if
    /// theirs differ.
    public var changedOpponentsTexts: [String] {
        League.allCases.flatMap { league -> [String] in
            let pages = changedOpponents.filter { $0.league == league }
            let sentences = pages.map(\.changed.sentence).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return sentences.map { sentence in
                let forms = Self.names(pages.filter { $0.changed.sentence == sentence }.map(\.species.name))
                return "\(league.label)\(sentences.count > 1 ? " as \(forms)" : ""): \(sentence)"
            }
        }
    }

    /// "Your 620 Tinkatink and Tinkaton"
    public static func title(_ copies: [OwnedCopy]) -> String {
        let counts = Dictionary(grouping: copies, by: \.pokemon.species).mapValues(\.count)
        return "Your \(copies.count) " + names(counts.keys.sorted { (counts[$1]!, $0) < (counts[$0]!, $1) })
    }

    static func names(_ names: [String]) -> String {
        CopyVerdict.list(names.count > 4 ? Array(names.prefix(3)) + ["\(names.count - 3) more"] : names)
    }

    /// Over the others.
    public static let othersNote = "Not on any list. Before you transfer any, check for shinies, costumes, backgrounds and special moves: the app cannot see them."
    public static let uncheckedNote = "On no list, and not among the others either. Look at these yourself."

    /// "How this list is made", a paragraph each.
    public static let rules = [
        "For what it is: evolved, lucky or above level 35.",
        "By the numbers in Great and Ultra: the top \(count(in: .great)) by average score, the top \(count(in: .great)) by IV rank, and the top score with even shields and with 1v1. In Master: the top \(count(in: .master)) by IV rank.",
        "The first copy that meets each target.",
        "Just in case the meta shifts: the highest attack and the most bulk (defense times HP) in Great and Ultra.",
        "Copies with the same IVs count once: one that is kept anyway, or else the one that takes the least stardust.",
        "All of it is from the simulations and stats that the app has. It cannot know future moves or leagues.",
        "The app does not know which copies are shiny, have a costume, a background or a special move, or are marked for PvP in Poke Genie. Check those yourself before transferring any.",
    ]
}
