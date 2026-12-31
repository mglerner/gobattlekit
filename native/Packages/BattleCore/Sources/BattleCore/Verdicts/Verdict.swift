import Foundation

/// One of the three stats that targets have floors for.
public enum Stat: CaseIterable, Hashable, Sendable {
    case attack, defense, hp

    public var label: String {
        switch self {
        case .attack: "Attack"
        case .defense: "Defense"
        case .hp: "HP"
        }
    }

    /// Where there is little room.
    public var shortLabel: String {
        switch self {
        case .attack: "Atk"
        case .defense: "Def"
        case .hp: "HP"
        }
    }

    /// As it stands in a sentence.
    var noun: String { self == .hp ? "HP" : label.lowercased() }

    public func value(in stats: StatTriple) -> Double {
        switch self {
        case .attack: stats.attack
        case .defense: stats.defense
        case .hp: Double(stats.stamina)
        }
    }

    func floor(in target: Target) -> Double {
        switch self {
        case .attack: target.attack
        case .defense: target.defense
        case .hp: target.stamina
        }
    }

    /// Two decimals, or a whole number of HP.
    public func text(_ value: Double) -> String {
        self == .hp && value == value.rounded() ? "\(Int(value))" : value.formatted(.number.precision(.fractionLength(2)).grouping(.never))
    }
}

/// A target as the screens show it, with where it comes from.
public struct CheckedTarget: Hashable, Sendable, Identifiable {
    /// Unique within a species and league.
    public let id: String
    /// "Defense 145.10" where the file has "Gen bulk 145.10": that it is simulated is said separately.
    public let name: String
    /// Nil if the stored target cannot be read.
    public let target: Target?
    public let provenance: TargetSet.Provenance
    /// Credit, if any was given.
    public let source: String?
    /// The simulations behind it. Nil for a target picked by a person.
    public let vintage: BundledTargets.Vintage?
    /// Only for a bundled target.
    public let label: BundledTargets.Label?
    /// Its species' stats or types are not those that it was computed with.
    let hasChangedSince: Bool

    init(id: String, name: String, target: Target?, provenance: TargetSet.Provenance, source: String?,
         vintage: BundledTargets.Vintage?, label: BundledTargets.Label? = nil, hasChangedSince: Bool = false) {
        (self.id, self.name, self.target, self.provenance, self.source) = (id, name, target, provenance, source)
        (self.vintage, self.label, self.hasChangedSince) = (vintage, label, hasChangedSince)
    }

    /// What a search looks in. Defense targets used to be called "Bulk", and players still say so.
    public var searchName: String { name.hasPrefix("Defense ") ? "\(name) Bulk \(name.dropFirst("Defense ".count))" : name }

    /// Wherever a copy is said to meet it, this is said too.
    public var mayBeOutdated: Bool { hasChangedSince || label?.isPossiblyOutdated == true }

    /// "Strict: only 3 of 4096 IV spreads meet it." ALWAYS shown with a target, because many are out of reach of a
    /// typical copy. Only some are strict: others are loose, or a list of IVs.
    func rarity(_ qualifying: Int, maxLevel: Double) -> String {
        let count = LibraryTarget.rarity(qualifying, maxLevel: maxLevel)
        return label?.tier == .strict ? "Strict: \(count.prefix(1).lowercased())\(count.dropFirst())" : count
    }

    /// `asks` in pieces of a few characters: "Def 145.10+". Nil if it cannot be read. A long list of IVs is only counted.
    public var pills: [String]? {
        guard let target else { return nil }
        var parts = Stat.allCases.filter { $0.floor(in: target) != 0 }.map { "\($0.shortLabel) \($0.text($0.floor(in: target)))+" }
        if let top = target.onlyTop { parts.append("IV rank \(top) or better") }
        if let ivs = target.ivs { parts += ivs.count <= 3 ? ivs.map(\.text) : ["\(ivs.count) listed IV spreads"] }
        return parts.isEmpty ? ["Any IVs"] : parts
    }

