/// One of the player's Pokemon, to look up in a dive of its species or of what it evolves into.
public struct DiveCopy: Hashable, Sendable {
    /// The caller's own id: two copies can have the same IVs.
    public let id: String
    public let ivs: IVs
    /// Its level now. Nil if unknown.
    public let level: Double?

    public init(id: String, ivs: IVs, level: Double? = nil) {
        self.id = id
        self.ivs = ivs
        self.level = level.flatMap { $0.isFinite ? $0 : nil }  // `OwnedPokemon.level` may be NaN
    }
}

/// One battle setup: an opponent and the shields on each side.
public struct DiveMatchup: Hashable, Sendable {
    /// `DiveOpponent.name`.
    public let opponent: String
    public let shields: DiveShields

    public init(opponent: String, shields: DiveShields) {
        self.opponent = opponent
        self.shields = shields
    }
}

public struct DiveRecord: Hashable, Sendable {
    public let wins, ties, losses: Int
    public var total: Int { wins + ties + losses }
}

/// Reasons not to set two results side by side.
public enum DiveMismatch: Error, Hashable, Sendable {
    /// They are from different leagues, cups, bakes or plays.
    case differentDives
    /// The opponent has other moves or IVs in the other dive.
    case differentOpponent(String)
    case noResults(copyID: String)
    case missingSetting(DiveSetting)
}

/// How one copy does in a dive, under one play. It keeps none of the dive's other spreads, so it is small.
public struct DiveCopyResult: Sendable {
    /// What the copy needs before the results describe it.
    public enum Readiness: Hashable, Sendable {
        case ready
        case powerUp(from: Double, to: Double)
        case unknownLevel(target: Double)
        /// Above the level the dive built it to, so over the CP cap or, for a best buddy in a standard file,
        /// over the level cap. There are no results.
        case tooHigh(level: Double, target: Double)
        /// The dive had an IV floor. There are no results.
        case notInDive
    }

    public let copy: DiveCopy
    public let readiness: Readiness
    /// The copy as the dive built it. Nil if the dive does not have it.
    public let spread: DiveSpread?
    /// The settings there are results for.
    public let settings: [DiveSetting]

    fileprivate struct Dive: Equatable, Sendable {
        let league: League
        let cup: String?
        let stamps: DiveStamps
        let play: DivePlay
    }
    fileprivate let dive: Dive
    fileprivate let opponents: [DiveOpponent]
    fileprivate let shields: [DiveShields]
    /// Laid out like `DiveCore.outcomes(of:play:setting:)`. Empty if there are no results.
    fileprivate let outcomes: [DiveSetting: [DiveOutcome]]

    public init(_ copy: DiveCopy, in core: DiveCore, play: DivePlay) {
        self.copy = copy
        spread = core.spread(copy.ivs)
        dive = Dive(league: core.league, cup: core.cup, stamps: core.stamps, play: play)
        opponents = core.opponents
        shields = core.shields
        switch (spread?.level, copy.level) {
        case (nil, _): readiness = .notInDive
        case (let target?, nil): readiness = .unknownLevel(target: target)
        case (let target?, let level?) where level > target: readiness = .tooHigh(level: level, target: target)
        case (let target?, let level?) where level < target: readiness = .powerUp(from: level, to: target)
        default: readiness = .ready
        }

        switch readiness {
        case .tooHigh, .notInDive: settings = []
        case .ready, .powerUp, .unknownLevel: settings = core.settings(for: play)
        }
        outcomes = Dictionary(uniqueKeysWithValues: settings.map {
            ($0, core.outcomes(of: copy.ivs, play: play, setting: $0)!)
        })
    }

    /// Nil if there are no results for this setting.
    public func outcome(_ matchup: DiveMatchup, in setting: DiveSetting) -> DiveOutcome? {
        guard let opponent = opponents.firstIndex(where: { $0.name == matchup.opponent }),
              let shields = shields.firstIndex(of: matchup.shields)
        else { return nil }
        return outcomes[setting]?[opponent * self.shields.count + shields]
    }

    /// Over every opponent and shield scenario. Nil if there are no results for this setting.
    public func record(in setting: DiveSetting) -> DiveRecord? {
        outcomes[setting].map { outcomes in
            func count(_ wanted: DiveOutcome) -> Int { outcomes.count { $0 == wanted } }
            return DiveRecord(wins: count(.win), ties: count(.tie), losses: count(.loss))
        }
    }

    /// The outcomes in the shield scenarios that the preset counts. Nil if there are no results.
    func counted(_ setting: DiveSetting, _ preset: BuildPreset) -> [DiveOutcome]? {
        outcomes[setting].map { outcomes in
            outcomes.enumerated().filter { preset.counts(shields[$0.offset % shields.count]) }.map(\.element)
        }
    }

