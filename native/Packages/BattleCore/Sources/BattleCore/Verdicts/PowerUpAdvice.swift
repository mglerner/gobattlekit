/// What powering up a copy means on the page of a species. For one that still evolves, its own CP cap is a trap: once
/// evolved it would be far over it. So what it costs is always said to be for keeping it as it is.
public enum PowerUpAdvice: Hashable, Sendable {
    /// It does not evolve further: power it up to its level.
    case asItIs
    /// It evolves further. `final` is about its final form: "As Dusknoir it fits up to level 23." Nil if it has builds or targets of its own, or
    /// if there is nothing to say of one final form.
    case ifKept(as: String, final: String?)

    /// ", if kept as Dusclops"
    var kept: String { if case .ifKept(let name, _) = self { ", if kept as \(name)" } else { "" } }
    var final: String? { if case .ifKept(_, let final) = self { final } else { nil } }
}

extension VerdictEngine {
    /// - Parameters:
    ///   - pokemon: One that is or can become `id`.
    ///   - hasBuilds: Builds are published for `id` in this league.
    public func powerUpAdvice(for pokemon: OwnedPokemon, as id: SpeciesID, hasBuilds: Bool) -> PowerUpAdvice {
        let finals = finalForms(of: id).filter { checker.allowsGender(of: pokemon, as: $0) }.compactMap { checker.species[$0] }
        guard !finals.isEmpty else { return .asItIs }
        let own = checker.species[id]?.name ?? ""
        if hasBuilds || !targets(for: id).isEmpty || switchedOffCount(for: id) > 0 || finals.count > 1 { return .ifKept(as: own, final: nil) }
        let name = finals[0].name, leagueName = "\(league.label) League", isKnown = !pokemon.hasNoCP && pokemon.level.isFinite
        // As for a verdict: a copy above the level cap must be a best buddy.
        let isBuddy = isKnown && pokemon.level > checker.maxLevel
        let checker = isBuddy ? TargetChecker(species: checker.species, league: league, maxLevel: League.bestBuddyMaxLevel) : checker
        guard let built = checker.stats(of: finals[0].id, pokemon.ivs, from: isKnown ? pokemon.level : 1) else {
            return .ifKept(as: own, final: isKnown ? "As \(name) it is already too high for \(leagueName)." : nil)
        }
        let limit = isKnown ? nil : limit(of: pokemon, as: finals[0]).map { " " + $0.text }
        return .ifKept(as: own, final: "As \(name) it fits up to level \(levelText(built.level))." + (limit ?? ""))
    }

    /// Everything that it can become for good and that does not evolve further. Empty for a final form.
    private func finalForms(of id: SpeciesID) -> [SpeciesID] {
        func later(_ id: SpeciesID) -> Set<SpeciesID> {
            checker.species.evolution.lines.values.reduce(into: []) { later, line in
                guard let position = line.firstIndex(of: id) else { return }
                later.formUnion(line[(position + 1)...].filter { checker.species[$0]?.isShadow == checker.species[id]?.isShadow && !$0.isTemporaryForm })
            }
        }
        return later(id).filter { later($0).isEmpty }.sorted { $0.rawValue < $1.rawValue }
    }
}