    /// "Defense 145.10 or more."
    public var asks: String {
        guard let target else { return "This target cannot be read, so nothing is checked against it." }
        var parts = Stat.allCases.compactMap { stat -> String? in
            let floor = stat.floor(in: target)
            return floor == 0 ? nil : "\(stat.label) \(stat.text(floor)) or more"
        }
        if let top = target.onlyTop { parts.append("IV rank \(top) or better") }
        if let ivs = target.ivs {
            let list = ivs.prefix(6).map { "\($0.attack)/\($0.defense)/\($0.stamina)" }.joined(separator: ", ")
            parts.append("IVs \(list)" + (ivs.count > 6 ? " and \(ivs.count - 6) more" : ""))
        }
        return parts.isEmpty ? "Any IVs." : parts.joined(separator: "; ") + "."
    }
}

/// What keeps a copy from meeting a target.
public enum Shortfall: Hashable, Sendable {
    /// It is this much under the floor.
    case below(Stat, by: Double)
    /// The target names the spreads that will do, and this is not one.
    case notListed(count: Int)
    case rank(Int, needed: Int)

    /// "0.42 defense", after "short by"; or a phrase of its own.
    public var text: String {
        switch self {
        case .below(let stat, let by): "\(Self.amount(by, of: stat)) \(stat.noun)"
        case .notListed(let count): count == 1 ? "not the one listed IV spread" : "not one of the \(count) listed IV spreads"
        case .rank(let rank, let needed): "IV rank \(rank), needs \(needed) or better"
        }
    }

    /// Two decimals; more for a gap that they would show as 0.00 or 0.01, because rounding alone can cause it.
    static func amount(_ gap: Double, of stat: Stat) -> String {
        if stat == .hp && gap == gap.rounded() { return "\(Int(gap))" }
        if gap < 0.0001 { return "less than 0.0001" }
        return gap.formatted(.number.precision(.fractionLength(gap < 0.01 ? 4 : 2)).grouping(.never))
    }
}

public struct TargetVerdict: Hashable, Sendable, Identifiable {
    public enum Outcome: Hashable, Sendable {
        case met
        /// Its CP is not known. It meets the target unless it is already past the league's cap.
        case metIfUnderCap
        /// Every condition that fails, never empty.
        case missed([Shortfall])
        /// The target cannot be read, so nothing meets it.
        case unreadable
    }

    public let target: CheckedTarget
    public let outcome: Outcome

    public var id: String { target.id }
    public var isMet: Bool { outcome == .met }

    /// "Met", or the gap: "Short by 0.42 defense".
    public var sentence: String {
        switch outcome {
        case .met: "Met"
        case .metIfUnderCap: "Met, if it still fits the CP limit"
        case .unreadable: "This target cannot be read, so it was not checked"
        case .missed(let shortfalls): Self.capitalized(Self.gap(shortfalls))
        }
    }

    /// Beside a condition that is said once for all of them: "May meet it" instead of repeating it.
    public var short: String { outcome == .metIfUnderCap ? "May meet it" : sentence }

    /// "short by 0.42 defense and 3 HP", "IV rank 80, needs 20 or better".
    static func gap(_ shortfalls: [Shortfall]) -> String {
        let gaps = shortfalls.filter { if case .below = $0 { true } else { false } }.map(\.text)
        let others = shortfalls.filter { if case .below = $0 { false } else { true } }.map(\.text)
        return ((gaps.isEmpty ? [] : ["short by " + gaps.joined(separator: " and ")]) + others).joined(separator: "; ")
    }

    fileprivate static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// How far off it is, to find the closest miss: the largest gap as a share of its floor. Nil if met or
    /// not a matter of distance.
    fileprivate var distance: Double? {
        guard case .missed(let shortfalls) = outcome, let target = target.target else { return nil }
        var largest = 0.0
        for shortfall in shortfalls {
            guard case .below(let stat, let by) = shortfall else { return nil }
            largest = max(largest, by / stat.floor(in: target))
        }
        return largest
    }
}

/// One of the player's copies, checked against every target of what it would be built as.
///
/// Made only by `VerdictEngine`. Screens show it and work out nothing themselves.
public struct CopyVerdict: Sendable, Identifiable {
    public enum Build: Hashable, Sendable {
        /// Powered up as far as the league allows, with its stat product rank among all spreads. If
        /// `mayBePastCap`, that is only so if the copy is not past the cap already.
        case fits(LeveledStats, rank: Int)
        /// Its CP in this league's form is over the cap already. No target was checked.
        case overCP(Int)
        /// The file has no usable level.
        case unknownLevel
    }

