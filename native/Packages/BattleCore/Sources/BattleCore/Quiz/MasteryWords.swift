// The words about what the user knows.

extension WallState {
    /// Under the wall.
    public static let knownGloss = "Known: right on two different days, not missed since."
    /// Beside the button for a rematch.
    public static let rematchNote = "A rematch does not count toward known today."

    /// Whether nothing was asked yet about any of them.
    public var isUnlit: Bool { tiles.allSatisfy { $0.standing == .notMet } }
    /// Instead of a count, while that would be all zeros.
    public static let invitation = "Light up the wall"
    public static let invitationDetail = "Each Pokemon you meet fills its tile halfway. Know its counts, and it fills up."
    /// Leads to the whole wall: "All 100"
    public var allText: String { "All \(tiles.count)" }

    /// "14 known, 20 met, 66 not met", for reading aloud.
    public var tallyText: String {
        Standing.allCases.reversed().map { standing in "\(count(standing)) \(standing.text.lowercased())" }.joined(separator: ", ")
    }

    public func count(_ standing: Standing) -> Int { tiles.count { $0.standing == standing } }

    /// A tile read aloud: "Number 3, Quagsire. Water and Ground. Known."
    public func spoken(_ index: Int) -> String {
        let tile = tiles[index]
        return "Number \(index + 1), \(tile.species.name). \(tile.species.types.map(\.name).joined(separator: " and ")). \(tile.standing.text)."
    }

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
