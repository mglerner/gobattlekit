/// The answer about one Pokemon that the user is holding, whether it is in the box or not.
public struct CopyCheck: Sendable, Identifiable {
    /// Of the species it would be built as, with the user's other copies and this one.
    public let verdict: SpeciesVerdict
    /// This one.
    public let copy: CopyVerdict
    /// "Of your copies, only this one meets Attack 101.32." Nil if there is no such target, or no other copy.
    public let onlyOne: String?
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
                             onlyOne: Self.onlyOne(copy, among: verdict.copies.filter { $0.id != new.id }),
                             limit: limit(of: pokemon, as: verdict.species))
        }
    }

    private static func onlyOne(_ copy: CopyVerdict, among others: [CopyVerdict]) -> String? {
        let taken = Set(others.flatMap(\.reached).map(\.target.id)), only = copy.reached.map(\.target).filter { !taken.contains($0.id) }
        guard !others.isEmpty, !only.isEmpty else { return nil }
        // One without a usable level was not checked. One that is too high for the league meets nothing there.
        let whom = others.contains { $0.build == .unknownLevel } ? "checked copies" : "copies"
        return "Of your \(whom), only this one meets \(CopyVerdict.list(only.map(\.name)))\(copy.mayBePastCap ? ", if it still fits \(copy.league.maxCP) CP" : "")."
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