    public let copy: OwnedCopy
    /// Its name now, if it is checked as something else: what it evolves into, or a Mega or Primal form.
    public let evolvesFrom: String?
    /// The same, but nil for one that can take the form as it is.
    public var stillToEvolve: String? { evolvesFrom == builtAs.temporary?.baseName ? nil : evolvesFrom }
    public let build: Build
    /// In the order of the target file. Empty if nothing was checked.
    public let targets: [TargetVerdict]
    /// Simulated targets that were not checked because they are switched off.
    public let switchedOffCount: Int
    /// It was entered without a CP, and a copy with these IVs can be past the cap.
    public let mayBePastCap: Bool
    /// Its level now, if it is judged at a lower one because the game scales a Mega form down.
    let scaledFrom: Double?
    /// The game would lower it if it were over the limit, so it fits whatever its level is.
    let alwaysFits: Bool
    let builtAs: Species
    let league: League
    /// The highest level it was powered up to, if its CP allowed.
    public let maxLevel: Double
    /// It is above the league's level cap already, so it was checked and ranked up to 51 instead. `sentence` says so.
    public let isBestBuddy: Bool

    /// "At level 50.5 it must be a best buddy, so it counts up to level 51." Nil for all others.
    public var bestBuddyNote: String? {
        isBestBuddy ? "At level \(levelText(copy.pokemon.level)) it must be a best buddy, so it counts up to level \(levelText(maxLevel))." : nil
    }

    /// "It is level 45 and plays at level 28.5." Nil for all others.
    public var scaledNote: String? {
        scaledFrom.flatMap { from in stats.map { "It is level \(levelText(from)) and plays at level \(levelText($0.level))." } }
    }

    /// "That target may be out of date." About the targets that `sentence` says are met. Nil if there is no doubt.
    public var outdatedNote: String? {
        let old = reached.filter(\.target.mayBeOutdated).map(\.target.name)
        if old.isEmpty { return nil }
        if old.count < reached.count { return "\(Self.list(old)) may be out of date." }
        return old.count == 1 ? "That target may be out of date." : "Those targets may be out of date."
    }

    public var id: UUID { copy.uid }
    public var ivs: IVs { copy.pokemon.ivs }
    public var ivText: String { "\(ivs.attack)/\(ivs.defense)/\(ivs.stamina)" }
    /// Not counting those that it meets only if it is under the cap.
    public var metCount: Int { targets.count(where: \.isMet) }
    /// Targets met only if the copy is not already past the cap.
    public var possibleCount: Int { targets.count { $0.outcome == .metIfUnderCap } }
    /// The targets met, for certain or if it is under the cap.
    var reached: [TargetVerdict] { targets.filter { $0.isMet || $0.outcome == .metIfUnderCap } }
    /// Never "meets" of a copy that may be past the cap.
    private var meets: String { possibleCount > 0 ? "May meet" : "Meets" }
    private var condition: String { possibleCount > 0 ? ", if it still fits \(league.maxCP) CP" : "" }
    public var stats: LeveledStats? { if case .fits(let stats, _) = build { stats } else { nil } }
    public var rank: Int? { if case .fits(_, let rank) = build { rank } else { nil } }

    public var outcomes: [String: TargetVerdict.Outcome] { Dictionary(targets.map { ($0.id, $0.outcome) }, uniquingKeysWith: { first, _ in first }) }
    /// Nil if it was not checked against this one.
    public func outcome(of target: String) -> TargetVerdict.Outcome? { targets.first { $0.id == target }?.outcome }

    fileprivate func distance(to target: String) -> Double? { targets.first { $0.id == target }?.distance }

    public var closestMiss: TargetVerdict? {
        targets.filter { $0.distance != nil }.min { $0.distance! < $1.distance! }
    }

    /// The sentence without the misses if there is a hit, and without the count if there is none. For lists.
    public var shortSentence: String { noted(shortVerdict) }

    /// "Meets Defense 138.66. Closest miss: Attack 101.32, short by 0.42 attack."
    public var sentence: String { noted(longVerdict) }

    /// `headline` with every reservation. For lists.
    public var notedHeadline: String { noted(headline) }

