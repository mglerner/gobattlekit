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
    /// "Build 1" for "Build 1 (primary)". What is no build is not called one: "Near Build 1" for "Build 1 wide", "Similar to 5/5/12"
    /// for "Family around 5/5/12".
    public var shortName: String {
        if name.hasSuffix(" wide") { return "Near " + name.dropLast(" wide".count) }
        if name.hasPrefix("Family around ") { return "Similar to " + name.dropFirst("Family around ".count) }
        return name.firstIndex(of: "(").map { name[..<$0].trimmingCharacters(in: .whitespaces) } ?? name
    }

    /// Over its card: "Build 1 (main)", "Near Build 1 (not a build)".
    public var title: String {
        if shortName.hasPrefix("Near ") || shortName.hasPrefix("Similar to ") { return shortName + " (not a build)" }
        return name.replacing("(primary)", with: "(main)").replacing("(fork)", with: "(alternative)").replacing("(bulk)", with: "(bulky)")
    }
}

/// The two words that everything here is about, in one line each.
public enum Gloss {
    public static let build = "A build: IVs that share a set of simulated wins."
    public static let target = "A target: a stat goal; strict ones are met by very few IVs."

    /// On the page of a Mega or Primal form. Nil for all others.
    public static func form(_ page: SpeciesVerdict) -> String? {
        page.species.temporary.map {
            "A \($0.noun) keeps IVs and level and raises CP. CP here is as \(page.species.name)."
                + (page.hasScaledForm ? " In the Mega leagues the game lowers a CP over the limit for the battle; this app assumes to the highest level that fits." : "")
                + (page.hasFormOverLimit ? " Builds and wins here are for one of \(page.league.maxCP) CP or less." : "")
        }
    }
}

extension Build {
    /// What every spread of it wins: "Every IV spread here wins 12 of the 23 even-shield battles that IVs decide. Over all shields
    /// it is 23 of 50. 17 of those 23 also hold with other opponent IVs and baiting."
    public func promise(in preset: PresetBuilds, of species: SpeciesBuilds) -> String {
        let sure = region.guaranteed, total = species.decisionMatchups
        let shields = switch preset.preset { case .allShields: ""; case .evenShields: "even-shield "; case .oneShield: "1v1 " }
        let start = preset.preset == .allShields ? "Every IV spread here wins \(sure) of the \(total) battles that IVs decide, over all shields."
            : "Every IV spread here wins \(guaranteedInPreset) of the \(preset.decisionMatchups) \(shields)battles that IVs decide. Over all shields it is \(sure) of \(total)."
        return start + (sure == 0 ? "" : " \(guaranteedInEverySetting) of those \(sure) also hold with other opponent IVs and baiting.")
    }
}

extension BuildRegion {
    /// The same of a family, which is only counted over all shields.
    public func promise(of species: SpeciesBuilds) -> String {
        "Every IV spread here wins \(guaranteed) of the \(species.decisionMatchups) battles that IVs decide, over all shields."
    }

    /// "Close, not exact: the rule lets in 1 IV spread that is not in this group and misses 3 that are." Nil if the rule is exact.
    public var plainCaveat: String? {
        guard let (extra, missed) = ruleError.map({ ($0.extra, $0.missed) }) else { return nil }
        let lets = "lets in \(extra) IV \(extra == 1 ? "spread that is" : "spreads that are") not in this group"
        let misses = "misses \(missed)\(extra == 0 ? " IV \(missed == 1 ? "spread" : "spreads")" : "") that \(missed == 1 ? "is" : "are")\(extra == 0 ? " in this group" : "")"
        return "Close, not exact: the rule " + [extra == 0 ? nil : lets, missed == 0 ? nil : misses].compactMap(\.self).joined(separator: " and ") + "."
    }
}

extension BuildPlacement {
    /// For a chip: "Build 1", "Near Build 1", "In no build".
    public var chip: String { region?.shortName ?? heading }

    /// What the chip leaves open. Nil except near Build 1.
    public var note: String? { tier == .wide ? "Not in a build, but shares some of Build 1's wins." : nil }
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
    /// The game data changed since the simulations, so builds are not shown either.
    case gameDataChanged
    /// The matchups are from other simulations than the builds.
    case notWithBuilds

