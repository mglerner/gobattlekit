import Foundation

// Fixed sentences around the facts of a `BuildRecommendation`. Nothing here judges: whether a copy meets a
// target is `VerdictEngine`'s answer, where it sits among the builds is `BuildPlacement`'s.

extension IVs {
    /// "0/14/8"
    public var text: String { "\(attack)/\(defense)/\(stamina)" }
}

extension BuildPreset {
    public var label: String {
        switch self {
        case .allShields: "All shields"
        case .evenShields: "Even shields"
        case .oneShield: "1v1"
        }
    }

    /// "It is in Build 1 (even shields)."
    var aside: String { self == .oneShield ? "1v1 only" : label.lowercased() }

    /// What it counts.
    public var explanation: String {
        switch self {
        case .allShields: "All 9 shield scenarios count: 0 to 2 shields each."
        case .evenShields: "Only battles with the same number of shields on both sides count: 0v0, 1v1 and 2v2."
        case .oneShield: "Only battles with 1 shield on each side count."
        }
    }
}

extension BuildRegion {
    /// Of a build proper: "Build 1" for "Build 1 (primary)".
    public var shortName: String { name.firstIndex(of: "(").map { name[..<$0].trimmingCharacters(in: .whitespaces) } ?? name }

    /// Over its card: "Build 1 (main)".
    public var title: String {
        name.replacing("(primary)", with: "(main)").replacing("(fork)", with: "(alternative)").replacing("(bulk)", with: "(bulky)")
    }
}

extension DiveMean {
    /// "523.2"
    public var text: String { value.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Locale(identifier: "en_US"))) }
}

/// The words that everything here is about, in one line each.
public enum Gloss {
    public static let build = "A build: IVs that share a set of simulated wins."
    /// Where there is room for what it is not.
    public static let builds = build + " Being in one does not mean that a copy meets a target."
    public static let target = "A target: a stat goal. Most are hard to meet."
    public static let score = "Average score: PvPoke's battle rating, 0 to 1000, over all counted battles. In one battle, over 500 is a win."
    public static let scoreRank = "Score rank: the place of that average among all 4096 IV spreads. 1 is the highest."
    public static let ivRank = "IV rank: the place by attack times defense times HP at the league's limit. 1 is the highest."
    /// Where a dive has no `DiveAverages`.
    public static let winsOnly = "This dive has wins but no average scores, so copies are ordered by wins."

    /// On the page of a Mega or Primal form. Nil for all others.
    public static func form(_ page: SpeciesVerdict) -> String? {
        page.species.temporary.map {
            "A \($0.noun) keeps IVs and level and raises CP. The CP that a copy has now is what the game shows; every other CP here is as \(page.species.name)."
                + (page.hasScaledForm ? " In the Mega leagues the game lowers a CP over the limit for the battle; this app assumes to the highest level that fits." : "")
                + (page.hasFormOverLimit ? " Builds and wins here are for one of \(page.league.maxCP) CP or less." : "")
        }
    }
}

extension Build {
    /// "Any IVs here win 12 of the 23 even-shield battles that depend on IVs."
    /// - Parameter isOld: Some of the opponents have changed since. Then it says what was so.
    public func promise(in preset: PresetBuilds, isOld: Bool = false) -> String {
        let shields = switch preset.preset { case .allShields: ""; case .evenShields: "even-shield "; case .oneShield: "1v1 " }
        return "Any IVs here \(isOld ? "won" : "win") \(guaranteedInPreset) of the \(preset.decisionMatchups) \(shields)battles that \(isOld ? "depended" : "depend") on IVs."
    }

