/// Facts for the app to put into words. The raw value is the id.
public enum BuildReason: String, CaseIterable, Sendable {
    // Where the copy sits. Exactly one of these.
    case inBuild, inWideBuildOnly, inFamilyOnly, inNoBuild
    /// There are no builds to compare with for this species, league and preset.
    case noBuildsKnown

    // About strict targets, by `TargetChecker` alone. Exactly one of these.
    case meetsStrictTarget, missesEveryStrictTarget, noStrictTargets

    // About the level. At most one of these.
    /// Above the level it would be built to, so over the CP or level cap.
    case tooHighForLeague
    case needsPowerUp, levelUnknown

    /// Other IVs share its place: equal in all that the copies are ranked by.
    case tied
}

/// The player's copies of one species, in order, for one preset. `CopyRanking` makes them, for all presets at once.
///
/// By average battle score, then by battles won. Copies that are equal in both share a place, and the one that takes less stardust
/// is listed first. Builds are no part of the order: a build is a group of IVs, and pogodives.com does not rank them. Without
/// averages the order is by wins, and without wins by IV rank.
public struct BuildRecommendation: Sendable {
    /// What the copies are ranked by.
    public enum Mode: Hashable, Sendable { case score, wins, ivRank }

    public struct Verdict: Sendable, Identifiable {
        public let copy: DiveCopy
        /// 1 is first. Copies with the same place are tied. Nil if the copy is too high for the league.
        public fileprivate(set) var place: Int?
        /// Nil if there are no builds.
        public let placement: BuildPlacement?
        /// In the shield scenarios that the preset counts. Nil without a usable dive.
        public let record: DiveRecord?
        /// Over the same battles. Nil without averages.
        public let score: SpreadFacts.Score?
        /// By stat product among all spreads.
        public let rank: Int?
        /// At the level it would be built to. Nil if it fits at no level.
        public let built: LeveledStats?
        /// To the level it would be built to. Nil if the level or the price is not known, or if it should evolve first.
        public let cost: PowerUpCost?
        /// There is nothing to pay and nothing to evolve: it is at the level that it plays at.
        public let isReady: Bool
        let hasToEvolve: Bool
        public let targets: [StrictTargetVerdict]
        public fileprivate(set) var reasons: [BuildReason]

        public var id: String { copy.id }
        public var meetsStrictTarget: Bool { targets.contains(where: \.meetsStrictTarget) }

        init(_ copy: DiveCopy, _ facts: SpreadFacts, _ state: CopyState, cost: PowerUpCost?, _ preset: BuildPreset, _ strict: StrictTargets) {
            let isTooHigh = BuildRecommendation.isTooHigh(copy, builtAs: facts.built), placement = facts.placements[preset]
            targets = strict.verdicts(for: copy.ivs, isTooHigh: isTooHigh)
            let place: BuildReason = switch placement?.tier {
            case nil: .noBuildsKnown
            case .primary?, .fork?, .rankOne?: .inBuild
            case .wide: .inWideBuildOnly
            case .family: .inFamilyOnly
            case .outside: .inNoBuild
            }
            var reasons = [place]
            reasons.append(targets.isEmpty ? .noStrictTargets : targets.contains(where: \.meetsStrictTarget) ? .meetsStrictTarget : .missesEveryStrictTarget)
            if isTooHigh {
                reasons.append(.tooHighForLeague)
            } else if let level = copy.level {
                if level < facts.built!.level { reasons.append(.needsPowerUp) }
            } else {
                reasons.append(.levelUnknown)
            }
            (self.copy, self.placement, self.reasons) = (copy, placement, reasons)
            (record, score) = isTooHigh ? (nil, nil) : (facts.records[preset], facts.scores[preset])
            (rank, built, self.cost, hasToEvolve) = (facts.ivRank, facts.built, cost, state.hasToEvolve)
            isReady = !isTooHigh && copy.level.map { $0 >= facts.built!.level } == true && !state.hasToEvolve && !state.shouldEvolveFirst
        }

        /// Lower comes first.
        fileprivate func isListed(before other: Verdict, _ mode: Mode) -> Bool {
            let ranked = zip(ranking(mode), other.ranking(mode)).first { $0 != $1 }
            if let ranked { return ranked.0 < ranked.1 }
            let mine = effort + [rank ?? .max] + ivs, its = other.effort + [other.rank ?? .max] + other.ivs
            if let pair = zip(mine, its).first(where: { $0 != $1 }) { return pair.0 < pair.1 }
            return id < other.id
        }

