/// What one IV spread is and does on one page, in every preset. None of it depends on a copy, so copies with the same IVs share it.
public struct SpreadFacts: Sendable {
    public struct Score: Hashable, Sendable {
        public let mean: DiveMean
        /// 1 and how many of the 4096 spreads have a higher average.
        public let rank: Int
    }

    public let ivs: IVs
    /// At the level it would be built to. Nil if it fits at no level.
    public let built: LeveledStats?
    /// By stat product among all spreads.
    public let ivRank: Int?
    /// In the shield scenarios that a preset counts. Empty without a usable dive.
    public let records: [BuildPreset: DiveRecord]
    /// Empty without averages.
    public let scores: [BuildPreset: Score]
    /// The average of each shield scenario. Empty without averages.
    public let averages: [DiveShields: DiveMean]
    /// Empty without builds.
    public let placements: [BuildPreset: BuildPlacement]
}

/// What it takes to use a copy, besides its IVs and level.
public struct CopyState: Hashable, Sendable {
    let isLucky: Bool
    /// It is something else now, and becomes this Pokemon.
    let hasToEvolve: Bool
    /// It is no final form, and powering it up as it is would be a mistake: see `PowerUpAdvice.evolveFirst`.
    let shouldEvolveFirst: Bool

    init(isLucky: Bool = false, hasToEvolve: Bool = false, shouldEvolveFirst: Bool = false) {
        (self.isLucky, self.hasToEvolve, self.shouldEvolveFirst) = (isLucky, hasToEvolve, shouldEvolveFirst)
    }

    public init(_ check: CopyVerdict, _ advice: PowerUpAdvice?) {
        let isTrap = if case .evolveFirst = advice { true } else { false }
        self.init(isLucky: check.copy.pokemon.isLucky, hasToEvolve: check.stillToEvolve != nil, shouldEvolveFirst: isTrap)
    }
}

/// The player's copies of one species, in order for each preset, with the facts of every IV spread among them. All of it is worked
/// out here, once.
public struct CopyRanking: Sendable {
    /// One for each distinct spread.
    public let spreads: [IVs: SpreadFacts]
    public let orders: [BuildPreset: BuildRecommendation]
    public let diveUse: BuildRecommendation.DiveUse

