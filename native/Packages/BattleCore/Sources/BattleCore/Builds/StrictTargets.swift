/// How many of all IV spreads are good enough, such as 3 of 4096.
public struct Reachability: Hashable, Sendable {
    public let qualifying: Int
    public var total: Int { IVs.all.count }
}

extension BuildRegion {
    public var reachability: Reachability { Reachability(qualifying: spreads.count) }
}

/// Why a spread does not meet a target. The numbers are not rounded: a small gap must not be shown as 0.
public enum TargetMiss: Hashable, Sendable {
    case attack(needs: Double, has: Double)
    case defense(needs: Double, has: Double)
    case stamina(needs: Double, has: Double)
    /// `has` is nil if the spread has no rank.
    case rank(needs: Int, has: Int?)
    /// The target lists the spreads it accepts.
    case notListed
    /// The copy is already above the level it would be built to.
    case tooHigh
}

/// A strict target: floors that very few spreads may reach. Kept apart from `Build`, which is what is reachable.
public struct StrictTarget: Hashable, Sendable {
    public let name: String
    public let target: Target
    public let reachability: Reachability
}

/// A copy against one strict target.
public struct StrictTargetVerdict: Hashable, Sendable {
    public let strictTarget: StrictTarget
    /// `TargetChecker`'s answer and nothing else. No build makes this true.
    public let meetsStrictTarget: Bool
    /// Empty if and only if the copy meets the target.
    public let misses: [TargetMiss]
}

/// One species' strict targets in one league, with the spreads that meet each.
///
/// Takes some milliseconds to make, so keep it.
public struct StrictTargets: Sendable {
    public let targets: [StrictTarget]
    private let species: Species
    private let checker: TargetChecker
    private let qualifying: [Set<IVs>]
    /// Nil unless a target asks for a rank.
    private let ranks: RankTable?

    /// Nil if the checker's gamemaster lacks the species. Targets that cannot be read are left out.
    public init?(_ items: [TargetSet.Item], for id: SpeciesID, checker: TargetChecker) {
        guard let species = checker.species[id] else { return nil }
        self.species = species
        self.checker = checker
        let readable = items.compactMap { item in item.target.map { (name: item.name, target: $0) } }
        qualifying = readable.map { Set(checker.qualifying(anyOf: [$0.target], for: id)) }
        targets = zip(readable, qualifying).map {
            StrictTarget(name: $0.name, target: $0.target, reachability: Reachability(qualifying: $1.count))
        }
        ranks = readable.contains { $0.target.onlyTop != nil }
            ? RankTable(species: id, species.base, maxLevel: checker.maxLevel, maxCP: checker.league.maxCP,
                        shadow: species.isShadow, shadowDefense: checker.shadowDefense)
            : nil
    }

    /// `isTooHigh` if the copy can no longer be built as these IVs would be.
    public func verdicts(for ivs: IVs, isTooHigh: Bool = false) -> [StrictTargetVerdict] {
        zip(targets, qualifying).map { target, qualifying in
            if isTooHigh { return .init(strictTarget: target, meetsStrictTarget: false, misses: [.tooHigh]) }
            let meets = qualifying.contains(ivs)
            return .init(strictTarget: target, meetsStrictTarget: meets,
                         misses: meets ? [] : misses(of: target.target, ivs))
        }
    }

    private func misses(of target: Target, _ ivs: IVs) -> [TargetMiss] {
        // With the arguments that `TargetChecker` uses.
        guard let stats = IVMath.stats(species.base, ivs, maxLevel: checker.maxLevel, maxCP: checker.league.maxCP,
                                       shadow: species.isShadow, shadowDefense: checker.shadowDefense)?.stats
        else { return [.tooHigh] }
        var misses: [TargetMiss] = []
        let stamina = Double(stats.stamina)
        if !(stats.attack >= target.attack) { misses.append(.attack(needs: target.attack, has: stats.attack)) }
        if !(stats.defense >= target.defense) { misses.append(.defense(needs: target.defense, has: stats.defense)) }
        if !(stamina >= target.stamina) { misses.append(.stamina(needs: target.stamina, has: stamina)) }
        if let allowed = target.ivs, !allowed.contains(ivs) { misses.append(.notListed) }
        if let top = target.onlyTop {
            let rank = ranks?.rank(of: ivs)
            if rank == nil || rank! > top { misses.append(.rank(needs: top, has: rank)) }
        }
        return misses
    }
}
