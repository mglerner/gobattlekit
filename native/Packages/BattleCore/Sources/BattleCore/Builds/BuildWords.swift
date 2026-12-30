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
        case .allShields: "All 9 shield scenarios count, from 0 to 2 shields on each side."
        case .evenShields: "Only battles with the same number of shields on both sides count: 0v0, 1v1 and 2v2."
        case .oneShield: "Only battles with 1 shield on each side count."
        }
    }
}

extension BuildRegion {
    /// "Build 1" for "Build 1 (primary)"; families as they are.
    public var shortName: String { name.firstIndex(of: "(").map { name[..<$0].trimmingCharacters(in: .whitespaces) } ?? name }
}

extension BuildPlacement {
    /// For a chip: "Build 1", "Build 1 wide only", "In no build".
    public var chip: String {
        guard let region else { return heading }
        return tier == .wide || tier == .family ? region.shortName + " only" : region.shortName
    }

    /// What the chip leaves open, in pogodives.com's words. Nil except in Build 1 wide only.
    public var note: String? { tier == .wide ? "In no build, though \(region?.shortName ?? "Build 1 wide") holds it." : nil }
}

extension BuildRegion {
    /// `rule` in pieces of a few characters: "Atk 107.90+". Nil if it is not made of bounds.
    public var pills: [String]? {
        let parts = rule.replacing(" (bulk box)", with: "").replacing(/\ \+ Def\/HP staircase \(\d+ steps?\)/, with: " and staircase").split(separator: " and ")
        let pills = parts.map { part -> String? in
            if part == "staircase" { return "Def by HP, in steps" }
            guard let match = part.wholeMatch(of: /(Atk|Def|HP) (>=|<=) ([\d.]+)/) else { return nil }
            return match.2 == ">=" ? "\(match.1) \(match.3)+" : "\(match.1) up to \(match.3)"
        }
        return pills.contains(nil) ? nil : pills.compactMap(\.self)
    }