        /// What a place is given for.
        fileprivate func ranking(_ mode: Mode) -> [Int] {
            switch mode {
            case .score: [score!.rank, -record!.wins]
            case .wins: [-record!.wins]
            case .ivRank: [rank ?? .max]
            }
        }
        private var effort: [Int] { [cost?.stardust ?? .max, hasToEvolve ? 1 : 0] }
        private var ivs: [Int] { [copy.ivs.attack, copy.ivs.defense, copy.ivs.stamina] }
    }

    public enum DiveUse: Hashable, Sendable {
        case notGiven
        case used
        /// Wins were left out because the dive does not go with the builds.
        case refused(Refusal)
    }

    public enum Refusal: Hashable, Sendable {
        /// Another species, league, cup, moveset or level cap.
        case differentDive
        /// Another build of the simulator or gamemaster.
        case differentVintage(dive: DiveStamps, builds: DiveStamps)
        /// It lacks a copy's spread, or the play and setting that builds are about.
        case missingResults
    }

    /// The first copy's IVs under another preset.
    public struct OtherTop: Hashable, Sendable {
        public let preset: BuildPreset
        public let ivs: IVs
    }

    public let preset: BuildPreset
    public let mode: Mode
    /// In order, then those too high for the league.
    public let verdicts: [Verdict]
    public let diveUse: DiveUse
    /// How many have a place.
    public let usableCount: Int
    /// The distinct IVs in the first place, in order. More than one is a tie.
    public let tops: [IVs]
    /// The first copy in the order of those that win the most, if they win more than the first one.
    public let mostWins: Verdict?
    /// The first copy in the order that needs nothing, if the first one of all needs something.
    public let firstReady: Verdict?
    /// The presets in which the first copy's IVs are not in the first place, and what is.
    public internal(set) var otherTops: [OtherTop] = []
    /// IVs that win every battle that the first copy wins, and more.
    var coversFirst: Set<IVs> = []

    /// The first that is not too high for the league.
    public var first: Verdict? { usableCount == 0 ? nil : verdicts[0] }
    /// All in the first place.
    public var best: [Verdict] { Array(verdicts.prefix { $0.place == 1 }) }
    public var isTie: Bool { tops.count > 1 }

    /// The builds to compare with: pogodives.com's own play, against opponents with PvPoke's IVs.
    static let play = DivePlay.pogodives
    static let setting = DiveSetting.standard

    /// For one preset alone; see `CopyRanking`.
    init?(_ copies: [DiveCopy], _ states: [String: CopyState] = [:], as id: SpeciesID, in league: League, preset: BuildPreset,
          builds: SpeciesBuilds?, vintage: BuildVintage?, targets items: [TargetSet.Item] = [],
          dive: DiveCore? = nil, averages: DiveAverages? = nil, species table: SpeciesTable) {
        guard let order = CopyRanking(copies, states, as: id, in: league, builds: builds, vintage: vintage, targets: items, dive: dive,
                                      averages: averages, species: table)?.orders[preset] else { return nil }
        self = order
    }

    init(_ preset: BuildPreset, _ mode: Mode, _ diveUse: DiveUse, _ all: [Verdict]) {
        func isTooHigh(_ verdict: Verdict) -> Bool { verdict.reasons.contains(.tooHighForLeague) }
        var usable = all.filter { !isTooHigh($0) }.sorted { $0.isListed(before: $1, mode) }
        var start = 0
        while start < usable.count {
            let ranking = usable[start].ranking(mode), end = usable[start...].firstIndex { $0.ranking(mode) != ranking } ?? usable.count
            let isTied = usable[start..<end].contains { $0.copy.ivs != usable[start].copy.ivs }
            for index in start..<end {
                usable[index].place = start + 1
                if isTied { usable[index].reasons.append(.tied) }
            }
            start = end
        }
        (self.preset, self.mode, self.diveUse, usableCount) = (preset, mode, diveUse, usable.count)
        verdicts = usable + all.filter(isTooHigh).sorted { $0.isListed(before: $1, .ivRank) }
        tops = usable.prefix { $0.place == 1 }.map(\.copy.ivs).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        let most = usable.compactMap { $0.record?.wins }.max()
        mostWins = most.flatMap { most in most > usable[0].record!.wins ? usable.first { $0.record!.wins == most } : nil }
        firstReady = usable.first?.isReady == false ? usable.first(where: \.isReady) : nil
    }

