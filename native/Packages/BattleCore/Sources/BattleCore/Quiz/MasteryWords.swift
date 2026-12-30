// The words about what the user knows.

extension WallState {
    /// Under the wall.
    public static let knownGloss = "Known: right on two different days, not missed since."
    /// Beside the button for a rematch.
    public static let rematchNote = "Does not count toward known today."

    /// "You can count 14 of the top 100."
    public var countText: String {
        let top = "the top \(tiles.count)"
        return switch knownCount {
        case 0: "You can count none of \(top) yet."
        case tiles.count: "You can count all of \(top)."
        default: "You can count \(knownCount) of \(top)."
        }
    }

    /// "3 new. You can count 14 of the top 100." Without the first part if none is new.
    public func roundText(new: Int) -> String { (new > 0 ? "\(new) new. " : "") + countText }
}

extension WallState.Standing {
    /// For reading a tile aloud.
    public var text: String {
        switch self {
        case .notMet: "Not met"
        case .met: "Met"
        case .known: "Known"
        }
    }
}
