import Foundation

/// Everything that is, or can come from, the same Pokemon: Tinkatink, Tinkatuff and Tinkaton, or Eevee and all it becomes. Shadows are
/// a line of their own. A Mega or Primal form is not a member: it is a page on which the copies of its base are judged too.
public struct SpeciesLine: Sendable {
    public let members: Set<SpeciesID>
    /// What its members become for good and that evolves no further, sorted by id.
    public let finals: [SpeciesID]

    /// - Parameter id: Any member, or a form of one.
    public init(of id: SpeciesID, in table: SpeciesTable) {
        let start = table[id]?.temporary?.base ?? id, isShadow = table[start]?.isShadow
        // The gamemaster lists some shadows after a plain Pokemon, and Megas as if they were evolutions.
        let lines = table.evolution.lines.compactMap { final, line -> (final: SpeciesID, own: [SpeciesID])? in
            let own = line.filter { table[$0]?.isShadow == isShadow && !$0.isTemporaryForm }
            return own.contains(final) ? (final, own) : nil
        }
        var members: Set = [start], finals: Set<SpeciesID> = []
        while let next = lines.first(where: { !finals.contains($0.final) && !members.isDisjoint(with: $0.own) }) {
            members.formUnion(next.own)
            finals.insert(next.final)
        }
        self.members = members
        self.finals = finals.isEmpty ? [start] : finals.sorted { $0.rawValue < $1.rawValue }
    }

    public func copies(in box: [OwnedCopy], _ table: SpeciesTable) -> [OwnedCopy] {
        box.filter { table.id(named: $0.pokemon.species).map(members.contains) == true }
    }

    /// Where its copies are judged in one league: as each final form, and as all else that has builds or targets there.
    /// - Parameter first: The one to begin with, if it is among them.
    public func pages(in engine: VerdictEngine, first: SpeciesID, hasBuilds: (SpeciesID) -> Bool) -> [SpeciesID] {
        let forms = Set(members.flatMap { engine.temporaryForms(of: $0).map(\.id) })
        let others = members.union(forms).subtracting(finals).filter { hasBuilds($0) || !engine.targets(for: $0).isEmpty }
        return (finals + others.sorted { $0.rawValue < $1.rawValue }).sorted { $0 == first && $1 != first }
    }
}

/// Which copies of a line to keep, and why: "Which to keep".
///
/// A union of short lists, each of which its reader can repeat, and no judgment of a copy as a whole. Every place on a list is by
/// facts of its IV spread alone, so the lists stay the same when copies that are on none of them are gone.
public struct KeepList: Sendable {
    /// How many of the first by score and by IV rank are kept in a league. A matter of taste: nothing says that 5 is right. In Master
    /// League without a CP limit all copies end up in the same order, so fewer are of use: 3, so that the IVs next to the first are
    /// not among the others.
    static func count(in league: League) -> Int { league == .master ? 3 : 5 }
    /// How many copies a line must have for the question to come up at all.
    public static let minimumCount = 10
    /// A Pokemon is not caught in the wild above this level, so somebody powered it up, or got it in a trade or as a best buddy.
    static let highestWildLevel = 35.0

    /// Species that hatch from eggs and evolve into one that is caught in the wild as it is. Not in the gamemaster. So a Marill is no
    /// more evolved than a Tinkatink is.
    private static let babies: Set<String> = ["pichu", "cleffa", "igglybuff", "tyrogue", "smoochum", "elekid", "magby", "azurill", "wynaut", "budew",
                                              "chingling", "bonsly", "mime_jr", "happiny", "munchlax", "mantyke"]

    /// One species in one league, with the order of the copies that are or can become it.
    public struct Page: Sendable {
        let species: Species
        let league: League
        let targets: [CheckedTarget]
        let checks: [String: CopyVerdict]
        let ranking: CopyRanking
        /// Lists by score, IV rank and stats are made of it. Otherwise it is only there for its targets.
        let isJudged: Bool
        /// Scores exist but newer game data hides them.
        let isWithheld: Bool
        /// Of the simulations that its scores are from.
        let changedOpponents: ChangedOpponents?