    /// Every matchup that ends differently for `other`, by opponent name and then shields.
    ///
    /// The two can be from different files, such as a standard and a best buddy one, if those are from the
    /// same bake, league, cup and play. Opponents that only one file has are listed apart.
    public func differences(to other: DiveCopyResult,
                            in setting: DiveSetting = .standard) throws(DiveMismatch) -> DiveDifferences {
        guard dive == other.dive else { throw .differentDives }
        for result in [self, other] where result.outcomes.isEmpty { throw .noResults(copyID: result.copy.id) }
        guard let mine = outcomes[setting], let theirs = other.outcomes[setting] else {
            throw .missingSetting(setting)
        }
        let shared = settings.filter(other.settings.contains)
        let positions = Dictionary(uniqueKeysWithValues: other.opponents.enumerated().map { ($1.name, $0) })
        let otherShields = Dictionary(uniqueKeysWithValues: other.shields.enumerated().map { ($1, $0) })
        var changes: [DiveDifference] = []
        for (o, opponent) in opponents.enumerated() {
            guard let otherOpponent = positions[opponent.name] else { continue }
            guard other.opponents[otherOpponent] == opponent else { throw .differentOpponent(opponent.name) }
            for (s, shields) in shields.enumerated() {
                guard let otherScenario = otherShields[shields] else { continue }
                let cell = o * self.shields.count + s
                let otherCell = otherOpponent * other.shields.count + otherScenario
                guard mine[cell] != theirs[otherCell] else { continue }
                changes.append(DiveDifference(
                    matchup: DiveMatchup(opponent: opponent.name, shields: shields),
                    from: mine[cell], to: theirs[otherCell],
                    bySetting: shared.map {
                        .init(setting: $0, from: outcomes[$0]![cell], to: other.outcomes[$0]![otherCell])
                    }))
            }
        }
        return DiveDifferences(
            changes: changes.sorted { $0.matchup.sortKey < $1.matchup.sortKey },
            notCompared: Set(opponents.map(\.name)).symmetricDifference(positions.keys).sorted())
    }
}

extension DiveMatchup {
    fileprivate var sortKey: (String, Int, Int) { (opponent, shields.own, shields.opponent) }
}

public struct DiveDifferences: Hashable, Sendable {
    public let changes: [DiveDifference]
    /// Opponents that only one of the two dives has. Unknown, which is not a loss.
    public let notCompared: [String]
}

/// A matchup that ends differently for two copies.
///
/// A win that becomes a tie is not a loss: `from` and `to` keep the three outcomes apart.
public struct DiveDifference: Hashable, Sendable, Identifiable {
    public struct Outcomes: Hashable, Sendable {
        public let setting: DiveSetting
        public let from: DiveOutcome
        public let to: DiveOutcome
    }

    public let matchup: DiveMatchup
    public let from: DiveOutcome
    public let to: DiveOutcome
    /// The same matchup under every setting that both copies have, including the one asked for.
    public let bySetting: [Outcomes]

    /// Unique within one `DiveDifferences`, and the same on every run and after every new bake.
    public var id: DiveMatchup { matchup }

    /// Whether the same copy does better under every setting, though not always by as much. Says little if
    /// `bySetting` has only one.
    public var holdsInEverySetting: Bool {
        bySetting.allSatisfy { from < to ? $0.from < $0.to : $0.from > $0.to }
    }
}

/// Several of the player's copies of one species, against each other and against the rank 1 spread.
///
/// It gives facts, in the order the copies were given, and does not say which copy is best.
public struct DiveComparison: Sendable {
    public static let maxCopies = 6

    /// Which two copies, by position in `copies`.
    public struct Pair: Sendable {
        public let first, second: Int
        public let differences: DiveDifferences
    }

    public let copies: [DiveCopyResult]
    /// The spread with the highest stat product, at its full level. Nil if an IV floor left it out.
    public let rankOne: DiveCopyResult?

    /// Nil for more than `maxCopies`, repeated ids, or a play that the dive lacks. `play` is normally
    /// `DiveCore.defaultPlay`.
    public init?(_ copies: [DiveCopy], in core: DiveCore, play: DivePlay) {
        guard copies.count <= Self.maxCopies, Set(copies.map(\.id)).count == copies.count,
              core.plays.contains(play)
        else { return nil }
        self.copies = copies.map { DiveCopyResult($0, in: core, play: play) }
        rankOne = core.rankOne.map {
            DiveCopyResult(DiveCopy(id: "rank 1", ivs: $0, level: core.spread($0)?.level), in: core, play: play)
        }
    }

    /// Every pair of copies that both have results, from the earlier copy to the later.
    public func pairs(in setting: DiveSetting = .standard) -> [Pair] {
        copies.indices.flatMap { first in
            copies.indices.dropFirst(first + 1).compactMap { second in
                (try? copies[first].differences(to: copies[second], in: setting))
                    .map { Pair(first: first, second: second, differences: $0) }
            }
        }
    }

    /// For each copy, what changes from the rank 1 spread to it. Nil for a copy without results.
    public func differencesFromRankOne(in setting: DiveSetting = .standard) -> [DiveDifferences?] {
        copies.map { try? rankOne?.differences(to: $0, in: setting) }
    }
}