    /// The answer in a few words: "Meets 1 of 4 targets." `sentence` says which.
    public var headline: String {
        guard case .fits = build, !targets.isEmpty else { return longVerdict }
        let count = targets.count
        func of(_ met: Int) -> String { count == 1 ? "the one target" : met == count ? count == 2 ? "both targets" : "all \(count) targets" : "\(met) of \(count) targets" }
        if metCount > 0 { return "Meets \(of(metCount))." }
        if possibleCount > 0 { return "May meet \(of(possibleCount))\(condition)." }
        return missesAll + "."
    }

    /// "Misses all 4 targets". One that cannot be read is not missed.
    var missesAll: String {
        if targets.contains(where: { $0.outcome == .unreadable }) { return "Meets none of \(targets.count) targets" }
        return "Misses " + (targets.count == 1 ? "the one target" : targets.count == 2 ? "both targets" : "all \(targets.count) targets")
    }

    /// The targets with those met first, then the closest misses.
    public var closestFirst: [TargetVerdict] {
        func order(_ target: TargetVerdict) -> Double {
            switch target.outcome {
            case .met: -2
            case .metIfUnderCap: -1
            case .missed: target.distance ?? .greatestFiniteMagnitude
            case .unreadable: .infinity
            }
        }
        return targets.enumerated().sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.map(\.element)
    }

    private func noted(_ text: String) -> String {
        guard case .fits = build else { return text }
        return ([text] + [outdatedNote, bestBuddyNote, scaledNote].compactMap(\.self)).joined(separator: " ")
    }

    private var shortVerdict: String {
        guard case .fits = build, let miss = closestMiss ?? targets.first(where: { !$0.isMet }) else { return longVerdict }
        if !reached.isEmpty { return "\(meets) \(Self.list(reached.map(\.target.name)))\(condition)." }
        guard case .missed(let shortfalls) = miss.outcome else { return longVerdict }
        return "Misses \(miss.target.name), \(TargetVerdict.gap(shortfalls))."
    }

    static func list(_ names: [String]) -> String {
        names.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    private var longVerdict: String {
        switch build {
        case .overCP(let cp):
            if builtAs.temporary != nil { return "\(cp) CP\(builtAs.asForm), over \(league.maxCP). \(FormOverLimit.notKnownText)" }
            return "Too high: \(cp) CP\(evolvesFrom == nil ? "" : " as \(builtAs.name)"), limit \(league.maxCP)."
        case .unknownLevel:
            return "Its level could not be read, so it was not checked."
        case .fits:
            break
        }
        guard !targets.isEmpty else {
            return switchedOffCount > 0 ? NoTargets.sentence(builtAs.name, league, switchedOff: switchedOffCount) : "No targets for \(builtAs.name) in this league."
        }
        let met = reached.map(\.target.name)
        let missed = targets.filter { target in !reached.contains { $0.id == target.id } }
        if missed.isEmpty { return "\(meets) " + (met.count == 1 ? met[0] : "all \(met.count) targets") + condition + "." }
        let start = met.isEmpty ? "" : "\(meets) \(Self.list(met))\(condition). "
        if missed.count == 1 {
            guard case .missed(let shortfalls) = missed[0].outcome else { return start + "\(missed[0].target.name) cannot be read." }
            return start + "Misses \(missed[0].target.name), \(TargetVerdict.gap(shortfalls))."
        }
        let count = met.isEmpty ? missesAll + ". " : start
        guard let closest = closestMiss, case .missed(let shortfalls) = closest.outcome else {
            return count + (met.isEmpty ? "" : "Misses the other \(missed.count).")
        }
        return count + "\(met.isEmpty ? "Closest" : "Closest miss"): \(closest.target.name), \(TargetVerdict.gap(shortfalls))."
    }
}

extension CopyVerdict {
    /// Why these were not checked, each reason with its own count: "2 are over 1500 CP as Azumarill", "1 has no known level".
    /// - Parameter isOne: There is one copy, already named: "over 1500 CP".
    static func reasons(_ copies: [CopyVerdict], isOne: Bool = false) -> [String] {
        let over = copies.filter { if case .overCP = $0.build { true } else { false } }
        let unknown = copies.count { $0.build == .unknownLevel }, unread = copies.count - over.count - unknown
        func text(_ count: Int, _ verbs: (String, String), _ reason: String) -> String? {
            count == 0 ? nil : isOne ? reason : "\(count) \(count == 1 ? verbs.0 : verbs.1) \(reason)"
        }
        let evolved = over.first { $0.evolvesFrom != nil }.map { " as \($0.builtAs.name)" } ?? ""
        return [text(over.count, ("is", "are"), "over \(copies.first?.league.maxCP ?? 0) CP" + evolved),
                text(unknown, ("has", "have"), "no known level"),
                unread == 0 ? nil : "the target cannot be read"].compactMap(\.self)
    }
}

extension String {
    /// "misses all 4 targets", inside a sentence. "IV rank" stays as it is.
    var lowercasedFirst: String { dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst() }
}

/// What to say where a species has no targets: that there are none, or that they are switched off.
public enum NoTargets {
    /// "There are no targets for Gyarados in Great League."
    public static func sentence(_ species: String, _ league: League, switchedOff count: Int) -> String {
        switch count {
        case 0: "There are no targets for \(species) in \(league.label) League."
        case 1: "The one simulated target for \(species) in \(league.label) League is switched off."
        default: "The \(count) simulated targets for \(species) in \(league.label) League are switched off."
        }
    }

