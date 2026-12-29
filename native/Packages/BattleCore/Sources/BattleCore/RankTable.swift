/// Stat-product ranks of every IV spread for one species under one cap.
///
/// Ranks are 1...N with no ties: highest unfloored product first, then highest IV sum, then lowest
/// attack, defense and stamina IVs in that order. The last rule is implicit in the Python (its sort is
/// stable) and decides hundreds of spreads for some species.
public struct RankTable: Sendable {
    /// Indexed like `IVs.all`.
    private let ranks: [Int?]

    public init(species: SpeciesID, _ base: BaseStats, maxLevel: Double, maxCP: Int, shadow: Bool,
                shadowDefense: ShadowDefense = .game) {
        let entries = IVs.all.compactMap { ivs in
            IVMath.comparisonStats(species: species, base, ivs, maxLevel: maxLevel, maxCP: maxCP, shadow: shadow,
                                   shadowDefense: shadowDefense)
                .map { (product: $0.stats.product, sum: ivs.sum, index: ivs.index) }
        }
        let sorted = entries.sorted {
            if $0.product != $1.product { return $0.product > $1.product }
            if $0.sum != $1.sum { return $0.sum > $1.sum }
            return $0.index < $1.index
        }
        var ranks = [Int?](repeating: nil, count: IVs.all.count)
        for (position, entry) in sorted.enumerated() { ranks[entry.index] = position + 1 }
        self.ranks = ranks
    }

    /// Nil if the spread is over the cap even at level 1.
    public func rank(of ivs: IVs) -> Int? { ranks[ivs.index] }
}
