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
        public var text: String { "Fits as \(final) if this \(current)'s CP is \(cp) or less." + (isForm ? " Whether the game scales a higher one down is not known." : "") }
        /// `final` is a Mega or Primal form.
        let isForm: Bool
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
        /// To find it in the game.
        func atCP(_ other: CopyVerdict) -> String { other.nowShort == nil ? "" : " at \(other.copy.pokemon.cpText)" }
        if let same = others.first(where: { $0.ivs == copy.ivs && $0.evolvesFrom == copy.evolvesFrom }) {
            let isFirst = same.id == others[0].id && !same.reached.isEmpty
            return "You already have one with these IVs" + (atCP(same).isEmpty ? "" : "," + atCP(same)) + (isFirst ? ", and none of your copies meets more targets." : ".")
        }
        guard let best = others.first, let bestRank = best.rank else {
            return "Your other copies could not be checked, so there is nothing to compare with."
        }
        let mine = copy.reached.map(\.target), its = best.reached.map(\.target)
        let onlyMine = mine.filter { !its.contains($0) }, onlyIts = its.filter { !mine.contains($0) }
        // By targets, then IV rank. The Pokemon page orders by build, so this is not "your best copy".
        let name = "your \(best.ivText)" + atCP(best)
        func names(_ targets: [CheckedTarget]) -> String { CopyVerdict.list(targets.map(\.name)) }
        /// What the claim takes for granted: that the copy it favors is under the cap.
        func ifFits(mine: Bool, its: Bool) -> String {
            let doubt = [mine && copy.mayBePastCap ? "this one" : nil, its && best.mayBePastCap ? "that one" : nil].compactMap(\.self)
            return doubt.isEmpty ? "" : ", if \(doubt.joined(separator: " and ")) still \(doubt.count == 1 ? "fits" : "fit") \(copy.league.maxCP) CP"
        }
        switch (onlyMine.isEmpty, onlyIts.isEmpty) {
        case (false, true):
            return "Meets more targets than \(name): this one \(its.isEmpty ? "" : "also ")meets \(names(onlyMine))\(ifFits(mine: true, its: false))."
        case (true, false):
            return "Meets fewer targets than \(name), which \(mine.isEmpty ? "" : "also ")meets \(names(onlyIts))\(ifFits(mine: false, its: true))."
        case (false, false):
            return "Meets other targets than \(name): only this one meets \(names(onlyMine)), only that one \(names(onlyIts))\(ifFits(mine: true, its: true))."
        case (true, true) where copy.maxLevel != best.maxLevel:
            // Their ranks are places in two different lists.
            return "IV rank not compared with \(name): \(copy.isBestBuddy ? "this" : "that") one counts as a best buddy, up to level 51."
                + (copy.targets.isEmpty ? "" : mine.isEmpty ? " Neither meets a target." : " Both meet the same targets.")
        case (true, true):
            let isBetter = rank < bestRank
            return "\(isBetter ? "Better" : "Worse") IV rank than \(name) (\(rank) against \(bestRank))\(ifFits(mine: isBetter, its: !isBetter))."
                + (copy.targets.isEmpty ? "" : mine.isEmpty ? " Neither meets a target." : " Both meet the same targets.")
        }
    }

    func limit(of pokemon: OwnedPokemon, as final: Species) -> CopyCheck.EvolutionLimit? {
        guard let id = checker.species.id(named: pokemon.species), id != final.id, !isScaledDown(final), let current = checker.species[id],
              let level = checker.stats(of: final.id, pokemon.ivs)?.level, level < checker.maxLevel,
              let index = CPMultiplier.index(of: level) else { return nil }
        func cp(_ index: Int) -> Int { IVMath.cp(current.base, pokemon.ivs, at: CPMultiplier.table[index]) }
        // At the lowest levels the next level can show the same CP, and that one does not fit.
        let tooMuch = cp(index + 1)
        guard let fitting = (0...index).last(where: { cp($0) < tooMuch }) else { return nil }
        return .init(current: current.name, final: final.name, cp: cp(fitting), isForm: final.temporary != nil)
    }
}

extension IVMath {
    /// The CPs closest to one that no level shows. Nil where there is none on that side.
    public static func neighbors(ofCP cp: Int, _ base: BaseStats, _ ivs: IVs) -> (below: Int?, above: Int?) {
        let all = CPMultiplier.table.map { Self.cp(base, ivs, at: $0) }
        return (all.last { $0 < cp }, all.first { $0 > cp })
    }
}