    /// The rest of it: "Over all shields it is 23 of 50. 17 of those 23 also hold with other opponent IVs and baiting."
    public func promiseDetails(in preset: PresetBuilds, of species: SpeciesBuilds) -> String? {
        let sure = region.guaranteed
        let parts = [preset.preset == .allShields ? nil : "Over all shields it is \(sure) of \(species.decisionMatchups).",
                     sure == 0 ? nil : "\(guaranteedInEverySetting) of those \(sure) also hold with other opponent IVs and baiting."].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

extension BuildRegion {
    /// "24 other IV spreads also fit these numbers. 3 in this group do not." Nil if the rule is exact.
    public var plainCaveat: String? {
        guard let (extra, missed) = ruleError.map({ ($0.extra, $0.missed) }) else { return nil }
        let lets = extra == 1 ? "1 other IV spread also fits these numbers." : "\(extra) other IV spreads also fit these numbers."
        let misses = "\(missed) in this group \(missed == 1 ? "does" : "do") not" + (extra == 0 ? " fit these numbers." : ".")
        return [extra == 0 ? nil : lets, missed == 0 ? nil : misses].compactMap(\.self).joined(separator: " ")
    }
}

extension BuildPlacement {
    /// For a chip: "Build 1", or "Build 1, 3" if it is in both. Nil if it is in none.
    public var chip: String? {
        builds.isEmpty ? nil : "Build " + builds.map { $0.shortName.replacing("Build ", with: "") }.joined(separator: ", ")
    }

    /// Where there is no chip and room for a sentence.
    public static let notInBuild = "Not in a build."
    public var note: String? { chip == nil ? Self.notInBuild : nil }
}

extension BuildRegion {
    /// The bounds that `rule` is made of: "Atk >= 107.90", and "staircase" for a defense that depends on the HP.
    private static func parts(_ rule: String) -> [Substring] {
        rule.replacing(/Def >= d\(HP\) \[\d+ steps?\]/, with: "staircase").split(separator: " and ")
    }

    /// `rule` in pieces of a few characters: "Atk 107.90+". Nil if it is not made of bounds.
    public var pills: [String]? {
        guard let rule else { return nil }
        let parts = Self.parts(rule)
        let pills = parts.map { part -> String? in
            if part == "staircase" { return "Def depends on HP" }
            guard let match = part.wholeMatch(of: /(Atk|Def|HP) (>=|<=) ([\d.]+)/) else { return nil }
            return match.2 == ">=" ? "\(match.1) \(match.3)+" : "\(match.1) up to \(match.3)"
        }
        return pills.contains(nil) ? nil : pills.compactMap(\.self)
    }

    /// `rule` in the app's words: "Defense 130.20 or more and HP 186 or more". What it does not know stays as it is.
    public var plainRule: String {
        guard let rule else { return "No simple stat rule: \(spreads.count) specific IV spreads" }
        let parts = Self.parts(rule)
        let plain = parts.map { part -> String? in
            if part == "staircase" { return "enough Defense for its HP" }
            guard let match = part.wholeMatch(of: /(Atk|Def|HP)(?: \+ ([\d.]+)\*HP)? (>=|<=) ([\d.]+)/) else { return nil }
            let stat = match.1 == "Atk" ? "Attack" : match.1 == "Def" ? "Defense" : "HP"
            let sum = match.2.map { " plus \($0) times HP:" } ?? ""
            return "\(stat)\(sum) \(match.4) or \(match.3 == ">=" ? "more" : "less")"
        }
        return plain.contains(nil) ? rule : plain.compactMap(\.self).joined(separator: " and ")
    }
}

/// Where builds and simulated battles are from. A date is given as text for the reader and has no time of day.
extension SpeciesBuilds {
    /// "Simulated Dec 19, 2026 by pogodives.com: 67 opponents, its own battle AI, level 50 at most."
    public func basis(date: String?, levelCap: Double) -> String {
        "Simulated \(date.map { "\($0) " } ?? "")by pogodives.com: \(opponents) opponents, its own battle AI, level \(levelText(levelCap)) at most."
    }

    /// Under the builds: what the counts in their cards are of.
    public func countsNote(date: String?, levelCap: Double) -> String {
        "These counts are only of simulated battles that IVs decide, against top opponents. Simulated \(date.map { "\($0) " } ?? "")by pogodives.com, level \(levelText(levelCap)) at most."
    }
}

extension BuildVintage {
    /// Of all builds of a league: "Simulated Dec 19, 2026, for level 50", or "Simulated Dec 19, 2026 to Dec 20, 2026, for level 50".
    public func simulated(from first: String, to last: String) -> String {
        "Simulated \(first)\(last == first ? "" : " to \(last)"), for level \(levelText(levelCap))"
    }
}

/// Why wins are not shown.
public enum MissingWins: Hashable, Sendable, CaseIterable {
    case downloading
    case offline
    /// pogodives.com has no dive of this species in this league.
    case notPublished
    /// There is one, but it was not fetched and nothing says why.
    case notOnPhone
    /// The file is damaged or of a kind this app cannot read.
    case unreadable
    /// The data of this species changed since the simulations, so builds are not shown either.
    case gameDataChanged
    /// The matchups are from other simulations than the builds.
    case notWithBuilds

    /// - Parameters:
    ///   - names: What changed.
    ///   - date: When the battles were simulated, for the eye.
    public static func changedText(_ names: String, since date: String?) -> String {
        "PvPoke's data for \(names.isEmpty ? "this Pokemon" : names) changed since \(date ?? "the simulations"), so old battle results are not shown."
    }

    /// A full sentence or two for the page. `names` and `date` as for `changedText`.
    public func sentence(species: String, league: League, changed names: String = "", since date: String? = nil) -> String {
        switch self {
        case .downloading:
            "The battle results are being downloaded from pogodives.com. Until they are here, copies are ordered by IV rank."
        case .offline: "Wins are not available offline. Copies are ordered by IV rank."
        case .notPublished: Self.notPublishedText(species, league) + " Copies are ordered by IV rank."
        case .notOnPhone:
            "The battle results for \(species) in \(league.label) League are not on this phone. Copies are ordered by IV rank."
        case .unreadable: "The battle results could not be read. Copies are ordered by IV rank."
        case .gameDataChanged: Self.changedText(names, since: date) + " Copies are ordered by IV rank."
        case .notWithBuilds:
            "The battle results on this phone are from other simulations than the builds, so wins are not shown. Copies are ordered by IV rank."
        }
    }

    private static func notPublishedText(_ species: String, _ league: League) -> String {
        league == .master ? "No battle results are published for Master League."
            : "No battle results are published for \(species) in \(league.label) League."
    }

    /// Where copies would be compared.
    public func comparison(species: String, league: League) -> String {
        switch self {
        case .downloading: "The battle results are being downloaded from pogodives.com."
        case .offline: "The battle results of \(species) are not on this phone, and it is offline. So what changes between these copies cannot be shown."
        case .notPublished: Self.notPublishedText(species, league) + " So what changes between these copies cannot be shown."
        case .notOnPhone: "The battle results of \(species) in \(league.label) League could not be downloaded. So what changes between these copies cannot be shown."
        case .unreadable: "The battle results of \(species) could not be read. So what changes between these copies cannot be shown."
        case .gameDataChanged: Self.changedText("", since: nil)
        case .notWithBuilds: "The battle results on this phone are from other simulations than the builds, so they are not shown."
        }
    }

    /// Whether asking again can help.
    public var canRetry: Bool { [.offline, .notOnPhone, .unreadable].contains(self) }

    /// In the place of a number of wins.
    public var short: String {
        switch self {
        case .downloading: "Wins: downloading"
        case .offline: "Wins not available offline"
        case .notPublished: "No battle results"
        case .notOnPhone: "Wins not on this phone"
        case .unreadable: "Wins could not be read"
        case .gameDataChanged: "Wins not shown: PvPoke's data changed"
        case .notWithBuilds: "Wins not shown: other simulations"
        }
    }
}

/// One sentence for every reason, about one copy.
public struct BuildWords: Sendable {
    let recommendation: BuildRecommendation
    public var preset: BuildPreset { recommendation.preset }
    let species: String
    let league: League
    let checks: [String: CopyVerdict]
    let advice: [String: PowerUpAdvice]

    public init(_ recommendation: BuildRecommendation, species: String, league: League, checks: [String: CopyVerdict],
                advice: [String: PowerUpAdvice] = [:]) {
        (self.recommendation, self.species, self.league, self.checks, self.advice) = (recommendation, species, league, checks, advice)
    }

    /// After a CP on the page of a Mega or Primal form: " as Sableye (Mega)", because the game shows another one. Else empty.
    var asForm: String { checks.values.first?.builtAs.asForm ?? "" }

    /// It may be over the limit already. What goes up to the last level fits whatever its level is.
    func isDoubtful(_ verdict: BuildRecommendation.Verdict) -> Bool {
        verdict.reasons.contains(.levelUnknown) && checks[verdict.id]?.alwaysFits != true && verdict.built?.level != league.maxLevel
    }

    /// Of a copy that was just typed in: "Would be 2nd of your 13 Quagsire." Nil if it has no place there.
    /// - Parameter isSaved: It is in the box already.
    public func placeOnPage(_ verdict: BuildRecommendation.Verdict, isSaved: Bool = false) -> String? {
        guard let place = verdict.place else { return nil }
        let count = recommendation.verdicts.count, isShared = verdict.reasons.contains(.tied)
        let doubt = isDoubtful(verdict) ? ", if it still fits \(league.maxCP) CP" : ""
        if count == 1 { return "\(isSaved ? "Your" : "Would be your") only \(species)\(doubt)." }
        let start = isSaved ? (isShared ? "Tied for " : "") : (isShared ? "Would tie for " : "Would be ")
        return "\(start)\(Self.ordinal(place)) of your \(count) \(species)\(doubt)."
    }

    /// `placeOnPage` as a large figure with a line under it.
    public struct PlaceFigure: Hashable, Sendable {
        /// "3rd of 10"
        public let figure: String
        /// "among your Azumarill, if you save it"
        public let caption: String
        /// What it is only so for. Always shown.
        public let doubt: String?
    }

    /// Nil where `placeOnPage` is.
    public func placeFigure(_ verdict: BuildRecommendation.Verdict) -> PlaceFigure? {
        guard let place = verdict.place else { return nil }
        let count = recommendation.verdicts.count, hasCP = checks[verdict.id]?.copy.pokemon.cp ?? 0 > 0
        let doubt = isDoubtful(verdict)
            ? "Only if it still fits \(league.maxCP) CP: " + (hasCP ? "its level is unknown." : "enter its CP to check.") : nil
        if count == 1 { return PlaceFigure(figure: "Only copy", caption: "Your only \(species), if you save it", doubt: doubt) }
        return PlaceFigure(figure: "\(Self.ordinal(place)) of \(count)", caption: "\(verdict.reasons.contains(.tied) ? "tied " : "")among your \(species), if you save it", doubt: doubt)
    }

    /// Of a copy that was just typed in, against the page's first copy beside it: "Your 0/14/8 (845 CP now) scores higher: #25 against #397."
    /// By what the page is ordered by, and by IV rank if this one has no place there, as at level 51. Nil without others, or if it was
    /// not checked.
    public func comparison(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], let rank = check.rank else { return nil }
        let others = recommendation.verdicts.filter { $0.id != verdict.id }
        if others.isEmpty { return nil }
        if let same = others.first(where: { $0.copy.ivs == verdict.copy.ivs && checks[$0.id]?.evolvesFrom == check.evolvesFrom }) {
            let other = checks[same.id]
            return "You already have one with these IVs\(other?.nowShort == nil ? "" : ", at \(other!.copy.pokemon.cpText)")."
        }
        /// - Parameter isMine: Whether the one that was typed in is ahead. Nil if they are equal.
        func sentence(_ isMine: Bool?, _ first: BuildRecommendation.Verdict, verb: String, _ mine: String, _ its: String, equal: String) -> String {
            let name = "your \(checks[first.id]?.copy.pokemon.ivsNow ?? first.copy.ivs.text)"
            guard let isMine else { return "\(equal) \(name)." }
            let doubt = isDoubtful(isMine ? verdict : first) ? ", if it still fits \(league.maxCP) CP" : ""
            return isMine ? "It \(verb) than \(name): \(mine) against \(its)\(doubt)." : "\(name.prefix(1).uppercased())\(name.dropFirst()) \(verb): \(its) against \(mine)\(doubt)."
        }
        if verdict.place != nil {
            guard let first = others.first(where: { $0.place != nil }) else { return "Your other copies have no place in this order." }
            func ahead<Value: Comparable>(_ mine: Value, _ its: Value) -> Bool? { mine == its ? nil : mine > its }
            if let mine = verdict.score, let its = first.score {
                return sentence(ahead(its.rank, mine.rank), first, verb: "scores higher", "#\(mine.rank)", "#\(its.rank)", equal: "It scores the same as")
            }
            if let mine = verdict.record?.wins, let its = first.record?.wins {
                return sentence(ahead(mine, its), first, verb: "wins more", "\(mine)", "\(its)", equal: "It wins as many as")
            }
            guard let mine = verdict.rank, let its = first.rank else { return nil }
            return sentence(mine < its, first, verb: "has a better IV rank", "#\(mine)", "#\(its)", equal: "")
        }
        // Ranks up to different levels are places in two different lists.
        let ranked = others.compactMap { other in checks[other.id]?.maxLevel == check.maxLevel ? checks[other.id]?.rank.map { (other, $0) } : nil }
        guard let (best, its) = ranked.min(by: { $0.1 < $1.1 }) else { return "Not compared with your other copies: none counts up to level \(levelText(check.maxLevel))." }
        return sentence(rank < its, best, verb: "has a better IV rank", "#\(rank)", "#\(its)", equal: "")
    }

    /// "1st", "12th": a place among the player's own copies. "#" is only for the ranks among all 4096 spreads.
    static func ordinal(_ place: Int) -> String {
        let isTeen = (11...13).contains(place % 100)
        return "\(place)" + (isTeen ? "th" : place % 10 == 1 ? "st" : place % 10 == 2 ? "nd" : place % 10 == 3 ? "rd" : "th")
    }

    /// Beside the wins of a copy that is not the first: "2 fewer than your best", "as many as your best", "1 more than your best by score":
    /// a copy that wins less is only best by something else.
    public func winsBesideFirst(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let first = recommendation.first, verdict.copy.ivs != first.copy.ivs, let mine = verdict.record?.wins, let best = first.record?.wins else { return nil }
        return mine == best ? "as many as your best" : mine < best ? "\(best - mine) fewer than your best" : "\(mine - best) more than your best \(recommendation.mode.phrase)"
    }

    /// For a row: "Average 523.2. Wins 331 of 603, 4 fewer than your best." Nil without wins.
    public func results(_ verdict: BuildRecommendation.Verdict) -> String? {
        winsText(verdict).map { (verdict.score.map { "Average \($0.mean.text). " } ?? "") + $0 }
    }

    /// "Wins 331 of 603, 4 fewer than your best." Nil without wins.
    public func winsText(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let record = verdict.record else { return nil }
        return "Wins \(record.wins) of \(record.total)" + (winsBesideFirst(verdict).map { ", \($0)" } ?? "") + "."
    }

    /// Over the list, if only some have a place: "612 fit; 8 are over 1500 CP or above level 50 and come last."
    public var tooHighNote: String? {
        let usable = recommendation.usableCount, high = recommendation.verdicts.count - usable
        guard usable > 0, high > 0 else { return nil }
        return "\(usable) \(usable == 1 ? "fits" : "fit"); \(high) \(high == 1 ? "is" : "are") over \(league.maxCP) CP\(asForm) or above level \(levelText(league.maxLevel)) and \(high == 1 ? "comes" : "come") last."
    }

    /// What it takes: "Level 20 to 28, for 1498 CP as Sableye (Mega): 56,000 stardust and 50 candy." No price where none is known.
    /// For one that evolves further, what it is once evolved too.
    public func cost(_ verdict: BuildRecommendation.Verdict) -> String? {
        let parts = [toLevel(verdict), advice[verdict.id]?.final].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func toLevel(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let level = verdict.copy.level else { return text(.levelUnknown, about: verdict) }
        guard let fact = levelFact(verdict), let built = verdict.built, level < built.level else { return levelFact(verdict) }
        let kept = advice[verdict.id]?.kept ?? ""
        guard let cost = verdict.cost else { return fact.dropLast() + kept + "." }
        return "\(fact.dropLast())\(kept): \(cost.isNothing ? "only as your best buddy" : cost.text)."
    }

    /// For a row: "Level 20 to 43.5, for 1499 CP."
    public func levelFact(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let built = verdict.built else { return nil }
        let level = verdict.copy.level
        if let level, level < built.level { return "Level \(levelText(level)) to \(levelText(built.level)), for \(built.cp) CP\(asForm)." }
        if let from = checks[verdict.id]?.scaledFrom { return "Level \(levelText(from)), plays at level \(levelText(built.level)): \(built.cp) CP\(asForm)." }
        if let level { return "Already at level \(levelText(level)): \(built.cp) CP\(asForm)." }
        let cp = checks[verdict.id]?.copy.pokemon.cp ?? 0
        return (cp > 0 ? "\(cp) CP now, level" : "Level and CP") + " unknown. Would be \(built.cp) CP\(asForm) at level \(levelText(built.level))."
    }

    /// What `VerdictEngine` says about the targets, as a reason. Nil if it did not check them.
    public func strictReason(_ verdict: BuildRecommendation.Verdict) -> BuildReason? {
        guard let check = checks[verdict.id], case .fits = check.build else { return nil }
        if check.targets.isEmpty { return .noStrictTargets }
        if check.metCount > 0 { return .meetsStrictTarget }
        return check.possibleCount > 0 ? nil : .missesEveryStrictTarget
    }

    /// For a copy without a CP, which could be over the limit: "It may meet 1 of 4 targets, if it still fits 1500 CP."
    func mayMeet(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], check.metCount == 0, check.possibleCount > 0 else { return nil }
        return "It may meet \(check.possibleCount) of \(check.targets.count) targets, if it still fits \(league.maxCP) CP."
    }

    /// For a closed row: "Meets 1 of 4 targets". Nil if it meets none: most are hard to meet, and the open row has every miss.
    public func strictShort(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], !check.targets.isEmpty else { return nil }
        let count = check.targets.count
        if mayMeet(verdict) != nil { return "May meet \(check.possibleCount) of \(count) targets" }
        switch strictReason(verdict) {
        case .meetsStrictTarget: return count == 1 ? "Meets the one target" : count == check.metCount ? "Meets \(count == 2 ? "both" : "all \(count)") targets" : "Meets \(check.metCount) of \(count) targets"
        default: return nil
        }
    }