        public init(_ verdict: SpeciesVerdict, _ ranking: CopyRanking, isJudged: Bool, isWithheld: Bool = false, changedOpponents: ChangedOpponents? = nil) {
            self.changedOpponents = changedOpponents
            (species, league, targets, self.ranking, self.isJudged, self.isWithheld) = (verdict.species, verdict.league, verdict.targets, ranking, isJudged, isWithheld)
            checks = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) })
        }

        var hasScores: Bool { ranking.orders[.allShields]?.mode == .score }
        /// Whether it says anything of copies in a league with a CP limit.
        var isLimited: Bool { isJudged && league != .master }

        fileprivate func facts(of ivs: IVs) -> Facts {
            let facts = ranking.spreads[ivs]!
            return Facts(league: league, species: species, score: hasScores ? facts.scores[.allShields] : nil, ivRank: facts.ivRank)
        }

        /// Lower is ahead: by average score, then by wins; without scores, and where those are equal, by IV rank, which no two share.
        fileprivate func key(_ ivs: IVs, _ preset: BuildPreset) -> [Int] {
            let facts = ranking.spreads[ivs]!
            return (hasScores ? [facts.scores[preset]?.rank ?? .max, -(facts.records[preset]?.wins ?? 0)] : []) + [facts.ivRank ?? .max, ivs.index]
        }
    }

    /// Where a copy stands on one page, with all shields.
    public struct Facts: Hashable, Sendable {
        public let league: League
        public let species: Species
        /// Nil without average scores.
        public let score: SpreadFacts.Score?
        public let ivRank: Int?
        fileprivate var key: [Int] { [score == nil ? 1 : 0, score?.rank ?? ivRank ?? .max] }
    }

    public enum Reason: Hashable, Sendable {
        // What the copy is.
        case evolved, lucky
        case level(Double)
        // Places among the player's copies, counting each IV spread once.
        case score(Facts, BuildPreset, place: Int)
        case ivRank(Facts, place: Int)
        /// The first copy that meets it.
        case target(Facts, CheckedTarget)
        // Hedges: for what today's numbers do not ask for.
        case highestAttack(Facts)
        case mostBulk(Facts)

        public enum Kind: Int, CaseIterable, Sendable { case list, own, hedge }
        public var kind: Kind {
            switch self {
            case .evolved, .lucky, .level: .own
            case .score, .ivRank, .target: .list
            case .highestAttack, .mostBulk: .hedge
            }
        }
        var facts: Facts? {
            switch self {
            case .evolved, .lucky, .level: nil
            case .score(let facts, _, _), .ivRank(let facts, _), .target(let facts, _), .highestAttack(let facts), .mostBulk(let facts): facts
            }
        }
    }

    public struct Item: Sendable, Identifiable {
        public let copy: OwnedCopy
        /// Empty for all but the kept ones.
        public let reasons: [Reason]
        /// On the page of its first place on a list, or else where it stands highest. Nil if it fits none.
        public let facts: Facts?
        /// Not kept, and a copy with the same IVs is.
        public let isTwin: Bool
        public var id: UUID { copy.uid }
        /// The strongest of its reasons. Nil for one that is not kept.
        public var kind: Reason.Kind? { reasons.map(\.kind).min { $0.rawValue < $1.rawValue } }
        /// No level, so nothing could be looked up.
        public var isLevelUnknown: Bool { !KeepList.isLevelKnown(copy.pokemon) }
    }

    /// The highest of what is given up on one page.
    public struct GivenUp: Hashable, Sendable {
        /// Of the spread among the others.
        public let facts: Facts
        /// How many points its average is under that of the top copy. Nil without scores.
        public let gap: Double?
    }

    public let kept: [Item]
    /// On none of the lists.
    public let others: [Item]
    /// Too high for Great and Ultra League, or without a level, and kept for nothing else. Look at these yourself.
    public let unchecked: [Item]
    /// For each page that lists are made of and on which an IV spread is given up.
    public let givenUp: [GivenUp]
    /// The pages in Great and Ultra League that have a copy that fits and no scores.
    let withoutScores: [Page]
    /// The pages whose scores are from simulations against opponents that changed since.
    let changedOpponents: [(league: League, species: Species, changed: ChangedOpponents)]
    /// The copies are judged as more than one species, so that words must say which.
    public let hasForms: Bool

    public var count: Int { kept.count + others.count + unchecked.count }
    /// Those of `others` with the IVs of a kept one.
    public var twins: Int { others.count(where: \.isTwin) }

    /// - Parameters:
    ///   - copies: The whole `SpeciesLine`.
    ///   - pages: By league, and in each as `SpeciesLine.pages` gives them.
    public init(_ copies: [OwnedCopy], pages: [Page], in table: SpeciesTable) {
        let known = Dictionary(uniqueKeysWithValues: copies.filter { Self.isLevelKnown($0.pokemon) }.map { ($0.uid.uuidString, $0) })
        let evolved = Dictionary(uniqueKeysWithValues: Set(copies.map(\.pokemon.species)).map { name in (name, table.id(named: name).map { Self.isEvolved($0, table) } ?? false) })
        var reasons = Dictionary(uniqueKeysWithValues: copies.map { ($0.uid.uuidString, Self.ownReasons($0.pokemon, isEvolved: evolved[$0.pokemon.species]!)) })
        let isKeptAnyway = reasons.mapValues { !$0.isEmpty }

        /// The copies that fit a page, by IVs.
        let usable = pages.map { page in
            Dictionary(grouping: page.ranking.orders[.allShields]!.verdicts.filter { $0.place != nil && known[$0.id] != nil }, by: \.copy.ivs)
        }
        for (page, spreads) in zip(pages, usable) {
            /// The one to keep of those with the same IVs: one that is kept anyway, and then the one that costs least.
            func keep(_ ivs: IVs, _ reason: Reason) {
                let same = spreads[ivs]!, anyway = same.filter { isKeptAnyway[$0.id]! }
                let chosen = (anyway.isEmpty ? same : anyway).min { a, b in
                    let costs = (a.cost?.stardust ?? .max, b.cost?.stardust ?? .max), levels = (known[a.id]!.pokemon.level, known[b.id]!.pokemon.level)
                    return costs.0 != costs.1 ? costs.0 < costs.1 : levels.0 != levels.1 ? levels.0 > levels.1 : a.id < b.id
                }!
                reasons[chosen.id]!.append(reason)
            }
            func first(_ count: Int, by key: (IVs) -> [Int]) -> [IVs] {
                Array(spreads.keys.map { ($0, key($0)) }.sorted { $0.1.lexicographicallyPrecedes($1.1) }.prefix(count).map(\.0))
            }
            func first(by stat: (StatTriple) -> Double) -> IVs? {
                spreads.keys.map { ($0, stat(page.ranking.spreads[$0]!.built!.stats), page.key($0, .allShields)) }
                    .min { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2.lexicographicallyPrecedes($1.2) }?.0
            }
            if page.isJudged {
                if page.hasScores {
                    for preset in BuildPreset.allCases {
                        for (place, ivs) in first(preset == .allShields ? Self.count(in: page.league) : 1, by: { page.key($0, preset) }).enumerated() {
                            keep(ivs, .score(page.facts(of: ivs), preset, place: place + 1))
                        }
                    }
                }
                for (place, ivs) in first(Self.count(in: page.league), by: { [page.ranking.spreads[$0]!.ivRank ?? .max, $0.index] }).enumerated() {
                    keep(ivs, .ivRank(page.facts(of: ivs), place: place + 1))
                }
            }
            for target in page.targets {
                let meeting = spreads.filter { $0.value.contains { page.checks[$0.id]?.outcome(of: target.id) == .met } }.keys
                if let ivs = meeting.min(by: { page.key($0, .allShields).lexicographicallyPrecedes(page.key($1, .allShields)) }) {
                    keep(ivs, .target(page.facts(of: ivs), target))
                }
            }
            if page.isLimited {
                if let ivs = first(by: \.attack) { keep(ivs, .highestAttack(page.facts(of: ivs))) }
                if let ivs = first(by: \.bulk) { keep(ivs, .mostBulk(page.facts(of: ivs))) }
            }
        }

        let keptIDs = Set(reasons.filter { !$0.value.isEmpty }.keys), keptSpreads = Set(copies.filter { keptIDs.contains($0.uid.uuidString) }.map(\.pokemon.ivs))
        /// Where each copy stands highest. In Master League only if it fits no other: without a limit every copy has a place there.
        var highest: [String: Facts] = [:], isLimited: Set<String> = []
        for wantsLimited in [true, false] {
            for (page, spreads) in zip(pages, usable) where page.isJudged && page.isLimited == wantsLimited {
                for (ivs, same) in spreads {
                    let facts = page.facts(of: ivs)
                    for copy in same where wantsLimited || !isLimited.contains(copy.id) {
                        if wantsLimited { isLimited.insert(copy.id) }
                        if highest[copy.id].map({ facts.key.lexicographicallyPrecedes($0.key) }) ?? true { highest[copy.id] = facts }
                    }
                }
            }
        }
        var kept: [Item] = [], others: [Item] = [], unchecked: [Item] = []
        for copy in copies {
            let id = copy.uid.uuidString, own = reasons[id]!.enumerated().sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }.map(\.element)
            let item = Item(copy: copy, reasons: own, facts: own.compactMap(\.facts).first ?? highest[id], isTwin: own.isEmpty && keptSpreads.contains(copy.pokemon.ivs))
            if !own.isEmpty { kept.append(item) } else if isLimited.contains(id) { others.append(item) } else { unchecked.append(item) }
        }
        /// As the pages are given, and on each from the top.
        func order(_ item: Item) -> [Int] {
            let page = item.facts.flatMap { facts in pages.firstIndex { $0.league == facts.league && $0.species.id == facts.species.id } } ?? pages.count
            return [item.kind?.rawValue ?? 0, page] + (item.facts?.key ?? []) + [item.copy.pokemon.ivs.index]
        }
        func sorted(_ items: [Item], _ key: (Item) -> [Int]) -> [Item] {
            items.map { ($0, key($0)) }.sorted { $0.1 == $1.1 ? $0.0.copy.pokemon.level > $1.0.copy.pokemon.level : $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
        }
        self.kept = sorted(kept, order)
        self.others = sorted(others) { ($0.facts?.key ?? []) + [$0.copy.pokemon.ivs.index] }
        self.unchecked = sorted(unchecked) { [$0.copy.pokemon.ivs.index] }

        let otherIDs = Set(others.map(\.copy.uid.uuidString))
        givenUp = zip(pages, usable).compactMap { page, spreads in
            guard page.isJudged else { return nil }
            func first(_ holds: (BuildRecommendation.Verdict) -> Bool) -> IVs? {
                spreads.filter { $0.value.contains(where: holds) }.keys.min { page.key($0, .allShields).lexicographicallyPrecedes(page.key($1, .allShields)) }
            }
            let left = spreads.filter { !$0.value.contains { keptIDs.contains($0.id) } && $0.value.contains { otherIDs.contains($0.id) } }.keys
            guard let top = first({ _ in true }), let ivs = left.min(by: { page.key($0, .allShields).lexicographicallyPrecedes(page.key($1, .allShields)) }) else { return nil }
            let facts = page.facts(of: ivs)
            return GivenUp(facts: facts, gap: facts.score.flatMap { mine in page.facts(of: top).score.map { $0.mean.value - mine.mean.value } })
        }
        let limited = zip(pages, usable).filter { $0.isLimited && !$1.isEmpty }.map(\.0)
        withoutScores = limited.filter { !$0.hasScores }
        changedOpponents = limited.compactMap { page in page.hasScores ? page.changedOpponents.map { (page.league, page.species, $0) } : nil }
        hasForms = Set(pages.map(\.species.id)).count > 1
    }

    static func isLevelKnown(_ pokemon: OwnedPokemon) -> Bool { !pokemon.hasNoCP && CPMultiplier.index(of: pokemon.level) != nil }

    /// What is paid for already, or cannot be had again.
    private static func ownReasons(_ pokemon: OwnedPokemon, isEvolved: Bool) -> [Reason] {
        var reasons: [Reason] = []
        if isEvolved { reasons.append(.evolved) }
        if pokemon.isLucky { reasons.append(.lucky) }
        if isLevelKnown(pokemon), pokemon.level > highestWildLevel { reasons.append(.level(pokemon.level)) }
        return reasons
    }

    /// Not the first of its line that is caught. Each of Burmy's cloaks comes after another in the line of Mothim, but is the first in one of
    /// its own.
    static func isEvolved(_ id: SpeciesID, _ table: SpeciesTable) -> Bool {
        let before = table.evolution.lines.values.compactMap { line in line.firstIndex(of: id).map { line[..<$0] } }
        return !before.isEmpty && before.allSatisfy { earlier in
            earlier.contains { table[$0]?.isShadow == table[id]?.isShadow && !babies.contains($0.rawValue.replacing("_shadow", with: "")) }
        }
    }
}

extension StatTriple {
    /// Defense times HP.
    fileprivate var bulk: Double { defense * Double(stamina) }
}
