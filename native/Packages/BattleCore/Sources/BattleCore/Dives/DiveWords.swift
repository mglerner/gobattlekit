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

/// Matchups that end better, or worse, and rest on the same assumptions.
public struct ChangeGroup: Hashable, Sendable, Identifiable {
    /// The shield scenarios against one opponent that change in the same way.
    public struct Row: Hashable, Sendable, Identifiable {
        public let opponent: String
        /// "Wins instead of losing"
        public let sentence: String
        public let shields: [DiveShields]
        public var id: String { opponent + sentence }
        /// "1v0, 2v1"
        public var notation: String { shields.map(\.label).joined(separator: ", ") }
        /// For VoiceOver.
        public var spoken: String { "\(opponent). \(sentence): \(shields.map(\.words).joined(separator: "; "))." }
    }

    public let isGain: Bool
    public let robustness: String
    public let rows: [Row]
    public var id: String { "\(isGain) \(robustness)" }

    public init(isGain: Bool, robustness: String, rows: [Row]) { (self.isGain, self.robustness, self.rows) = (isGain, robustness, rows) }

    /// Better before worse, and in each those that hold in every setting first. `preset` leaves out the shield
    /// scenarios that it does not count.
    public static func groups(_ differences: DiveDifferences, preset: BuildPreset) -> [ChangeGroup] {
        let counted = differences.changes.filter { preset.counts($0.matchup.shields) }
        func isFirm(_ change: DiveDifference) -> Bool { change.bySetting.count > 1 && change.holdsInEverySetting }
        return [true, false].flatMap { isGain in
            [true, false].flatMap { firm in
                let changes = counted.filter { $0.isGain == isGain && isFirm($0) == firm }
                return Dictionary(grouping: changes, by: \.robustness).sorted { $0.key < $1.key }.map { robustness, changes in
                    let rows = Dictionary(grouping: changes) { [$0.matchup.opponent, $0.sentence] }.map { key, changes in
                        Row(opponent: key[0], sentence: key[1],
                            shields: changes.map(\.matchup.shields).sorted { ($0.own, $0.opponent) < ($1.own, $1.opponent) })
                    }
                    return ChangeGroup(isGain: isGain, robustness: robustness, rows: rows.sorted { ($0.opponent, $0.sentence) < ($1.opponent, $1.sentence) })
                }
            }
        }
    }

    /// What "1v0" means.
    public static let key = "1v0 means that you have 1 shield and they have none."
}

/// Everything that gets better, or worse, against one opponent.
public struct OpponentChange: Hashable, Sendable, Identifiable {
    public struct Line: Hashable, Sendable {
        /// "1v0, 2v1"
        public let notation: String
        /// "Wins instead of losing"
        public let sentence: String
        public let robustness: String
        let spoken: String
    }

    public let opponent: String
    public let isGain: Bool
    public let lines: [Line]
    /// How many matchups.
    public let count: Int
    public var id: String { "\(isGain) \(opponent)" }
    /// For VoiceOver.
    public var spoken: String { "\(opponent). " + lines.map(\.spoken).joined(separator: " ") }

    /// Better before worse, each in the order of `groups`: what holds in every setting first.
    public static func all(_ groups: [ChangeGroup]) -> [OpponentChange] {
        [true, false].flatMap { isGain in
            var order: [String] = [], lines: [String: [Line]] = [:], counts: [String: Int] = [:]
            for group in groups where group.isGain == isGain {
                for row in group.rows {
                    if lines[row.opponent] == nil { order.append(row.opponent) }
                    let robustness = group.robustness.prefix(1).uppercased() + group.robustness.dropFirst()
                    lines[row.opponent, default: []].append(Line(
                        notation: row.notation, sentence: row.sentence, robustness: robustness,
                        spoken: "\(row.sentence): \(row.shields.map(\.words).joined(separator: "; ")). \(robustness)."))
                    counts[row.opponent, default: 0] += row.shields.count
                }
            }
            return order.map { OpponentChange(opponent: $0, isGain: isGain, lines: lines[$0]!, count: counts[$0]!) }
        }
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