    /// Nil if the reason is not true of the copy.
    public func text(_ reason: BuildReason?, about verdict: BuildRecommendation.Verdict) -> String? {
        guard let reason else { return nil }
        let isStrict = [.meetsStrictTarget, .missesEveryStrictTarget, .noStrictTargets].contains(reason)
        guard isStrict ? strictReason(verdict) == reason : verdict.reasons.contains(reason) else { return nil }
        let aside = recommendation.preset.aside, check = checks[verdict.id]
        switch reason {
        case .inBuild: return "It is in \(CopyVerdict.list(verdict.placement!.builds.map(\.shortName))) (\(aside))."
        case .notInBuild: return "It is not in a build (\(aside))."
        case .noBuildsKnown: return "The app has no builds for \(species) in \(league.label) League."

        case .meetsStrictTarget:
            guard let check else { return nil }
            let names = check.targets.filter(\.isMet).map(\.target.name).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            let old = check.outdatedNote.map { " " + $0 } ?? ""
            return check.targets.count == 1 ? "It meets the one target, \(names)." + old
                : "It meets \(check.metCount) of \(check.targets.count) targets\(check.metCount == 1 ? ", \(names)" : "")." + old
        case .missesEveryStrictTarget:
            guard let check else { return nil }
            let start = "It " + check.missesAll.lowercasedFirst
            guard let closest = check.closestMiss, case .missed(let shortfalls) = closest.outcome else { return start + "." }
            let gap = "\(closest.target.name), \(TargetVerdict.gap(shortfalls))."
            return check.targets.count == 1 ? "\(start), \(gap)" : "\(start). Closest: \(gap)"
        case .noStrictTargets: return NoTargets.sentence(species, league, switchedOff: check?.switchedOffCount ?? 0)

        case .tooHighForLeague:
            if case .overCP(let cp) = check?.build {
                // The CP is what it has as this species, not what the game shows before it evolves.
                if !asForm.isEmpty { return "\(check?.evolvesFrom == nil ? "It has \(cp) CP" : "It would have \(cp) CP")\(asForm), over \(league.maxCP). \(FormOverLimit.notKnownText)" }
                return check?.evolvesFrom == nil ? "It already has \(cp) CP. The limit is \(league.maxCP)."
                    : "As \(species) it would have \(cp) CP. The limit is \(league.maxCP)."
            }
            if let level = verdict.copy.level, level > league.maxLevel {
                return "It is level \(levelText(level)), which only a best buddy reaches. The order here is for level \(levelText(league.maxLevel))."
            }
            return "It is already over \(league.maxCP) CP."
        case .needsPowerUp: return levelFact(verdict)
        case .levelUnknown:
            guard let built = verdict.built else { return nil }
            if check?.alwaysFits == true { return "Its level is unknown. It plays at level \(levelText(built.level)) at most." }
            return "Its level is unknown. It fits only if it is not above level \(levelText(built.level)) now."

        case .tied:
            let twins = recommendation.verdicts.filter { $0.place == verdict.place }.map(\.copy.ivs).reduce(into: [IVs]()) { if $1 != verdict.copy.ivs, !$0.contains($1) { $0.append($1) } }
            return "Tied with \(Self.names(twins)): same \(recommendation.mode == .score ? "average score and wins" : "wins")."
        }
    }

