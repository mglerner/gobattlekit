/// What the end of a round says beyond its score. All of it is true of the data as they were before the round and are after it.
public struct RoundReport: Sendable {
    /// Of the round's league. They differ only in the Pokemon that were asked about.
    public let before, after: WallState
    /// "3 new on your wall. You can count 14 of the top 100." After a drill that asks no counts only if a tile is new.
    public let wallText: String?
    /// What to do next about them, while nothing is known yet.
    public let wallDetail: String?
    /// "Best yet: 14 in a row", "First 10 of 10 in Great League". Most rounds have none.
    public let records: [String]

    /// - Parameters:
    ///   - before: As it was when the round began.
    ///   - after: With the whole round recorded.
    public init(_ round: Round, in league: League, before: UserData, after: UserData, rankings: Rankings, moves: Moves) {
        func wall(_ data: UserData) -> WallState { WallState(rankings: rankings, mastery: data.mastery ?? Mastery(), met: data.metSpecies, moves: moves) }
        (self.before, self.after) = (wall(before), wall(after))
        let isAboutCounts = round.kind == .team || round.kind == .drill(.counts)
        wallText = isAboutCounts || self.after.newCount(since: self.before) > 0 ? self.after.roundText(since: self.before) : nil
        wallDetail = wallText != nil && self.after.isUnlit ? WallState.nextStep : nil
        records = [
            (before.mastery ?? Mastery()).longestRunText(round.longestStreak),
            after.flawlessLeagues.contains(league) && !before.flawlessLeagues.contains(league) ? "First \(Round.length) of \(Round.length) in \(league.label) League" : nil,
        ].compactMap(\.self)
    }
}
