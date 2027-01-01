import BattleCore

/// The game data in use beside the snapshot in the app, which the bundled builds and dives were simulated with. Says for
/// which species their results still hold.
struct SimulatedData: Sendable {
    /// gopvpsim's hashes.
    let snapshotHash: String
    let currentHash: String
    /// Nil if the two could not be compared.
    let changes: SimulationChanges?
    /// `-gameDataChanged` in the harness.
    var isAllChanged = false

    /// Whether results simulated with the game data of `hash` may no longer be true of this species with this moveset in this league.
    /// What cannot be compared counts as changed.
    func affects(_ id: SpeciesID?, _ moveset: DiveMoveset, in league: League, simulatedWith hash: String) -> Bool {
        if isAllChanged { return true }
        if hash == currentHash { return false }
        guard let id, hash == snapshotHash, let changes else { return true }
        return changes.affects(id, moveset, in: league)
    }
}