    /// `rule` in the app's words: "Defense 130.20 or more; HP 186 or more". What it does not know stays as it is.
    public var plainRule: String {
        if let match = rule.firstMatch(of: /^no two- or three-stat rule fits; (\d+) spreads by list$/) { return "No simple rule: a list of \(match.1) spreads" }
        let parts = rule.replacing(" (bulk box)", with: "").replacing(/\ \+ Def\/HP staircase \(\d+ steps?\)/, with: " and staircase").split(separator: " and ")
        let plain = parts.map { part -> String? in
            if part == "staircase" { return "enough defense for its HP, in steps" }
            guard let match = part.wholeMatch(of: /(Atk|Def|HP)(?: \+ ([\d.]+)\*HP)? (>=|<=) ([\d.]+)/) else { return nil }
            let stat = match.1 == "Atk" ? "Attack" : match.1 == "Def" ? "Defense" : "HP"
            let sum = match.2.map { " plus \($0) times HP:" } ?? ""
            return "\(stat)\(sum) \(match.4) or \(match.3 == ">=" ? "more" : "less")"
        }
        return plain.contains(nil) ? rule : plain.compactMap(\.self).joined(separator: "; ")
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
    /// The game data changed since the simulations, so builds are withheld as well.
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
            "The game data of this Pokemon or its opponents changed since the builds and matchups were simulated, so both are withheld. Copies are ordered by stat product alone."
        case .notWithBuilds:
            "The matchups on this phone are from other simulations than the builds, so wins are left out."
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
        case .gameDataChanged: "The game data of this Pokemon or its opponents changed since the matchups were simulated, so they are withheld."
        case .notWithBuilds: "The matchups on this phone are from other simulations than the builds, so they are left out."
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
        case .gameDataChanged: "Wins withheld"
        case .notWithBuilds: "Wins left out"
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
        let all = recommendation.verdicts, best = recommendation.best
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
                        + (buddies.count == all.count ? "." : "; the others are over the CP cap.") + " The order is for level \(levelText(league.maxLevel))."]
                shown = details
                targets = nil
                return
            }
            if all.count == 1 {
                headline = "Your one copy, \(first(all)), is too high for \(league.label) League."
            } else {
                headline = "None of your \(all.count) copies fits \(league.label) League."
            }
            let reasons = all.compactMap { words.text(.tooHighForLeague, about: $0) }
            action = nil
            details = Set(reasons).count == 1 ? [reasons[0]] : ["Each is already over the CP or level cap."]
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
            headline = all.count == 1 ? "Your one copy is \(first.copy.ivs.text)." : "By stat product, \(first.copy.ivs.text) comes first."
        } else {
            headline = "Build \(first.copy.ivs.text)\(first.reasons.contains(.levelUnknown) ? ", if it still fits" : "")."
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
            isNamed ? $0 : $0.replacing("Power it up", with: "Power \(first.copy.ivs.text) up")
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
        guard !recommendation.isFirstSure(missing), let placement = recommendation.best.first?.placement else { return headline }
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

    /// What to do in the game. Never the power-up to its own cap of one that should evolve first.
    func powerUp(_ verdict: BuildRecommendation.Verdict) -> String? {
        switch advice[verdict.id] {
        case .evolveFirst(let text): text
        case .ifKept(let name): text(.needsPowerUp, about: verdict).map { $0.dropLast() + ", if you keep it as \(name)." }
        case .asItIs, nil: text(.needsPowerUp, about: verdict)
        }
    }

    /// Of a copy that was just typed in: "Would be number 2 of your 13 on the Quagsire page." Nil if it has no place there.
    /// - Parameter isSaved: It is in the box already.
    public func placeOnPage(_ verdict: BuildRecommendation.Verdict, isSaved: Bool = false) -> String? {
        guard let place = verdict.place else { return nil }
        let count = recommendation.verdicts.count, isShared = verdict.reasons.contains(.tied)
        let doubt = verdict.reasons.contains(.levelUnknown) && verdict.built?.level != league.maxLevel ? ", if it still fits" : ""
        if count == 1 { return (isSaved ? "Your only copy" : "Would be your only copy") + " on the \(species) page\(doubt)." }
        let start = isSaved ? (isShared ? "Shares number" : "Number") : (isShared ? "Would share number" : "Would be number")
        return "\(start) \(place) of your \(count) on the \(species) page\(doubt)."
    }

    /// `placeOnPage` as a large figure with a line under it.
    public struct PlaceFigure: Hashable, Sendable {
        /// "#3 of 10"
        public let figure: String
        /// "It would have this place on the Azumarill page"
        public let caption: String
        /// What it is only so for. Always shown.
        public let doubt: String?
    }

    /// Nil where `placeOnPage` is.
    public func placeFigure(_ verdict: BuildRecommendation.Verdict) -> PlaceFigure? {
        guard let place = verdict.place else { return nil }
        let count = recommendation.verdicts.count, page = "on the \(species) page"
        let doubt = verdict.reasons.contains(.levelUnknown) && verdict.built?.level != league.maxLevel ? "Only if it still fits: its level is unknown." : nil
        if count == 1 { return PlaceFigure(figure: "Only copy", caption: "It would be your only one \(page).", doubt: doubt) }
        return PlaceFigure(figure: "#\(place) of \(count)", caption: "It would \(verdict.reasons.contains(.tied) ? "share" : "have") this place \(page).", doubt: doubt)
    }

    /// Beside the wins of a copy that is not the first: "2 fewer than the first", "as many as the first".
    public func winsBesideFirst(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let first = recommendation.best.first, verdict.place != 1, let mine = verdict.record?.wins, let best = first.record?.wins else { return nil }
        return mine == best ? "as many as the first" : "\(abs(best - mine)) \(mine < best ? "fewer" : "more") than the first"
    }

    /// For a row: "Level 20 to 43.5, for 1499 CP."
    public func levelFact(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let built = verdict.built else { return nil }
        let level = verdict.copy.level
        if case .evolveFirst = advice[verdict.id] { return level.map { "Level \(levelText($0)) now." } ?? "Level unknown." }
        if let level, level < built.level { return "Level \(levelText(level)) to \(levelText(built.level)), for \(built.cp) CP." }
        if let level { return "At its level, \(levelText(level)): \(built.cp) CP." }
        let cp = checks[verdict.id]?.copy.pokemon.cp ?? 0
        return (cp > 0 ? "\(cp) CP now, level" : "Level and CP") + " unknown. Would be \(built.cp) CP at level \(levelText(built.level))."
    }

    /// What `VerdictEngine` says about the targets, as a reason. Nil if it did not check them.
    public func strictReason(_ verdict: BuildRecommendation.Verdict) -> BuildReason? {
        guard let check = checks[verdict.id], case .fits = check.build else { return nil }
        if check.targets.isEmpty { return .noStrictTargets }
        if check.metCount > 0 { return .meetsStrictTarget }
        return check.possibleCount > 0 ? nil : .missesEveryStrictTarget
    }

    /// For a copy without a CP, which could be past the cap: "It may meet 1 of 4 targets: only if it is not already past the cap."
    func mayMeet(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], check.metCount == 0, check.possibleCount > 0 else { return nil }
        return "It may meet \(check.possibleCount) of \(check.targets.count) targets: only if it is not already past the cap."
    }

    /// For a row beside the build: "Meets 1 of 4 targets". Nil if there is nothing to say.
    public func strictShort(_ verdict: BuildRecommendation.Verdict) -> String? {
        guard let check = checks[verdict.id], !check.targets.isEmpty else { return nil }
        let count = check.targets.count
        if mayMeet(verdict) != nil { return "May meet \(check.possibleCount) of \(count) targets" }
        switch strictReason(verdict) {
        case .meetsStrictTarget: return count == 1 ? "Meets the one target" : count == check.metCount ? "Meets \(count == 2 ? "both" : "all \(count)") targets" : "Meets \(check.metCount) of \(count) targets"
        case .missesEveryStrictTarget: return count == 1 ? "Misses the one target" : "Misses \(count == 2 ? "both" : "all \(count)") targets"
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
        case .inWideBuildOnly: return "It is in no build, though \(region) holds it (\(aside))."
        case .inFamilyOnly:
            return "It is in no build, but in the \(region.prefix(1).lowercased() + region.dropFirst()) (\(aside)): similar spreads that are not a build."
        case .inNoBuild: return "It is in no build (\(aside))."
        case .noBuildsKnown: return "No builds are published for \(species) in \(league.label) League."

        case .meetsStrictTarget:
            guard let check else { return nil }
            let names = check.targets.filter(\.isMet).map(\.target.name).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            let old = check.outdatedNote.map { " " + $0 } ?? ""
            return check.targets.count == 1 ? "It meets the one target, \(names)." + old
                : "It meets \(check.metCount) of \(check.targets.count) targets\(check.metCount == 1 ? ", \(names)" : "")." + old
        case .missesEveryStrictTarget:
            guard let check else { return nil }
            guard let closest = check.closestMiss else { return "It misses every target." }
            let gap = closest.sentence.dropFirst("Misses ".count)
            return check.targets.count == 1 ? "It misses the one target, \(closest.target.name), \(gap)."
                : "It misses every target. The closest is \(closest.target.name), missed \(gap)."
        case .noStrictTargets: return NoTargets.sentence(species, league, switchedOff: check?.switchedOffCount ?? 0)

        case .tooHighForLeague:
            if case .overCP(let cp) = check?.build {
                // The CP is what it has as this species, not what the game shows before it evolves.
                return check?.evolvesFrom == nil ? "It is already \(cp) CP, over the cap of \(league.maxCP)."
                    : "As \(species) it would be \(cp) CP, over the cap of \(league.maxCP)."
            }
            if let level = verdict.copy.level, level > league.maxLevel {
                return "It is level \(levelText(level)), which only a best buddy reaches. The order here is for level \(levelText(league.maxLevel))."
            }
            return "It is already over the CP cap of \(league.maxCP)."
        case .needsPowerUp:
            guard let from = verdict.copy.level, let built = verdict.built else { return nil }
            return "Power it up from level \(levelText(from)) to \(levelText(built.level)), for \(built.cp) CP."
        case .levelUnknown:
            guard let built = verdict.built else { return nil }
            return "Its level is unknown. It fits only if it is not above level \(levelText(built.level)) now."

        case .aheadByBuild:
            guard let next = next(after: verdict) else { return nil }
            // Builds come before wins, so the next one can win more. That must not go unsaid.
            let wins = difference(next, from: verdict).map { ", with \($0)" } ?? ""
            let rule = winsMore(next, than: verdict) ? " Builds come before wins in this order." : ""
            return "Next is \(next.copy.ivs.text), \(Self.place(next.placement))\(wins).\(rule)"
        case .aheadByWins:
            guard let next = next(after: verdict), let mine = verdict.record?.wins, let theirs = next.record?.wins else { return nil }
            return "Next is \(next.copy.ivs.text), with \(mine - theirs) fewer \(mine - theirs == 1 ? "win" : "wins")."
        case .aheadByStatProduct:
            guard let next = next(after: verdict) else { return nil }
            let same = Self.same(next)
            return "Next is \(next.copy.ivs.text)" + (same.isEmpty ? ", with a lower stat product."
                : ": \(same.joined(separator: ", ")), and only a lower stat product.")
        case .tied:
            let twins = recommendation.verdicts.filter { $0.place == verdict.place && $0.id != verdict.id }
            return "Too close to call against \(Self.names(twins)): \((Self.same(verdict) + ["same stat product"]).joined(separator: ", "))."
        }
    }

    /// "It wins 327 of 603 simulated matchups and is rank 12 of 4096 by stat product."
    func standing(_ verdict: BuildRecommendation.Verdict) -> String {
        let rank = verdict.rank.map { "rank \($0) of 4096 by stat product" }
        guard let record = verdict.record else { return rank.map { "It is \($0)." } ?? "It has no rank." }
        return "It \(Self.wins(record))" + (rank.map { " and is \($0)." } ?? ".")
    }

    /// Another copy that needs far fewer level steps, because that can matter more than a few wins. Facts only:
    /// "7/15/13 needs the least power-up, level 47 to 49: in no build, 5 fewer wins."
    func closestToItsLevel(than first: BuildRecommendation.Verdict) -> String? {
        func levels(_ verdict: BuildRecommendation.Verdict) -> Double? {
            if case .evolveFirst = advice[verdict.id] { return nil }
            guard verdict.place != nil, let level = verdict.copy.level, let built = verdict.built else { return nil }
            return built.level - level
        }
        guard let mine = levels(first), let closest = recommendation.verdicts.filter({ levels($0) != nil })
            .min(by: { levels($0)! < levels($1)! }), closest.id != first.id, let its = levels(closest), mine - its >= 10,
            let from = closest.copy.level, let to = closest.built?.level else { return nil }
        let least = "needs the least power-up\(its == 0 ? ", none" : ", level \(levelText(from)) to \(levelText(to))")"
        if closest.id == next(after: first)?.id { return "That one \(least)." }
        var facts: [String] = []
        if closest.placement != nil { facts.append(Self.place(closest.placement)) }
        facts += [difference(closest, from: first), closest.rank.map { "rank \($0)" }].compactMap(\.self)
        return "\(closest.copy.ivs.text) \(least): \(facts.joined(separator: ", "))."
    }

    /// A copy further down that wins more than the first, unless "Next is" has said so.
    func moreWins(than first: BuildRecommendation.Verdict, isNextNamed: Bool = true) -> String? {
        guard let most = recommendation.verdicts.filter({ $0.place != nil && $0.record != nil }).max(by: { $0.record!.wins < $1.record!.wins }),
              winsMore(most, than: first), let next = next(after: first),
              !isNextNamed || next.record?.wins != most.record?.wins, let more = difference(most, from: first) else { return nil }
        let rule = isNextNamed && winsMore(next, than: first) ? "." : ": builds come before wins in this order."
        return "\(most.copy.ivs.text), \(Self.place(most.placement)), has \(more)\(rule)"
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
        "wins \(record.wins) of \(record.total) simulated matchups" + (record.ties > 0 ? ", ties \(record.ties)," : "")
    }

    /// "Too close to call between 0/14/8 and 1/15/11: same build, same wins, same stat product."
    static func tie(_ verdicts: [BuildRecommendation.Verdict], saysWhy: Bool = true) -> String {
        guard verdicts.count > 1 else { return "" }
        let ivs = Set(verdicts.map(\.copy.ivs))
        if ivs.count == 1 { return "Too close to call: \(verdicts.count) copies have the same IVs, \(verdicts[0].copy.ivs.text)." }
        return "Too close to call between \(names(verdicts))"
            + (saysWhy ? ": " + (same(verdicts[0]) + ["same stat product"]).joined(separator: ", ") : "") + "."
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
        if let record = first.record { sentences.append("Each \(Self.wins(record)).".replacing(",.", with: ".")) }
        return sentences + targets(sharedBy: best)
    }

    /// "Both miss every target."
    func targets(sharedBy best: [BuildRecommendation.Verdict]) -> [String] {
        let subject = best.count == 2 ? "Both" : "All \(best.count)"
        var sentences: [String] = []
        let checked = best.compactMap { checks[$0.id] }.filter { !$0.targets.isEmpty }
        if checked.count == best.count {
            if checked.allSatisfy({ $0.metCount + $0.possibleCount == 0 }) {
                sentences.append("\(subject) miss every target.")
            } else {
                sentences += zip(best, checked).map {
                    $1.possibleCount > 0 ? "\($0.copy.ivs.text) may meet \($1.possibleCount) of \($1.targets.count) targets: only if it is not already past the cap."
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
        case .family: same.append("also only in a family")
        case .wide: same.append("also only in Build 1 wide")
        default: same.append("same build")
        }
        if verdict.record != nil { same.append("same wins") }
        return same
    }

    /// "in Build 1", "only in Build 1 wide", "in no build"
    private static func place(_ placement: BuildPlacement?) -> String {
        guard let placement, let region = placement.region else { return "in no build" }
        switch placement.tier {
        case .wide: return "only in \(region.shortName)"
        case .family: return "in no build, only in the \(region.shortName.prefix(1).lowercased() + region.shortName.dropFirst())"
        default: return "in \(region.shortName)"
        }
    }

    private static func names(_ verdicts: [BuildRecommendation.Verdict]) -> String {
        verdicts.map(\.copy.ivs.text).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }
}