    /// For the whole league.
    public static let switchedOffNote = "Simulated targets are switched off."
}

/// 43.5, or 50 without a decimal.
public func levelText(_ level: Double) -> String { level.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }

/// The reach of one stat in a league, with the floors that targets put on it: one line of the ruler.
public struct StatLine: Hashable, Sendable, Identifiable {
    public struct Tick: Hashable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let value: Double
    }

    public let stat: Stat
    /// From the lowest to the highest that any spread has at its level for this league, widened if a floor or a
    /// copy is outside that.
    public let range: ClosedRange<Double>
    /// Ascending.
    public let ticks: [Tick]

    public var id: Stat { stat }

    public init(stat: Stat, range: ClosedRange<Double>, ticks: [Tick]) { (self.stat, self.range, self.ticks) = (stat, range, ticks) }

    /// For VoiceOver: "106.92; possible from 104.10 to 118.31; Defense 139.48, target met".
    /// - Parameter outcomes: Of the copy with this value, by target id.
    public func spoken(_ value: Double, outcomes: [String: TargetVerdict.Outcome]) -> String {
        let targets = ticks.map { tick in
            let result = switch outcomes[tick.id] {
            case .met: "target met"
            case .metIfUnderCap: "target met if it still fits the CP limit"
            case .missed: "target missed"
            case .unreadable, nil: "target not checked"
            }
            return "\(tick.name), \(result)"
        }
        return ([stat.text(value), "possible from \(stat.text(range.lowerBound)) to \(stat.text(range.upperBound))"] + targets).joined(separator: "; ")
    }

    /// 0 at the left end, 1 at the right.
    public func position(_ value: Double) -> Double {
        let width = range.upperBound - range.lowerBound
        return width > 0 ? min(max((value - range.lowerBound) / width, 0), 1) : 0.5
    }
}

/// How much of what was checked is met.
public enum TargetReach: Hashable, Sendable {
    /// Nothing is missed.
    case all
    case some(Double)
    case none
    /// Nothing was checked, or it depends on a CP that is not known.
    case unchecked
}

/// Everything there is to say about one species in one league: its targets and the player's copies.
public struct SpeciesVerdict: Sendable, Identifiable {
    public let species: Species
    public let league: League
    public let maxLevel: Double
    public let targets: [CheckedTarget]
    /// Simulated targets that are not in `targets` because they are switched off.
    public let switchedOffCount: Int
    /// Most targets met first, then by rank. Those that could not be checked come last.
    public let copies: [CopyVerdict]
    /// Attack, defense, HP.
    public let lines: [StatLine]
    /// How many of the 4096 IV spreads meet each target, by target id.
    public let qualifyingCounts: [String: Int]
    /// Something about this species that the numbers leave out.
    public let caveat: String?