    /// A full sentence or two for the page.
    public func sentence(species: String, league: League) -> String {
        switch self {
        case .downloading:
            "The simulated matchups are being downloaded from pogodives.com. Until they are here, copies are ordered without wins."
        case .offline: "Wins are not available offline. Copies are ordered without them."
        case .notPublished:
            league == .master ? "No simulated matchups are published for Master League."
                : "No simulated matchups are published for \(species) in \(league.label) League."
        case .notOnPhone:
            "The simulated matchups for \(species) in \(league.label) League are not on this phone. Copies are ordered without wins."
        case .unreadable: "The simulated matchups could not be read. Copies are ordered without wins."
        case .gameDataChanged:
            "The game changed this Pokemon or an opponent since the simulations, so builds and wins are not shown. Copies are ordered by IV rank."
        case .notWithBuilds:
            "The matchups on this phone are from other simulations than the builds, so wins are not shown."
        }
    }

    /// Where copies would be compared.
    public func comparison(species: String, league: League) -> String {
        switch self {
        case .downloading: "The simulated matchups are being downloaded from pogodives.com."
        case .offline: "The simulated matchups of \(species) are not on this phone, and it is offline. So what changes between these copies cannot be shown."
        case .notPublished: sentence(species: species, league: league) + " So what changes between these copies cannot be shown."
        case .notOnPhone: "The simulated matchups of \(species) in \(league.label) League could not be downloaded. So what changes between these copies cannot be shown."
        case .unreadable: "The simulated matchups of \(species) could not be read. So what changes between these copies cannot be shown."
        case .gameDataChanged: "The game changed this Pokemon or an opponent since the matchups were simulated, so they are not shown."
        case .notWithBuilds: "The matchups on this phone are from other simulations than the builds, so they are not shown."
        }
    }

    /// Whether asking again can help.
    public var canRetry: Bool { [.offline, .notOnPhone, .unreadable].contains(self) }

    /// In the place of a number of wins.
    public var short: String {
        switch self {
        case .downloading: "Wins: downloading"
        case .offline: "Wins not available offline"
        case .notPublished: "No simulated matchups"
        case .notOnPhone: "Wins not on this phone"
        case .unreadable: "Wins could not be read"
        case .gameDataChanged: "Wins not shown: the game changed"
        case .notWithBuilds: "Wins not shown: other simulations"
        }
    }
}

/// The recommendation in words: a headline, and sentences that say why.
///
/// "Meets" and "misses" are only ever said about targets, and only as `VerdictEngine` found.
public struct BuildAnswer: Hashable, Sendable {
    public let headline: String
    /// What to do in the game: "Power it up from level 20 to 29.5, for 1493 CP." Nil if there is nothing to do.
    public let action: String?
    /// What `VerdictEngine` found for the copy that the headline names: "It misses all 4 targets." Always shown with the
    /// headline, because being in a build says nothing about targets. Nil if there is no such copy.
    public let targets: String?
    public let details: [String]
    /// Those of `details` that neither `targets` nor the list of copies beside it says: why it is ahead, and every reservation.
    public let shown: [String]
    /// For VoiceOver.
    public var spoken: String { ([headline] + [action].compactMap(\.self) + details).joined(separator: " ") }

