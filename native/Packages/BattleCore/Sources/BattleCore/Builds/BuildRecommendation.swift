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

    // What puts the copy ahead of the next place. At most one of these.
    case aheadByBuild, aheadByWins, aheadByStatProduct
    /// Nothing here separates it from another copy: too close to call.
    case tied
}

/// The player's copies of one species, in the order in which they are worth building.
///
/// By build first (`BuildTier`), then by matchups won if there is a dive to count them in, then by stat
/// product. Copies that are equal in all of these share a place. The best copy can still be in no build and
/// miss every strict target: say so.
public struct BuildRecommendation: Sendable {
    public struct Verdict: Sendable, Identifiable {
        public let copy: DiveCopy
        /// 1 is best. Copies with the same place are tied. Nil if the copy is too high for the league.
        public let place: Int?
        /// Nil if there are no builds.
        public let placement: BuildPlacement?
        /// In the shield scenarios that the preset counts. Nil without a usable dive.
        public let record: DiveRecord?
        /// By stat product among all spreads.
        public let rank: Int?
        /// At the level it would be built to. Nil if it fits at no level.
        public let built: LeveledStats?
        public let targets: [StrictTargetVerdict]
        public let reasons: [BuildReason]

        public var id: String { copy.id }
        public var meetsStrictTarget: Bool { targets.contains(where: \.meetsStrictTarget) }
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

    public let preset: BuildPreset
    /// By place, then those too high for the league. Copies that share a place are in the order they were given.
    public let verdicts: [Verdict]
    public let diveUse: DiveUse

    /// More than one if it is too close to call, none if every copy is too high for the league.
    public var best: [Verdict] { verdicts.filter { $0.place == 1 } }
    public var isTooCloseToCall: Bool { best.count > 1 }

    /// The builds to compare with: pogodives.com's own play, against opponents with PvPoke's IVs.
    static let play = DivePlay.pogodives
    static let setting = DiveSetting.standard

    /// Nil if ids repeat or the gamemaster lacks the species.
    ///
    /// - Parameters:
    ///   - copies: IVs, and level now, of Pokemon that are or can become `id`.
    ///   - builds: from `BundledBuilds`, with its `vintage`.
    ///   - targets: `TargetSet.Entry.items(in:)` for `id`.
    ///   - dive: the CORE file of the same dive, to count wins in.
    public init?(_ copies: [DiveCopy], as id: SpeciesID, in league: League, preset: BuildPreset,
                 builds: SpeciesBuilds?, vintage: BuildVintage?, targets items: [TargetSet.Item] = [],
                 dive: DiveCore? = nil, species table: SpeciesTable) {
        let checker = TargetChecker(species: table, league: league, maxLevel: league.maxLevel)
        guard Set(copies.map(\.id)).count == copies.count, let species = table[id],
              let strict = StrictTargets(items, for: id, checker: checker) else { return nil }
        let regions = builds?.presets[preset]
        let ranks = RankTable(species: id, species.base, maxLevel: league.maxLevel, maxCP: league.maxCP,
                              shadow: species.isShadow)

        var candidates = copies.map { copy -> Candidate in
            let built = IVMath.stats(species.base, copy.ivs, maxLevel: league.maxLevel, maxCP: league.maxCP,
                                     shadow: species.isShadow)
            // What `RankTable` compares, without its last tie-breaks.
            let product = IVMath.comparisonStats(species: id, species.base, copy.ivs, maxLevel: league.maxLevel,
                                                 maxCP: league.maxCP, shadow: species.isShadow)?.stats.product
            let isTooHigh = Self.isTooHigh(copy, builtAs: built)
            return Candidate(copy: copy, built: built, isTooHigh: isTooHigh,
                             placement: regions?.placement(of: copy.ivs), product: product ?? 0)
        }

        var diveUse = DiveUse.notGiven
        if let dive {
            if let refusal = Self.refusal(of: dive, id, league, builds, vintage, table) {
                diveUse = .refused(refusal)
            } else {
                let records = candidates.map { $0.isTooHigh ? nil : Self.record(of: $0.copy.ivs, in: dive, preset) }
                // Wins must be known for all or they cannot order the copies.
                if zip(candidates, records).allSatisfy({ $0.isTooHigh || $1 != nil }) {
                    diveUse = .used
                    for index in candidates.indices { candidates[index].record = records[index] }
                } else {
                    diveUse = .refused(.missingResults)
                }
            }
        }

        let usable = candidates.enumerated().filter { !$0.element.isTooHigh }.sorted {
            $0.element.isAhead(of: $1.element) != nil
                || $1.element.isAhead(of: $0.element) == nil && $0.offset < $1.offset
        }.map(\.element)
        var verdicts: [Verdict] = []
        for (index, candidate) in usable.enumerated() {
            let place = usable.firstIndex { $0.isAhead(of: candidate) == nil }! + 1
            let next = usable[index...].lazy.compactMap { candidate.isAhead(of: $0) }.first
            let isTied = usable.count { $0.isAhead(of: candidate) == nil && candidate.isAhead(of: $0) == nil } > 1
            verdicts.append(candidate.verdict(place: place, ranks: ranks, strict: strict,
                                              order: isTied ? .tied : next))
        }
        verdicts += candidates.filter(\.isTooHigh).map {
            $0.verdict(place: nil, ranks: ranks, strict: strict, order: nil)
        }
        self.preset = preset
        self.verdicts = verdicts
        self.diveUse = diveUse
    }

