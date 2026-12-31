/// What the end of a round says beyond its score. All of it is true of the data as they were before the round and are after it.
public struct RoundReport: Sendable {
    /// Of the round's league. They differ only in the Pokemon whose counts were asked.
    public let before, after: WallState
    /// "3 new. You can count 14 of the top 100." Nil after a drill that asks no counts.
    public let wallText: String?
    /// "Longest run yet: 14", "First 10 of 10 in Great League". Most rounds have none.
    public let records: [String]

    /// - Parameters:
    ///   - before: As it was when the round began.
    ///   - after: With the whole round recorded.
    public init(_ round: Round, in league: League, before: UserData, after: UserData, rankings: Rankings, moves: Moves) {
        func wall(_ data: UserData) -> WallState { WallState(rankings: rankings, mastery: data.mastery ?? Mastery(), moves: moves) }
        (self.before, self.after) = (wall(before), wall(after))
        let asked = round.slots.filter { $0.outcome != nil }.compactMap(\.question.opponent?.id)
        let isAboutCounts = round.kind == .team || round.kind == .drill(.counts)
        wallText = isAboutCounts ? self.after.roundText(new: self.after.newCount(of: asked, since: self.before)) : nil
        records = [
            (before.mastery ?? Mastery()).longestRunText(round.longestStreak),
            after.flawlessLeagues.contains(league) && !before.flawlessLeagues.contains(league) ? "First \(Round.length) of \(Round.length) in \(league.label) League" : nil,
        ].compactMap(\.self)
    }
}