    /// Nil without copies.
    ///
    /// - Parameters:
    ///   - checks: What `VerdictEngine` says of each copy, by the copy's id.
    ///   - advice: What `VerdictEngine` says of powering up each copy, by the copy's id. Nothing means `.asItIs`.
    ///   - isWithheld: Builds exist but are not shown; the page says so once.
    public init?(_ recommendation: BuildRecommendation, species: String, league: League,
                 checks: [String: CopyVerdict], advice: [String: PowerUpAdvice] = [:], isWithheld: Bool = false) {
        let words = BuildWords(recommendation, species: species, league: league, checks: checks, advice: advice)
        let all = recommendation.verdicts, best = recommendation.best, form = words.asForm
        guard !all.isEmpty else { return nil }
        guard let first = best.first else {
            // Best buddies above level 50 fit the league. Only the order here, like the builds, stops at 50.
            let buddies = all.filter { if case .fits = checks[$0.id]?.build { true } else { false } }
            if let buddy = buddies.first {
                headline = all.count == 1 ? "Your one copy, \(buddy.copy.ivs.text), is a best buddy." : "None of your \(all.count) copies has a place in this order."
                action = nil
                details = all.count == 1
                    ? [words.text(.tooHighForLeague, about: buddy), words.text(words.strictReason(buddy), about: buddy)].compactMap(\.self)
                    : ["\(buddies.count == 1 ? "One is" : "\(buddies.count) are") above level \(levelText(league.maxLevel)), which only a best buddy reaches"
                        + (buddies.count == all.count ? "." : "; the others are over \(league.maxCP) CP\(form).") + " The order is for level \(levelText(league.maxLevel))."]
                shown = details
                targets = nil
                return
            }
            if all.count == 1 {
                headline = "Your one copy, \(first(all)), is \(form.isEmpty ? "too high for \(league.label) League" : "over \(league.maxCP) CP" + form)."
            } else {
                headline = form.isEmpty ? "None of your \(all.count) copies fits \(league.label) League." : "Your \(all.count) copies are all over \(league.maxCP) CP\(form)."
            }
            let reasons = all.compactMap { words.text(.tooHighForLeague, about: $0) }
            action = nil
            details = Set(reasons).count == 1 ? [reasons[0]] : [!form.isEmpty ? FormOverLimit.notKnownText : "Each is over \(league.maxCP) CP or above level \(levelText(league.maxLevel))."]
            shown = details
            targets = nil
            return
        }

        let usable = all.filter { $0.place != nil }.count
        let isInBuild = first.placement?.tier.isBuild == true
        let isTie = best.count > 1
        let tie = BuildWords.tie(best)
        var details: [String] = []
        /// What a row says too.
        var restated: Set<String> = []

        if first.placement != nil, !isInBuild {
            // In no region at all, it is not close to a build; it only wins the most.
            let isOutside = first.placement?.tier == .outside
            headline = if usable == 1 && all.count == 1 {
                "Your one copy, \(first.copy.ivs.text), is in no build."
            } else if usable == 1 {
                "The one copy that fits, \(first.copy.ivs.text), is in no build."
            } else {
                "None of your \(usable) copies\(usable < all.count ? " that fit" : "") is in a build."
                    + (isTie || isOutside ? "" : " Closest: \(first.copy.ivs.text).")
            }
            if isTie { details.append(tie) } else if usable > 1, isOutside { details.append("\(first.copy.ivs.text) comes first.") }
        } else if isTie {
            headline = BuildWords.tie(best, saysWhy: false)
            details += [BuildWords.tieReasons(best)].compactMap(\.self)
        } else if first.placement == nil {
            headline = all.count == 1 ? "Your one copy is \(first.copy.ivs.text)." : "First by IV rank: \(first.copy.ivs.text)."
        } else {
            headline = words.choice(first)
        }

        let onTargets: [String]
        if isTie {
            onTargets = words.targets(sharedBy: best)
            let shared = words.shared(by: best, saysPlacement: first.placement != nil, isWithheld: isWithheld)
            details += shared
            restated = Set(shared.filter { $0 != words.text(.noBuildsKnown, about: first) })
            details += [words.moreWins(than: first, isNextNamed: false)].compactMap(\.self)
        } else {
            onTargets = [words.text(words.strictReason(first), about: first) ?? words.mayMeet(first)].compactMap(\.self)
            let reasons = Set(first.reasons)
            for reason in [BuildReason.inBuild, .inWideBuildOnly, .inFamilyOnly, .noBuildsKnown] where reasons.contains(reason) {
                if reason == .noBuildsKnown && isWithheld { continue }
                details += [words.text(reason, about: first)].compactMap(\.self)
            }
            details.append(words.standing(first))
            details += [words.text(words.strictReason(first), about: first) ?? words.mayMeet(first), words.text(.levelUnknown, about: first)]
                .compactMap(\.self)
            for reason in [BuildReason.aheadByBuild, .aheadByWins, .aheadByStatProduct] where reasons.contains(reason) {
                details += [words.text(reason, about: first)].compactMap(\.self)
            }
            details += [words.moreWins(than: first), words.closestToItsLevel(than: first)].compactMap(\.self)
        }
        if !isTie {
            restated = [words.standing(first)]
            restated.formUnion([.inBuild, .inWideBuildOnly].compactMap { words.text($0, about: first) })
        }
        // After "None of your copies" there is no "it".
        let isNamed = !headline.hasPrefix("None of")
        action = isTie ? nil : words.powerUp(first).map {
            isNamed ? $0 : $0.replacing("Power it up", with: "Power up \(first.copy.ivs.text)")
        }
        self.details = details
        shown = details.filter { !restated.contains($0) && !onTargets.contains($0) }
        // The gap to the closest is in the row of the copy.
        let short = isTie || words.strictReason(first) != .missesEveryStrictTarget ? onTargets.joined(separator: " ")
            : (words.strictShort(first) ?? "").lowercasedStart("It ") + "."
        targets = onTargets.isEmpty ? nil : isNamed || !short.hasPrefix("It ") ? short : first.copy.ivs.text + short.dropFirst(2)

        func first(_ verdicts: [BuildRecommendation.Verdict]) -> String { verdicts[0].copy.ivs.text }
    }

