import BattleCore
import Foundation

/// Data from the network, for the screens. Nothing here blocks: what is on the phone is used until there is better.
extension AppModel {
    /// Asks PvPoke for newer species, moves and rankings, and works with them if there are any.
    /// - Parameter force: Ask even if it was done within the day.
    func refreshGameData(force: Bool = false) async {
        if let game = await updates.refresh(force: force) { await use(game) }
    }

    /// The battle results to compare copies of a species by. Downloads them if they are not on this phone.
    func dive(for id: SpeciesID, league: League, movesetIndex: Int = 0) async -> DiveAvailability {
        guard let game else { return .unavailable(.unreadable) }
        return await updates.dive(diveRequest(id, league, movesetIndex), in: game.species)
    }

    /// Whether `dive(for:league:)` is at work on this one.
    func isLoadingDive(for id: SpeciesID, league: League, movesetIndex: Int = 0) -> Bool {
        updates.loadingDives.contains(diveRequest(id, league, movesetIndex))
    }

    private func diveRequest(_ id: SpeciesID, _ league: League, _ movesetIndex: Int) -> DiveRequest {
        DiveRequest(species: id, league: league, movesetIndex: movesetIndex,
                    levelCap: data.preferences.bestBuddy && league != .master ? .bestBuddy : .standard)
    }

    /// PvPoke's rankings in use: the newest on this phone.
    func rankings(_ league: League) async -> Rankings? {
        guard let species = game?.species, let data = try? await updates.data(PvPokeFile(rankings: league)) else { return nil }
        return await Task.detached { Rankings(data, species: species) }.value
    }

    /// The moves of the gamemaster in use.
    func moves() async -> Moves? {
        guard let data = try? await updates.data(.gamemaster) else { return nil }
        return await Task.detached { Moves(gamemaster: data) }.value
    }

    /// The vintage of a league's simulated targets, if the app now works with other game data than they do.
    func outdatedTargets(in league: League) -> BundledTargets.Vintage? {
        game?.bundled.vintages[league].flatMap { $0.gamemasterHash == updates.gamemasterHash ? nil : $0 }
    }

    /// For the page of a species that has simulated targets from other game data. Nil if there is nothing to say.
    func outdatedTargetsNote(for id: SpeciesID) -> String? {
        guard let vintage = outdatedTargets(in: league),
              results?.engine.targets(for: id).contains(where: { $0.provenance == .generated }) == true else { return nil }
        return "The simulated targets were computed \(dateText(vintage.blobDate)), against older game data than the app now uses."
            + (updates.changedSpecies.contains(id) ? " Its stats or types have changed since, so they may no longer hold." : "")
    }
}