    public var id: SpeciesID { species.id }
    /// "Strict: only 3 of 4096 IV spreads meet it."
    public func rarity(of target: CheckedTarget) -> String { target.rarity(qualifyingCounts[target.id] ?? 0, maxLevel: maxLevel) }
    /// Why there is nothing to check against. Nil if there is.
    public var noTargets: String? {
        targets.isEmpty ? NoTargets.sentence(species.name, league, switchedOff: switchedOffCount) : nil
    }
    /// A Mega or Primal form, and a copy that the game lowers.
    public var hasScaledForm: Bool { copies.contains { $0.scaledFrom != nil } }
    /// The same, if it is not known whether it does.
    public var hasFormOverLimit: Bool { species.temporary != nil && copies.contains { if case .overCP = $0.build { true } else { false } } }
    public var hitCount: Int { copies.count { $0.metCount > 0 } }
    /// Copies without a CP that meet a target only if they are not already past the cap.
    public var possibleCount: Int { copies.count { $0.metCount == 0 && $0.possibleCount > 0 } }

    /// Those that were checked against a target: not too high, and with a known level.
    private var checked: [CopyVerdict] { copies.filter { !$0.targets.isEmpty } }

    /// "Targets: met by 2 of the 8 copies that fit (7/15/13 and 9/15/10). 1 is over 1500 CP." "Your one copy meets 1 of 4 targets."
    /// Says which copies, because the one to power up need not be among them, and never counts one that was not checked as
    /// one that misses.
    public var headline: String {
        if targets.isEmpty { return "\(copies.count) \(copies.count == 1 ? "copy" : "copies")" }
        let checked = checked, left = copies.filter(\.targets.isEmpty), reasons = CopyVerdict.reasons(left)
        if checked.isEmpty {
            if copies.count == 1 { return "Targets not checked: \(CopyVerdict.reasons(left, isOne: true)[0])." }
            return "Targets not checked: " + (reasons.count == 1 ? "all \(reasons[0])" : reasons.joined(separator: ", ")) + "."
        }
        if copies.count == 1 {
            let copy = checked[0]
            return "Your one copy \(copy.metCount + copy.possibleCount == 0 ? copy.missesAll.lowercasedFirst + "." : copy.headline.lowercasedFirst)"
        }
        let names = checked.filter { $0.metCount > 0 }.map(\.ivText)
        let shown = names.count > 3 ? Array(names.prefix(2)) + ["\(names.count - 2) more"] : names
        // That a copy fits is only said if its CP is known.
        let fit = !left.isEmpty && !checked.contains(where: \.mayBePastCap), one = checked.count == 1
        let whom = one ? "the one copy that \(fit ? "fits" : "was checked")"
            : left.isEmpty ? "\(checked.count) copies" : "the \(checked.count) copies that \(fit ? "fit" : "were checked")"
        let met = one ? "\(hitCount == 0 ? "not met" : "met") by \(whom)" : "met by \(hitCount == 0 ? "none" : "\(hitCount)") of \(whom)"
        return ["Targets: " + met + (names.isEmpty ? "" : " (\(CopyVerdict.list(shown)))"),
                possibleCount == 0 ? nil : "\(possibleCount) \(hitCount == 0 ? "" : "more ")may, if \(possibleCount == 1 ? "it still fits" : "they still fit") \(league.maxCP) CP"]
            .compactMap(\.self).joined(separator: ". ") + "." + reasons.map { " \($0)." }.joined()
    }

    /// About the targets that `headline` counts as met. Nil if there is no doubt.
    public var outdatedNote: String? {
        let met = checked.flatMap(\.reached).map(\.target), old = met.count(where: \.mayBeOutdated)
        if old == 0 { return nil }
        if old < met.count { return "Some of those targets may be out of date." }
        return Set(met.map(\.id)).count == 1 ? "That target may be out of date." : "Those targets may be out of date."
    }

    /// `headline` with that doubt, for a row of the Box: "Your one copy meets 2 of 4 targets. Those targets may be out of date."
    public var notedHeadline: String { [headline, outdatedNote].compactMap(\.self).joined(separator: " ") }

    /// For the mark beside `headline`.
    public var reach: TargetReach {
        let checked = checked
        if checked.isEmpty || hitCount == 0 && possibleCount > 0 { return .unchecked }
        if hitCount == 0 { return .none }
        if hitCount < copies.count { return .some(Double(hitCount) / Double(copies.count)) }
        // Every copy meets one. All is said only if no copy misses any.
        let met = checked.reduce(0) { $0 + $1.metCount }, all = checked.reduce(0) { $0 + $1.targets.count }
        return met == all ? .all : .some(Double(met) / Double(all))
    }
}

