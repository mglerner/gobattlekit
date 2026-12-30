import BattleCore

/// What the screen for checking a Pokemon starts with.
struct CheckRequest: Hashable {
    var species: SpeciesID?
    var ivs: IVs?
    var cp = ""
    /// The one that was typed in before and is being changed.
    var editing: OwnedCopy.ID?

    init(species: SpeciesID? = nil) { self.species = species }

    init(editing copy: OwnedCopy, in game: GameData?) {
        species = game?.species.id(named: copy.pokemon.species)
        ivs = copy.pokemon.ivs
        cp = copy.pokemon.hasNoCP ? "" : "\(copy.pokemon.cp)"
        editing = copy.id
    }

    /// `-route check:marill,0/15/15,300`: the species, then IVs and CP if wanted.
    init(_ text: String) {
        let parts = text.split(separator: ",").map(String.init)
        species = parts.first.map(SpeciesID.init)
        let ivs = parts.dropFirst().first?.split(separator: "/").compactMap { Int($0) } ?? []
        self.ivs = ivs.count == 3 ? IVs(ivs[0], ivs[1], ivs[2]) : nil
        cp = parts.count > 2 ? parts[2] : ""
    }
}
