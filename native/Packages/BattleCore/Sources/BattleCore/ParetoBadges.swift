public enum ParetoBadge: String, Sendable {
    /// No spread at all beats this one on all three stats.
    case crown
    /// Not a crown, but no other hit beats it, and at least one hit in the group is beaten.
    case trophy
}

extension StatTriple {
    /// At least as good on every stat, and not identical.
    func dominates(_ other: StatTriple) -> Bool {
        self != other && attack >= other.attack && defense >= other.defense && stamina >= other.stamina
    }
}

/// One optional badge per hit, in order. Without a universe there are no crowns.
///
/// Take both arguments from `IVMath.comparisonStats` / `allStats`. Unrounded Aegislash (Blade) hits
/// would escape domination by the rounded universe and earn false crowns.
public func paretoBadges(hits: [StatTriple], universe: [StatTriple]?) -> [ParetoBadge?] {
    let undominated = hits.map { hit in !hits.contains { $0.dominates(hit) } }
    let someDominated = undominated.contains(false)
    return zip(hits, undominated).map { hit, isUndominated in
        if let universe, !universe.contains(where: { $0.dominates(hit) }) { return .crown }
        return isUndominated && someDominated ? .trophy : nil
    }
}