/// What the player's copies are to one target. A copy that was not checked is never counted as one that misses it.
public struct TargetTally: Sendable {
    public let met: [CopyVerdict]
    /// They meet it only if they are not already past the cap.
    public let possible: [CopyVerdict]
    public let missed: [CopyVerdict]
    /// Too high for the league, without a known level, or against a target that cannot be read.
    public let unchecked: [CopyVerdict]
    private let species: Species

    /// - Parameters:
    ///   - id: The target's.
    ///   - species: The one that it is for.
    public init(_ id: String, _ copies: [CopyVerdict], of species: Species) {
        self.species = species
        func outcome(_ copy: CopyVerdict) -> TargetVerdict.Outcome? { copy.outcome(of: id) }
        met = copies.filter { outcome($0) == .met }
        possible = copies.filter { outcome($0) == .metIfUnderCap }
        missed = copies.filter { if case .missed = outcome($0) { true } else { false } }
        unchecked = copies.filter { [nil, .unreadable].contains(outcome($0)) }
    }

    /// "None of your 3 copies is sure to meet it. 1 may, if it still fits 1500 CP. 1 is over 1500 CP."
    public var sentence: String {
        let all = met.count + possible.count + missed.count + unchecked.count
        if all == 0 { return species.noneInBox }
        if all == 1 {
            if !met.isEmpty { return "Your one copy meets it." }
            if !possible.isEmpty { return "Your one copy may meet it, if it still fits \(possible[0].league.maxCP) CP." }
            return missed.isEmpty ? "Your one copy was not checked: \(CopyVerdict.reasons(unchecked, isOne: true)[0])." : "Your one copy misses it."
        }
        if unchecked.count == all { return "None of your \(all) copies was checked. \(uncheckedSentence!)" }
        var parts: [String] = []
        switch met.count {
        case 0 where possible.isEmpty && unchecked.isEmpty: parts.append("None of your \(all) copies meets it.")
        case 0 where possible.isEmpty: parts.append(missed.count == 1 ? "The one copy that was checked misses it." : "None of the \(missed.count) copies that were checked meets it.")
        case 0: parts.append("None of your \(all) copies is sure to meet it.")
        case let count: parts.append("\(count) of your \(all) copies \(count == 1 ? "meets" : "meet") it.")
        }
        if !possible.isEmpty {
            parts.append("\(possible.count) \(met.isEmpty ? "" : "more ")may, if \(possible.count == 1 ? "it still fits" : "they still fit") \(possible[0].league.maxCP) CP.")
        }
        return (parts + [uncheckedSentence].compactMap(\.self)).joined(separator: " ")
    }

    /// "1 is over 1500 CP. 1 has no known level." Nil if all were checked.
    public var uncheckedSentence: String? {
        unchecked.isEmpty ? nil : CopyVerdict.reasons(unchecked).map { $0 + "." }.joined(separator: " ")
    }

    /// The one that may meet it, or else misses it by least. Nil if none was checked.
    public func closest(to id: String) -> CopyVerdict? {
        possible.first ?? missed.min { ($0.distance(to: id) ?? .infinity) < ($1.distance(to: id) ?? .infinity) }
    }
}

/// The player's whole box in one league.
public struct BoxVerdict: Sendable {
    public let league: League
    /// Species with at least one copy that meets a target, by name.
    public let hits: [SpeciesVerdict]
    /// Species where a copy may meet a target, but its CP is not known, by name.
    public let possible: [SpeciesVerdict]
    /// Species with targets that no copy meets, by name.
    public let misses: [SpeciesVerdict]
    /// Species whose only targets in this league are simulated ones, which are switched off, by name.
    public let switchedOff: [SpeciesVerdict]
    /// Species without targets in this league, by name.
    public let withoutTargets: [SpeciesVerdict]
    /// Whether switching simulated targets off takes any away in this league.
    public let hasSwitchedOff: Bool
    /// Copies whose species the gamemaster does not have. Never dropped silently.
    public let unrecognized: [OwnedCopy]
    public let copyCount: Int
    /// Copies that meet a target. One that is checked as two species, such as two evolutions, counts once.
    public let hitCopyCount: Int
    /// Copies that were checked against at least one target.
    public let checkedCopies: Set<UUID>
    /// Copies already over the league's CP limit as whatever they could be built as. Not checked, and
    /// listed with the others of their species.
    public let pastCap: Set<UUID>
    /// Those of `pastCap` that are only over it once they have evolved.
    let pastCapEvolved: Set<UUID>
    /// Not checked because they have no usable level, or because there is no target for them. With the checked, `pastCap`
    /// and `unrecognized` these are the whole box, and none is in two.
    let withoutLevel, withoutTargetsCount: Int