    /// Nil if ids repeat or the gamemaster lacks the species.
    ///
    /// - Parameters:
    ///   - copies: IVs, and level now, of Pokemon that are or can become `id`.
    ///   - states: By copy id. One without counts as neither lucky nor in need of evolving.
    ///   - builds: from `BundledBuilds`, with its `vintage`.
    ///   - targets: `TargetSet.Entry.items(in:)` for `id`.
    ///   - dive: the CORE file of the same dive, to count wins in.
    ///   - averages: of `dive`. Without them the copies are ordered by wins.
    public init?(_ copies: [DiveCopy], _ states: [String: CopyState] = [:], as id: SpeciesID, in league: League, builds: SpeciesBuilds?,
                 vintage: BuildVintage?, targets items: [TargetSet.Item] = [], dive: DiveCore? = nil, averages: DiveAverages? = nil,
                 species table: SpeciesTable) {
        typealias Order = BuildRecommendation
        let checker = TargetChecker(species: table, league: league, maxLevel: league.maxLevel)
        guard Set(copies.map(\.id)).count == copies.count, let species = table[id],
              let strict = StrictTargets(items, for: id, checker: checker) else { return nil }
        let ranks = RankTable(species: id, species.base, maxLevel: league.maxLevel, maxCP: league.maxCP, shadow: species.isShadow)
        var built: [IVs: LeveledStats] = [:]
        for ivs in Set(copies.map(\.ivs)) {
            built[ivs] = IVMath.stats(species.base, ivs, maxLevel: league.maxLevel, maxCP: league.maxCP, shadow: species.isShadow)
        }
        let usable = copies.filter { !Order.isTooHigh($0, builtAs: built[$0.ivs]) }

        var diveUse = Order.DiveUse.notGiven, outcomes: [IVs: [DiveOutcome]] = [:]
        if let dive {
            if let refusal = Order.refusal(of: dive, id, league, builds, vintage, table) {
                diveUse = .refused(refusal)
            } else {
                diveUse = .used
                for ivs in Set(usable.map(\.ivs)) {
                    // Wins must be known for all or they cannot order the copies.
                    guard let known = dive.outcomes(of: ivs, play: Order.play, setting: Order.setting) else {
                        (diveUse, outcomes) = (.refused(.missingResults), [:])
                        break
                    }
                    outcomes[ivs] = known
                }
            }
        }
        /// The positions in `outcomes` that a preset counts.
        let counted = Dictionary(uniqueKeysWithValues: BuildPreset.allCases.map { preset in
            (preset, dive.map { dive in (0..<dive.opponents.count * dive.shields.count).filter { preset.counts(dive.shields[$0 % dive.shields.count]) } } ?? [])
        })
        let averages = diveUse == .used ? averages : nil
        let tables = Dictionary(uniqueKeysWithValues: BuildPreset.allCases.compactMap { preset in averages?.ranks(preset, play: Order.play).map { (preset, $0) } })

        var spreads: [IVs: SpreadFacts] = [:]
        for ivs in Set(copies.map(\.ivs)) {
            var records: [BuildPreset: DiveRecord] = [:], scores: [BuildPreset: SpreadFacts.Score] = [:], placements: [BuildPreset: BuildPlacement] = [:]
            for preset in BuildPreset.allCases {
                placements[preset] = builds?.presets[preset]?.placement(of: ivs)
                guard let known = outcomes[ivs] else { continue }
                records[preset] = DiveRecord(counted[preset]!.lazy.map { known[$0] })
                if let mean = averages?.mean(of: ivs, preset, play: Order.play), let table = tables[preset] {
                    scores[preset] = .init(mean: mean, rank: table.rank(of: mean))
                }
            }
            let each = averages.map { averages in averages.shields.compactMap { shields in averages.mean(of: ivs, shields: shields, play: Order.play).map { (shields, $0) } } }
            spreads[ivs] = SpreadFacts(ivs: ivs, built: built[ivs], ivRank: ranks.rank(of: ivs), records: records, scores: scores,
                                       averages: outcomes[ivs] == nil ? [:] : Dictionary(uniqueKeysWithValues: each ?? []), placements: placements)
        }

        let costs = Dictionary(uniqueKeysWithValues: usable.map { ($0.id, Self.cost($0, built[$0.ivs]!, states[$0.id] ?? CopyState(), species)) })
        var orders: [BuildPreset: BuildRecommendation] = [:]
        for preset in BuildPreset.allCases {
            let mode: Order.Mode = diveUse != .used || usable.isEmpty ? .ivRank : usable.allSatisfy { spreads[$0.ivs]!.scores[preset] != nil } ? .score : .wins
            let verdicts = copies.map { copy in
                Order.Verdict(copy, spreads[copy.ivs]!, states[copy.id] ?? CopyState(), cost: costs[copy.id] ?? nil, preset, strict)
            }
            orders[preset] = BuildRecommendation(preset, mode, diveUse, verdicts)
        }
        for preset in BuildPreset.allCases {
            guard let first = orders[preset]!.first else { continue }
            orders[preset]!.otherTops = BuildPreset.allCases.compactMap { other in
                let top = orders[other]!
                guard other != preset, top.mode != .ivRank, !top.tops.contains(first.copy.ivs), let its = top.tops.first else { return nil }
                return .init(preset: other, ivs: its)
            }
        }
        (self.spreads, self.orders, self.diveUse) = (spreads, orders, diveUse)
    }

    /// Nil if the level is not known, if it should evolve first, or if the app lacks the prices.
    private static func cost(_ copy: DiveCopy, _ built: LeveledStats, _ state: CopyState, _ species: Species) -> PowerUpCost? {
        guard let level = copy.level, !state.shouldEvolveFirst else { return nil }
        let from = min(level, PowerUpCost.maxLevel), to = min(built.level, PowerUpCost.maxLevel)
        guard from == to || PowerUpCost.isKnown(for: species.id) else { return nil }
        return PowerUpCost(from: from, to: to, kind: species.isShadow ? .shadow : .normal, isLucky: state.isLucky)
    }
}

extension DiveRecord {
    init(_ outcomes: some Sequence<DiveOutcome>) {
        var (wins, ties, losses) = (0, 0, 0)
        for outcome in outcomes {
            switch outcome {
            case .win: wins += 1
            case .tie: ties += 1
            case .loss: losses += 1
            }
        }
        self.init(wins: wins, ties: ties, losses: losses)
    }
}

extension CopyVerdict {
    /// For builds and matchups. Without a CP, or with one that no level has, its level is unknown.
    public var diveCopy: DiveCopy {
        // One that the game scales down is at the level that it plays at.
        DiveCopy(id: id.uuidString, ivs: ivs, level: scaledFrom != nil ? stats?.level : build != .unknownLevel && !copy.pokemon.hasNoCP ? copy.pokemon.level : nil)
    }
}