    /// For a row in the Box, which never downloads matchups. If they could still change which copy comes first, it names
    /// none.
    /// - Parameter missing: Why there are no wins.
    public func row(_ recommendation: BuildRecommendation, missing: MissingWins?) -> String {
        let best = recommendation.best
        if recommendation.isFirstSure(missing) {
            // The page says which build in its list.
            let chips = Set(best.compactMap { $0.placement?.tier.isBuild == true ? $0.placement?.chip : nil })
            return chips.count == 1 ? "\(headline.dropLast()) (\(chips.first!))." : headline
        }
        guard let placement = best.first?.placement else { return headline }
        let rivals = recommendation.verdicts.count { $0.place != nil && $0.placement?.tier == placement.tier }
        if placement.tier.isBuild { return "\(rivals) copies are in \(placement.chip). Open the page to see which wins more." }
        return "None of your \(recommendation.verdicts.count { $0.place != nil }) copies is in a build."
    }
}

extension BuildRecommendation {
    /// False if matchups that are not on this phone could still change which copy comes first.
    /// - Parameter missing: Why there are no wins.
    func isFirstSure(_ missing: MissingWins?) -> Bool {
        guard missing == .notOnPhone, let placement = best.first?.placement else { return true }
        return verdicts.count { $0.place != nil && $0.placement?.tier == placement.tier } < 2
    }

    /// "New first choice: 0/14/6. It was 1/15/8." After an import, for the same species, league and preset. Nil if the first
    /// is as before or not sure, or if there was none.
    public func newFirstSentence(since before: BuildRecommendation, missing: MissingWins?) -> String? {
        guard isFirstSure(missing), before.isFirstSure(missing), let now = best.first?.copy.ivs, let old = before.best.first?.copy.ivs,
              !before.best.contains(where: { $0.copy.ivs == now }) else { return nil }
        return "New first choice: \(now.text). It was \(old.text)."
    }
}

extension String {
    /// "It misses all 4 targets" from "Misses all 4 targets".
    fileprivate func lowercasedStart(_ start: String) -> String { start + prefix(1).lowercased() + dropFirst() }
}

/// One sentence for every reason, about one copy.
public struct BuildWords: Sendable {
    let recommendation: BuildRecommendation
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

    /// It may be over the limit already.
    private func isDoubtful(_ verdict: BuildRecommendation.Verdict) -> Bool {
        verdict.reasons.contains(.levelUnknown) && checks[verdict.id]?.alwaysFits != true
    }

    /// The headline about the first copy, in a build: "Power up 0/14/8." only if that is what is left to do, "Use 0/14/8." if nothing is,
    /// else "First choice: 0/14/8."
    func choice(_ verdict: BuildRecommendation.Verdict) -> String {
        let ivs = verdict.copy.ivs.text
        if isDoubtful(verdict) { return "First choice: \(ivs), if it still fits." }
        if verdict.reasons.contains(.levelUnknown) { return "First choice: \(ivs)." }
        if case .evolveFirst = advice[verdict.id] { return "First choice: \(ivs)." }
        return verdict.reasons.contains(.needsPowerUp) ? "Power up \(ivs)." : "Use \(ivs)."
    }

