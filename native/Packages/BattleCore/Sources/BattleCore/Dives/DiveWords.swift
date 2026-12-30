import Foundation

// Fixed phrases for matchups. Own side first, as in the site's notation.

extension DiveShields {
    /// "1 shield each", "you have 2 shields, they have none"
    public var words: String {
        func count(_ n: Int) -> String { n == 0 ? "none" : "\(n)" }
        if own == opponent { return own == 0 ? "no shields" : "\(own) \(own == 1 ? "shield" : "shields") each" }
        return own == 0 ? "you have no shield, they have \(opponent)" : "you have \(own) \(own == 1 ? "shield" : "shields"), they have \(count(opponent))"
    }
}

extension DiveDifference {
    public var isGain: Bool { from < to }

    /// What the second copy does, with the first one's result: a tie is never called a loss.
    public var sentence: String {
        switch (from, to) {
        case (.loss, .win): "Wins instead of losing"
        case (.loss, .tie): "Ties instead of losing"
        case (.tie, .win): "Wins instead of a tie"
        case (.win, .tie): "Drops to a tie instead of winning"
        case (.win, .loss): "Loses instead of winning"
        case (.tie, .loss): "Loses instead of a tie"
        case (.win, .win), (.tie, .tie), (.loss, .loss): "No difference"
        }
    }

    /// Whether the result rests on one assumption about the opponent.
    public var robustness: String {
        if bySetting.count < 2 { return "simulated under one setting only" }
        return holdsInEverySetting ? "holds across opponent IVs and baiting" : "depends on their IVs or baiting"
    }
}

/// The matchups against one opponent that end differently.
public struct OpponentDifferences: Hashable, Sendable, Identifiable {
    public let opponent: String
    public let changes: [DiveDifference]
    public var id: String { opponent }

    /// Opponents with a difference that holds in every setting first, then by name. `preset` leaves out the
    /// shield scenarios that it does not count.
    public static func groups(_ differences: DiveDifferences, preset: BuildPreset) -> [OpponentDifferences] {
        let counted = differences.changes.filter { preset.counts($0.matchup.shields) }
        let groups = Dictionary(grouping: counted, by: \.matchup.opponent).map { OpponentDifferences(opponent: $0, changes: $1) }
        func isFirm(_ group: OpponentDifferences) -> Bool { group.changes.contains { $0.bySetting.count > 1 && $0.holdsInEverySetting } }
        return groups.sorted { a, b in isFirm(a) != isFirm(b) ? isFirm(a) : a.opponent < b.opponent }
    }
}

extension DiveCopyResult {
    /// As `record(in:)`, counting only the shield scenarios of the preset.
    public func record(in setting: DiveSetting = .standard, preset: BuildPreset) -> DiveRecord? {
        guard let outcomes = counted(setting, preset) else { return nil }
        func count(_ wanted: DiveOutcome) -> Int { outcomes.count { $0 == wanted } }
        return DiveRecord(wins: count(.win), ties: count(.tie), losses: count(.loss))
    }
}

extension DivePlay {
    public var label: String { self == .pvpoke ? "PvPoke" : self == .pogodives ? "PoGoDives" : rawValue }
}