    /// Above the level that the builds are for, or fits at no level. One of unknown level gets the benefit of the doubt.
    static func isTooHigh(_ copy: DiveCopy, as species: Species, in league: League) -> Bool {
        isTooHigh(copy, builtAs: IVMath.stats(species.base, copy.ivs, maxLevel: league.maxLevel, maxCP: league.maxCP, shadow: species.isShadow))
    }

    private static func isTooHigh(_ copy: DiveCopy, builtAs built: LeveledStats?) -> Bool { built.map { copy.level ?? 0 > $0.level } ?? true }

    private static func refusal(of dive: DiveCore, _ id: SpeciesID, _ league: League, _ builds: SpeciesBuilds?,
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
            let counted = outcomes.enumerated()
                .filter { preset.counts(dive.shields[$0.offset % dive.shields.count]) }.map(\.element)
            func count(_ wanted: DiveOutcome) -> Int { counted.count { $0 == wanted } }
            return DiveRecord(wins: count(.win), ties: count(.tie), losses: count(.loss))
        }
    }

    private struct Candidate {
        let copy: DiveCopy
        let built: LeveledStats?
        let isTooHigh: Bool
        let placement: BuildPlacement?
        let product: Double
        var record: DiveRecord?

        /// What puts it ahead of `other`, or nil if it is not.
        func isAhead(of other: Candidate) -> BuildReason? {
            if let mine = placement?.tier, let theirs = other.placement?.tier, mine != theirs {
                return mine < theirs ? .aheadByBuild : nil
            }
            if let mine = record?.wins, let theirs = other.record?.wins, mine != theirs {
                return mine > theirs ? .aheadByWins : nil
            }
            return product > other.product ? .aheadByStatProduct : nil
        }

        func verdict(place: Int?, ranks: RankTable, strict: StrictTargets, order: BuildReason?) -> Verdict {
            let targets = strict.verdicts(for: copy.ivs, isTooHigh: isTooHigh)
            var reasons: [BuildReason] = []
            switch placement?.tier {
            case nil: reasons.append(.noBuildsKnown)
            case .primary?, .fork?, .rankOne?: reasons.append(.inBuild)
            case .wide: reasons.append(.inWideBuildOnly)
            case .family: reasons.append(.inFamilyOnly)
            case .outside: reasons.append(.inNoBuild)
            }
            if targets.isEmpty {
                reasons.append(.noStrictTargets)
            } else {
                reasons.append(targets.contains(where: \.meetsStrictTarget)
                               ? .meetsStrictTarget : .missesEveryStrictTarget)
            }
            if isTooHigh {
                reasons.append(.tooHighForLeague)
            } else if let level = copy.level {
                if level < built!.level { reasons.append(.needsPowerUp) }
            } else {
                reasons.append(.levelUnknown)
            }
            if let order { reasons.append(order) }
            return Verdict(copy: copy, place: place, placement: placement, record: record,
                           rank: ranks.rank(of: copy.ivs), built: built, targets: targets, reasons: reasons)
        }
    }
}