    /// What to do in the game. Never the power-up to its own cap of one that should evolve first.
    func powerUp(_ verdict: BuildRecommendation.Verdict) -> String? {
        switch advice[verdict.id] {
        case .evolveFirst(let text): text
        case .ifKept(let name): text(.needsPowerUp, about: verdict).map { $0.dropLast() + ", if you keep it as \(name)." }
        case .asItIs, nil: text(.needsPowerUp, about: verdict)
        }
    }

    /// Of a copy that was just typed in: "Would be #2 of your 13 Quagsire." Nil if it has no place there.
    /// - Parameter isSaved: It is in the box already.
    public func placeOnPage(_ verdict: BuildRecommendation.Verdict, isSaved: Bool = false) -> String? {
        guard let place = verdict.place else { return nil }
        let count = recommendation.verdicts.count, isShared = verdict.reasons.contains(.tied)
        let doubt = isDoubtful(verdict) && verdict.built?.level != league.maxLevel ? ", if it still fits" : ""
        if count == 1 { return "\(isSaved ? "Your" : "Would be your") only \(species)\(doubt)." }
        let start = isSaved ? (isShared ? "Tied for #" : "#") : (isShared ? "Would tie for #" : "Would be #")
        return "\(start)\(place) of your \(count) \(species)\(doubt)."
    }

    /// `placeOnPage` as a large figure with a line under it.
    public struct PlaceFigure: Hashable, Sendable {
        /// "#3 of 10"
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
        let doubt = isDoubtful(verdict) && verdict.built?.level != league.maxLevel
            ? "Only if it still fits: " + (hasCP ? "its level is unknown." : "enter its CP to check.") : nil
        if count == 1 { return PlaceFigure(figure: "Only copy", caption: "Your only \(species), if you save it", doubt: doubt) }
        return PlaceFigure(figure: "#\(place) of \(count)", caption: "\(verdict.reasons.contains(.tied) ? "tied " : "")among your \(species), if you save it", doubt: doubt)
    }

    /// Beside the wins of a copy that is not the first: "2 fewer than #1", "as many as #1".
    public func winsBesideFirst(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let first = recommendation.best.first, verdict.place != 1, let mine = verdict.record?.wins, let best = first.record?.wins else { return nil }
        return mine == best ? "as many as #1" : "\(abs(best - mine)) \(mine < best ? "fewer" : "more") than #1"
    }

    /// For a row: "Level 20 to 43.5, for 1499 CP."
    public func levelFact(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let built = verdict.built else { return nil }
        let level = verdict.copy.level
        if case .evolveFirst = advice[verdict.id] { return level.map { "Level \(levelText($0)) now." } ?? "Level unknown." }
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

    /// For a row beside the build: "Meets 1 of 4 targets". Nil if there is nothing to say.
    public func strictShort(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], !check.targets.isEmpty else { return nil }
        let count = check.targets.count
        if mayMeet(verdict) != nil { return "May meet \(check.possibleCount) of \(count) targets" }
        switch strictReason(verdict) {
        case .meetsStrictTarget: return count == 1 ? "Meets the one target" : count == check.metCount ? "Meets \(count == 2 ? "both" : "all \(count)") targets" : "Meets \(check.metCount) of \(count) targets"
        case .missesEveryStrictTarget: return check.missesAll
        default: return nil
        }
    }