    /// Above the level that the builds are for, or fits at no level. One of unknown level gets the benefit of the doubt.
    static func isTooHigh(_ copy: DiveCopy, as species: Species, in league: League) -> Bool {
        isTooHigh(copy, builtAs: IVMath.stats(species.base, copy.ivs, maxLevel: league.maxLevel, maxCP: league.maxCP, shadow: species.isShadow))
    }

    static func isTooHigh(_ copy: DiveCopy, builtAs built: LeveledStats?) -> Bool { built.map { copy.level ?? 0 > $0.level } ?? true }

    static func refusal(of dive: DiveCore, _ id: SpeciesID, _ league: League, _ builds: SpeciesBuilds?,
                        _ vintage: BuildVintage?, _ table: SpeciesTable) -> Refusal? {
        guard dive.league == league, dive.cup == nil, dive.levelCap == .standard,
              table.id(species: dive.species, shadow: dive.isShadow) == id else { return .differentDive }
        if let builds {
            guard dive.species == builds.diveSpecies, dive.moveset == builds.moveset else { return .differentDive }
        }
        if let vintage, vintage.stamps != dive.stamps {
            return .differentVintage(dive: dive.stamps, builds: vintage.stamps)
        }
        return nil
    }

    /// Wins as the page counts them for this preset.
    static func record(of ivs: IVs, in dive: DiveCore, _ preset: BuildPreset) -> DiveRecord? {
        dive.outcomes(of: ivs, play: play, setting: setting).map { outcomes in
            DiveRecord(outcomes.enumerated().lazy.filter { preset.counts(dive.shields[$0.offset % dive.shields.count]) }.map(\.element))
        }
    }
}

// MARK: The list

extension BuildRecommendation {
    /// How many copies a list shows before it is opened.
    static let shortCount = 5

    /// The first few, and further down those that the card names. All of them if there are hardly more.
    public var shortList: [Verdict] {
        guard verdicts.count > Self.shortCount + 1 else { return verdicts }
        let named = Set([mostWins?.id, firstReady?.id, firstCover?.id].compactMap(\.self))
        return verdicts.enumerated().filter { $0.offset < Self.shortCount || named.contains($0.element.id) }.map(\.element)
    }

    /// The first copy in the order that wins all that the first one wins, and more.
    var firstCover: Verdict? { coversFirst.isEmpty ? nil : verdicts.first { coversFirst.contains($0.copy.ivs) } }

    /// The copies by where they sit among the builds, in the site's order of these. A build without a copy is there too.
    public func sections(_ builds: SpeciesBuilds) -> [CopySection] {
        guard let regions = builds.presets[preset], let first else { return [] }
        let usable = verdicts.filter { $0.place != nil }
        let proper = regions.builds.filter { $0.role != .wide }, wide = regions.builds.filter { $0.role == .wide }
        var sections = proper.map { build in
            CopySection(title: build.region.title, isBuild: true, copies: usable.filter { $0.placement?.region == build.region },
                        promise: "Every IV spread here wins the same \(build.guaranteedInPreset) of the \(regions.decisionMatchups) battles that IVs decide.")
        }
        for region in wide.map(\.region) + regions.families {
            sections.append(CopySection(title: region.title, isBuild: false, copies: usable.filter { $0.placement?.region == region }, promise: nil))
        }
        sections.append(CopySection(title: "In no build", isBuild: false, copies: usable.filter { $0.placement?.tier == .outside }, promise: nil))
        // The first copy is not in a wide region that a build proper has too: `placement` takes the build.
        assert(sections.reduce(0) { $0 + $1.copies.count } == usable.count, "\(first.id)")
        return sections.filter { $0.isBuild || !$0.copies.isEmpty }
    }
}

/// The copies in one build, near one or in none.
public struct CopySection: Sendable, Identifiable {
    /// "Build 1 (main)", "Near Build 1 (not a build)", "In no build"
    public let title: String
    /// A build proper.
    public let isBuild: Bool
    /// In the order of the list, with their places.
    public let copies: [BuildRecommendation.Verdict]
    /// What the build is certain of. Nil for all else.
    public let promise: String?
    public var id: String { title }
}