    /// "Average score 523.2, #212 of 4096 IV spreads. It wins 327 of 603 simulated battles. IV rank 12 of 4096."
    func standing(_ verdict: BuildRecommendation.Verdict) -> String {
        let facts = [verdict.score.map { "Average score \($0.mean.text), #\($0.rank) of 4096 IV spreads." }, verdict.record.map { "It \(Self.wins($0))." },
                     verdict.rank.map { "IV rank \($0) of 4096." }].compactMap(\.self)
        return facts.isEmpty ? "It has no IV rank." : facts.joined(separator: " ")
    }

    /// Beside the first copy: "5 fewer wins", "1 more win", "as many wins".
    static func difference(_ verdict: BuildRecommendation.Verdict, from first: BuildRecommendation.Verdict) -> String? {
        guard let a = first.record?.wins, let b = verdict.record?.wins else { return nil }
        return a == b ? "as many wins" : "\(abs(a - b)) \(b < a ? "fewer" : "more") \(abs(a - b) == 1 ? "win" : "wins")"
    }

    static func wins(_ record: DiveRecord) -> String {
        "wins \(record.wins) of \(record.total) simulated battles" + (record.ties > 0 ? " and ties \(record.ties)" : "")
    }

    /// Of the first copy, or of all in the first place: "It misses all 4 targets.", "Both miss all 4 targets." Of a long tie, only the
    /// first by name.
    func targetsOfFirst() -> String? {
        guard let first = recommendation.first else { return nil }
        // Copies with the same IVs meet the same targets.
        let best = recommendation.tops.compactMap { ivs in recommendation.best.first { $0.copy.ivs == ivs } }
        if best.count == 2 { return targets(sharedBy: best).joined(separator: " ") }
        guard let check = checks[first.id] else { return nil }
        let subject = best.count > 1 ? first.copy.ivs.text : "It"
        if strictReason(first) == .missesEveryStrictTarget { return "\(subject) \(check.missesAll.lowercasedFirst)." }  // the gap is in its row
        guard let text = text(strictReason(first), about: first) ?? mayMeet(first) else { return nil }
        return text.hasPrefix("It ") ? subject + text.dropFirst(2) : text
    }

    /// "Both miss all 4 targets."
    private func targets(sharedBy best: [BuildRecommendation.Verdict]) -> [String] {
        let subject = best.count == 2 ? "Both" : "All \(best.count)"
        var sentences: [String] = []
        let checked = best.compactMap { checks[$0.id] }.filter { !$0.targets.isEmpty }
        if checked.count == best.count {
            if checked.allSatisfy({ $0.metCount + $0.possibleCount == 0 }) {
                sentences.append("\(subject) miss \(checked[0].targets.count == 1 ? "the one target" : checked[0].targets.count == 2 ? "both targets" : "all \(checked[0].targets.count) targets").")
            } else {
                sentences += zip(best, checked).map {
                    $1.possibleCount > 0 ? "\($0.copy.ivs.text) may meet \($1.possibleCount) of \($1.targets.count) targets, if it still fits \(league.maxCP) CP."
                        : "\($0.copy.ivs.text) \($1.metCount > 0 ? "meets \($1.metCount) of \($1.targets.count)" : "misses all \($1.targets.count)") targets."
                }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            }
        }
        return sentences
    }

    private static func names(_ ivs: [IVs]) -> String {
        ivs.map(\.text).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }
}