    /// Nil if the reason is not true of the copy.
    public func text(_ reason: BuildReason?, about verdict: BuildRecommendation.Verdict) -> String? {
        guard let reason else { return nil }
        let isStrict = [.meetsStrictTarget, .missesEveryStrictTarget, .noStrictTargets].contains(reason)
        guard isStrict ? strictReason(verdict) == reason : verdict.reasons.contains(reason) else { return nil }
        let aside = recommendation.preset.aside, check = checks[verdict.id], region = verdict.placement?.region?.shortName ?? ""
        switch reason {
        case .inBuild: return "It is in \(region) (\(aside))."
        case .inWideBuildOnly: return "It is in no build, but shares some of Build 1's wins (\(aside))."
        case .inFamilyOnly: return "It is in no build (\(aside)). Its IVs are \(region.lowercasedFirst)."
        case .inNoBuild: return "It is in no build (\(aside))."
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
        case .needsPowerUp:
            guard let from = verdict.copy.level, let built = verdict.built else { return nil }
            return "Power it up from level \(levelText(from)) to \(levelText(built.level)), for \(built.cp) CP\(asForm)."
        case .levelUnknown:
            guard let built = verdict.built else { return nil }
            if check?.alwaysFits == true { return "Its level is unknown. It plays at level \(levelText(built.level)) at most." }
            return "Its level is unknown. It fits only if it is not above level \(levelText(built.level)) now."

        case .aheadByBuild:
            guard let next = next(after: verdict) else { return nil }
            // Builds come before wins, so the next one can win more. That must not go unsaid.
            let start = "Second: \(next.copy.ivs.text), \(Self.place(next.placement))"
            if winsMore(next, than: verdict) { return "\(start). It wins \(next.record!.wins - verdict.record!.wins) more, but builds rank first here." }
            return start + (difference(next, from: verdict).map { ", with \($0)" } ?? "") + "."
        case .aheadByWins:
            guard let next = next(after: verdict), let mine = verdict.record?.wins, let theirs = next.record?.wins else { return nil }
            return "Second: \(next.copy.ivs.text), with \(mine - theirs) fewer \(mine - theirs == 1 ? "win" : "wins")."
        case .aheadByStatProduct:
            guard let next = next(after: verdict) else { return nil }
            let same = Self.same(next)
            return "Second: \(next.copy.ivs.text)" + (same.isEmpty ? ", with a worse IV rank." : ": \(same.joined(separator: ", ")), worse IV rank.")
        case .tied:
            let twins = recommendation.verdicts.filter { $0.place == verdict.place && $0.id != verdict.id }
            return "Tied with \(Self.names(twins)): \((Self.same(verdict) + ["same stat product"]).joined(separator: ", "))."
        }
    }

    /// "It wins 327 of 603 simulated battles. IV rank 12 of 4096."
    func standing(_ verdict: BuildRecommendation.Verdict) -> String {
        let rank = verdict.rank.map { "IV rank \($0) of 4096." }
        guard let record = verdict.record else { return rank ?? "It has no IV rank." }
        return (["It \(Self.wins(record))."] + [rank].compactMap(\.self)).joined(separator: " ")
    }

    /// Another copy that needs far fewer level steps, because that can matter more than a few wins. Facts only:
    /// "7/15/13 has the fewest levels to go, 47 to 49. In no build, 5 fewer wins."
    func closestToItsLevel(than first: BuildRecommendation.Verdict) -> String? {
        func levels(_ verdict: BuildRecommendation.Verdict) -> Double? {
            if case .evolveFirst = advice[verdict.id] { return nil }
            guard verdict.place != nil, let level = verdict.copy.level, let built = verdict.built else { return nil }
            return built.level - level
        }
        guard let mine = levels(first), let closest = recommendation.verdicts.filter({ levels($0) != nil })
            .min(by: { levels($0)! < levels($1)! }), closest.id != first.id, let its = levels(closest), mine - its >= 10,
            let from = closest.copy.level, let to = closest.built?.level else { return nil }
        let least = "\(closest.copy.ivs.text) " + (its == 0 ? "is at its level already." : "has the fewest levels to go, \(levelText(from)) to \(levelText(to)).")
        if closest.id == next(after: first)?.id { return least }
        var facts: [String] = []
        if closest.placement != nil { facts.append(Self.place(closest.placement)) }
        facts += [difference(closest, from: first), closest.rank.map { "IV rank \($0)" }].compactMap(\.self)
        let text = facts.joined(separator: ", ")
        return "\(least) \(text.prefix(1).uppercased() + text.dropFirst())."
    }

    /// A copy further down that wins more than the first, unless "Second:" has said so.
    func moreWins(than first: BuildRecommendation.Verdict, isNextNamed: Bool = true) -> String? {
        guard let most = recommendation.verdicts.filter({ $0.place != nil && $0.record != nil }).max(by: { $0.record!.wins < $1.record!.wins }),
              winsMore(most, than: first), let next = next(after: first),
              !isNextNamed || next.record?.wins != most.record?.wins, let mine = first.record?.wins else { return nil }
        let rule = isNextNamed && winsMore(next, than: first) ? "." : ", but builds rank first here."
        return "\(most.copy.ivs.text), \(Self.place(most.placement)), wins \(most.record!.wins - mine) more\(rule)"
    }

