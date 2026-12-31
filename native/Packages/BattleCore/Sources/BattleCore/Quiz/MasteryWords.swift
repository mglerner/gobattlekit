import Foundation

// The words about what the user knows.

extension WallState {
    /// Under the wall.
    public static let knownGloss = "Known: right on two different days, not missed since."
    /// Beside the button for a rematch.
    public static let rematchNote = "In a rematch, only misses count."

    /// Whether none is known yet.
    public var isUnlit: Bool { knownCount == 0 }
    /// Over the wall. Never that the user can count none: a count from the first one on.
    public var title: String { isUnlit ? Self.invitation : countText }
    public static let invitation = "Light up the wall"
    public static let invitationDetail = "Meet one for its corner, know its counts for the rest."
    /// Beside the dot of what is asked again today.
    public static let dueText = "Due"
    public var dueCount: Int { tiles.count(where: \.isDue) }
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
        return "Number \(index + 1), \(tile.species.name). \(tile.species.types.map(\.name).joined(separator: " and ")). \(tile.standing.text)." + (tile.isDue ? " \(Self.dueText) today." : "")
    }

    /// "You can count 14 of the top 100." Before the first, how many were met.
    public var countText: String {
        let top = "the top \(tiles.count)"
        return switch knownCount {
        case 0: "You have met \(tiles.count { $0.standing != .notMet }) of \(top)."
        case tiles.count: "You can count all of \(top)."
        default: "You can count \(knownCount) of \(top)."
        }
    }

    /// What a round added: "3 new tiles.", "1 tile filled, 2 new. You can count 14 of the top 100." Nil if nothing was ever met.
    public func roundText(since before: WallState) -> String? {
        guard tiles.contains(where: { $0.standing != .notMet }) else { return nil }
        let new = newCount(since: before), filled = filledCount(since: before)
        func number(_ count: Int) -> String { count == 1 ? "1 tile" : "\(count) tiles" }
        let gained: String? = switch (filled, new) {
        case (0, 0): nil
        case (0, _): "\(new) new \(new == 1 ? "tile" : "tiles")."
        case (_, 0): "\(number(filled)) filled."
        default: "\(number(filled)) filled, \(new) new."
        }
        return isUnlit && gained != nil ? gained : [gained, countText].compactMap(\.self).joined(separator: " ")
    }

    /// Under it, while no tile is full.
    public static let nextStep = "Get their counts right on two days to fill them."

    /// "8 of 10"
    public func countText(in section: Section) -> String { "\(knownCount(in: section)) of \(section.places.count)" }
}

extension WallState.Section {
    /// "Top 10", "11 to 25"
    public var title: String { places.lowerBound == 0 ? "Top \(places.count)" : "\(places.lowerBound + 1) to \(places.upperBound)" }
}

/// The name of a Pokemon with its form apart, for two lines: "Politoed" and "Shadow", "Ninetales" and "Alolan Shadow".
public struct SplitName: Hashable, Sendable {
    public let name: String
    public let form: String?

    public init(_ full: String) {
        let shadow = "Shadow ", isShadow = full.hasPrefix(shadow), rest = isShadow ? String(full.dropFirst(shadow.count)) : full
        let forms = rest.matches(of: /\(([^)]+)\)/).map { String($0.1) } + (isShadow ? ["Shadow"] : [])
        name = rest.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
        form = forms.isEmpty ? nil : forms.joined(separator: " ")
    }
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
