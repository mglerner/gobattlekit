/// The answer about one Pokemon that the user is holding, whether it is in the box or not.
public struct CopyCheck: Sendable, Identifiable {
    /// Of the species it would be built as, with the user's other copies and this one.
    public let verdict: SpeciesVerdict
    /// This one.
    public let copy: CopyVerdict
    /// Nil if there is no other copy, or if this one was not checked.
    public let comparison: String?
    /// What it is now, and the highest CP at which it still fits the league once it has evolved. Nil if it does
    /// not have to evolve, or if no CP is too much.
    public let limit: EvolutionLimit?

    public var id: SpeciesID { verdict.id }

    public struct EvolutionLimit: Hashable, Sendable {
        let current, final: String
        public let cp: Int
        /// "Fits as Azumarill if this Marill's CP is 512 or less."
        public var text: String { "Fits as \(final) if this \(current)'s CP is \(cp) or less." }
    }
}

extension VerdictEngine {
    /// One for each species that the Pokemon would be built as: several if it evolves into several with targets.
    /// Empty if the gamemaster does not know it.
    /// - Parameter others: The user's copies, without this one if it is one of them.
    public func check(_ pokemon: OwnedPokemon, among others: [OwnedCopy]) -> [CopyCheck] {
        let new = OwnedCopy(updatedAt: .distantPast, pokemon: pokemon)
        return builds(of: pokemon).compactMap { id in
            // As in `box`: a pre-evolution that is checked as itself is not a copy of what it evolves into.
            let copies = copies(of: id, in: others).filter { builds(of: $0.pokemon).contains(id) }
            guard let verdict = verdict(for: id, copies: copies + [new]),
                  let copy = verdict.copies.first(where: { $0.id == new.id }) else { return nil }
            return CopyCheck(verdict: verdict, copy: copy,
                             comparison: Self.comparison(of: copy, with: verdict.copies.filter { $0.id != new.id }),
                             limit: limit(of: pokemon, as: verdict.species))
        }
    }

    /// - Parameter others: Best first.
    static func comparison(of copy: CopyVerdict, with others: [CopyVerdict]) -> String? {
        guard let rank = copy.rank, !others.isEmpty else { return nil }
        if let same = others.first(where: { $0.ivs == copy.ivs && $0.evolvesFrom == copy.evolvesFrom }) {
            return "You already have one with these IVs" + (same.id == others[0].id ? ", and it is your best copy." : ".")
        }
        guard let best = others.first, let bestRank = best.rank else {
            return "Your other copies could not be checked, so there is nothing to compare with."
        }
        let mine = copy.reached.map(\.target), its = best.reached.map(\.target)
        let onlyMine = mine.filter { !its.contains($0) }, onlyIts = its.filter { !mine.contains($0) }
        let name = "your best copy, \(best.ivText)"
        // What was assumed about either of the two.
        let doubt = [copy.mayBePastCap ? "this one" : nil, best.mayBePastCap ? "that one" : nil].compactMap(\.self)
        let condition = doubt.isEmpty ? "" : ", if \(doubt.joined(separator: " and ")) \(doubt.count == 1 ? "is" : "are") not already past the cap"
        func names(_ targets: [CheckedTarget]) -> String { CopyVerdict.list(targets.map(\.name)) }
        switch (onlyMine.isEmpty, onlyIts.isEmpty) {
        case (false, true): return "Better than \(name): also meets \(names(onlyMine))\(condition)."
        case (true, false): return "Worse than \(name), which also meets \(names(onlyIts))\(condition)."
        case (false, false): return "Not better or worse than \(name): only this one meets \(names(onlyMine)), only that one \(names(onlyIts))\(condition)."
        case (true, true):
            let same = mine.isEmpty ? "neither meets a target" : "both meet the same targets"
            return "\(rank < bestRank ? "Better" : "Worse") than \(name), by rank only (\(rank) against \(bestRank)): \(same)\(condition)."
        }
    }

    private func limit(of pokemon: OwnedPokemon, as final: Species) -> CopyCheck.EvolutionLimit? {
        guard let id = checker.species.id(named: pokemon.species), id != final.id, let current = checker.species[id],
              let level = checker.stats(of: final.id, pokemon.ivs)?.level, level < checker.maxLevel,
              let index = CPMultiplier.index(of: level) else { return nil }
        func cp(_ index: Int) -> Int { IVMath.cp(current.base, pokemon.ivs, at: CPMultiplier.table[index]) }
        // At the lowest levels the next level can show the same CP, and that one does not fit.
        let tooMuch = cp(index + 1)
        guard let fitting = (0...index).last(where: { cp($0) < tooMuch }) else { return nil }
        return .init(current: current.name, final: final.name, cp: cp(fitting))
    }
}

extension IVMath {
    /// The CPs closest to one that no level shows. Nil where there is none on that side.
    public static func neighbors(ofCP cp: Int, _ base: BaseStats, _ ivs: IVs) -> (below: Int?, above: Int?) {
        let all = CPMultiplier.table.map { Self.cp(base, ivs, at: $0) }
        return (all.last { $0 < cp }, all.first { $0 > cp })
    }
}