    private func winsMore(_ a: BuildRecommendation.Verdict, than b: BuildRecommendation.Verdict) -> Bool {
        guard let a = a.record?.wins, let b = b.record?.wins else { return false }
        return a > b
    }

    /// "5 fewer wins"
    private func difference(_ verdict: BuildRecommendation.Verdict, from first: BuildRecommendation.Verdict) -> String? {
        guard let a = first.record?.wins, let b = verdict.record?.wins else { return nil }
        return a == b ? "as many wins" : "\(abs(a - b)) \(b < a ? "fewer" : "more") \(abs(a - b) == 1 ? "win" : "wins")"
    }

    static func wins(_ record: DiveRecord) -> String {
        "wins \(record.wins) of \(record.total) simulated battles" + (record.ties > 0 ? " and ties \(record.ties)" : "")
    }

    /// "Tied: 0/14/8 and 1/15/11. Same build, same wins, same stat product."
    static func tie(_ verdicts: [BuildRecommendation.Verdict], saysWhy: Bool = true) -> String {
        guard verdicts.count > 1 else { return "" }
        let ivs = Set(verdicts.map(\.copy.ivs))
        if ivs.count == 1 { return "Tied: \(verdicts.count) copies with the same IVs, \(verdicts[0].copy.ivs.text)." }
        return "Tied: \(names(verdicts))." + (saysWhy ? tieReasons(verdicts).map { " " + $0 } ?? "" : "")
    }

    /// "Same build, same wins, same stat product." Nil if they are the same spread.
    static func tieReasons(_ verdicts: [BuildRecommendation.Verdict]) -> String? {
        guard Set(verdicts.map(\.copy.ivs)).count > 1 else { return nil }
        let text = (same(verdicts[0]) + ["same stat product"]).joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst() + "."
    }

    /// About copies that share the first place.
    func shared(by best: [BuildRecommendation.Verdict], saysPlacement: Bool, isWithheld: Bool) -> [String] {
        let first = best[0]
        var sentences: [String] = []
        let subject = best.count == 2 ? "Both" : "All \(best.count)"
        if saysPlacement {
            // Two members of families need not be in the same one.
            let places = Set(best.map { Self.place($0.placement) })
            if places.count == 1 { sentences.append("\(subject) are \(places.first!) (\(recommendation.preset.aside)).") }
        } else if !isWithheld, let text = text(.noBuildsKnown, about: first) {
            sentences.append(text)
        }
        if let record = first.record { sentences.append("Each \(Self.wins(record)).") }
        return sentences + targets(sharedBy: best)
    }

    /// "Both miss all 4 targets."
    func targets(sharedBy best: [BuildRecommendation.Verdict]) -> [String] {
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

    private func next(after verdict: BuildRecommendation.Verdict) -> BuildRecommendation.Verdict? {
        recommendation.verdicts.first { $0.place ?? 0 > verdict.place ?? .max }
    }

    /// What a copy that differs only by stat product, or not at all, has in common with the other.
    private static func same(_ verdict: BuildRecommendation.Verdict) -> [String] {
        var same: [String] = []
        switch verdict.placement?.tier {
        case nil: break
        case .outside: same.append("also in no build")
        case .family: same.append("also in no build")
        case .wide: same.append("also only near Build 1")
        default: same.append("same build")
        }
        if verdict.record != nil { same.append("same wins") }
        return same
    }

    /// "in Build 1", "near Build 1 but in no build", "in no build"
    private static func place(_ placement: BuildPlacement?) -> String {
        guard let placement, let region = placement.region else { return "in no build" }
        switch placement.tier {
        case .wide: return "\(region.shortName.lowercasedFirst) but in no build"
        case .family: return "in no build but \(region.shortName.lowercasedFirst)"
        default: return "in \(region.shortName)"
        }
    }

    private static func names(_ verdicts: [BuildRecommendation.Verdict]) -> String {
        verdicts.map(\.copy.ivs.text).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }
}