    /// "8 of 41". Of those that were checked, because one without targets cannot meet any. "None" if none was.
    public var hitFigure: String { checkedCopies.isEmpty ? "None" : "\(hitCopyCount) of \(checkedCopies.count)" }
    /// What `hitFigure` counts.
    public var hitText: String {
        checkedCopies.isEmpty ? "of your Pokemon was checked against a target" : "checked Pokemon \(hitCopyCount == 1 ? "meets" : "meet") a target"
    }
    /// The same of some of them, such as an import: "8 of the 42 checked meet a target".
    public func hitText(among copies: Set<UUID>) -> String {
        let checked = checkedCopies.intersection(copies).count
        if checked == 0 { return "None of these was checked against a target" }
        let hits = Set(all.flatMap { $0.copies.filter { $0.metCount > 0 }.map(\.id) }).intersection(copies).count
        return "\(hits) of the \(checked) checked \(hits == 1 ? "meets" : "meet") a target"
    }
    /// "63 Pokemon in your Box. Not checked: 9 over 1500 CP, 9 without targets". With the checked ones of `hitFigure` the numbers add
    /// up. The app has a style of its own for large ones.
    public func countText(_ number: (Int) -> String = { "\($0)" }) -> String {
        let checked = checkedCopies.count, all = "\(number(copyCount)) Pokemon in your Box"
        if checked == copyCount { return all + (copyCount < 2 ? "" : ", all checked against targets") }
        return all + ". Not checked: " + [(pastCap.count, overText(pastCap, number)), (withoutLevel, "without a known level"),
                                          (withoutTargetsCount, "without targets"), (unrecognized.count, "not recognized")]
            .filter { $0.0 > 0 }.map { "\(number($0.0)) \($0.1)" }.joined(separator: ", ")
    }
    /// After a number of copies that are too high: "over 1500 CP (2 once evolved)", because a Marill is not over it itself.
    public func overText(_ copies: Set<UUID>, _ number: (Int) -> String = { "\($0)" }) -> String {
        let evolved = pastCapEvolved.intersection(copies).count
        return "over \(league.maxCP) CP" + (evolved == 0 ? "" : evolved == copies.count ? " once evolved" : " (\(number(evolved)) once evolved)")
    }
    /// Beside `hitFigure` if the simulated targets are from other game data than the app now uses.
    public static let outdatedText = "Some targets may be out of date"

    public var all: [SpeciesVerdict] { hits + possible + misses + switchedOff + withoutTargets }

    public subscript(id: SpeciesID) -> SpeciesVerdict? {
        all.first { $0.id == id }
    }
}

/// The answer to "what do I type into the game to find more of these".
public enum SearchVerdict: Hashable, Sendable {
    case found(SearchString)
    /// Not one of the 4096 spreads meets the target at this level cap.
    case nothingQualifies
    /// The game cannot search for the species, and its number is not known either.
    case notSearchable

    /// How many of the spreads that the string finds are wanted. ALWAYS shown with the string.
    /// - Parameter any: It is for more than one target.
    public static func honesty(_ search: SearchString, any: Bool = false) -> String {
        "This search finds \(search.matchedCount) IV \(search.matchedCount == 1 ? "spread" : "spreads"); "
            + "\(search.qualifyingCount) \(search.qualifyingCount == 1 ? "meets" : "meet") \(any ? "a" : "the") target."
    }

    /// Under one in twenty.
    public static func isMostlyNoise(_ search: SearchString) -> Bool {
        search.qualifyingCount * 20 < search.matchedCount
    }
}
