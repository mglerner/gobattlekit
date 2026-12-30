import BattleCore
import Foundation
import Observation

/// The app's state: the user's data, the verdicts that follow from it, and what is on screen.
///
/// Screens read the properties and call the methods. Every number about a Pokemon comes from a verdict made by
/// `VerdictEngine`; no screen works out its own.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case opening
        case ready
        /// Nothing was changed; `open()` tries again. With the reason, in sentences.
        case failed(String)
    }

    /// Verdicts for one state of the data and the settings.
    struct Results: Sendable {
        /// New each time, for views that load something of their own.
        let id = UUID()
        let engine: VerdictEngine
        let box: BoxVerdict
        /// How many species have targets, for the league picker.
        let coverage: [League: Int]
    }

    let router = Router()
    /// Imports, and the data of the Python app; see Screens/Box.
    let intake = Intake()
    /// Downloads of game data and dives; see `Model/Data`.
    let updates: DataUpdates
    private(set) var phase = Phase.opening
    private(set) var game: GameData?
    /// As last read from the store.
    private(set) var data = UserData()
    /// Stays at the previous answer while a new one is worked out. Not nil once `phase` is `ready`.
    private(set) var results: Results?
    /// False while `results` is behind the data.
    private(set) var isSettled = false
    /// Something the user asked for did not work. Shown as an alert over whatever is on screen.
    var problem: String?
    /// Over `problem`. Nil means "Not done".
    var problemTitle: String?
    /// Not all of the user's data could be read at launch. Shown like `problem`.
    private(set) var loss: DataLoss?

    @ObservationIgnored let environment: AppEnvironment
    @ObservationIgnored private(set) var store: UserDataStore?
    @ObservationIgnored private var generation = 0

    init(environment: AppEnvironment) {
        self.environment = environment
        updates = DataUpdates(environment.downloads)
    }

    var league: League { data.preferences.selectedLeague }

    /// Opens the data. Call again after a failure; does nothing once open.
    func open() async {
        guard store == nil else { return }
        phase = .opening
        do {
            let game = try await updates.open()
            let store = UserDataStore(folder: environment.folder())
            try await environment.prepare(store)
            let opening = try await store.opening()  // before anything is saved
            await bringOverOldApp(store, game)
            // The question about the older app's data says that this app's was lost.
            loss = intake.oldAppPage == .question ? nil : DataLoss(opening)
            data = try await store.load()
            self.game = game
            self.store = store
            await refresh()
            phase = .ready
            Task { await refreshGameData() }
        } catch {
            phase = .failed(openFailureText(error))
        }
    }

    /// The only way to write: saves the change, then brings the verdicts up to date. False if it was not saved, which
    /// the user is told.
    @discardableResult
    func change(_ change: @escaping @Sendable (inout UserData) throws -> Void) async -> Bool {
        guard let reason = await reasonNotToSave(change) else { return true }
        problem = reason
        return false
    }

    /// The same for a screen that says itself why it was not saved. Nil if it was.
    func reasonNotToSave(_ change: @escaping @Sendable (inout UserData) throws -> Void) async -> String? {
        guard let store else { return "The data is not open yet." }
        do {
            try await store.update(change)
            data = try await store.load()
            await refresh()
            return nil
        } catch {
            return "That could not be saved. Nothing was changed. (\(error))"
        }
    }

    /// The user has read `problem` and `loss`.
    func didReadProblem() {
        (problem, problemTitle) = (nil, nil)
        guard loss != nil else { return }
        loss = nil
        // Saves what there is now, so that the next launch finds a good file and does not say it again.
        Task { await change { _ in } }
    }

    /// Works with other game data from now on.
    func use(_ game: GameData) async {
        self.game = game
        await refresh()
    }

    /// All the user's data as a file for `importBackup`.
    func exportBackup() async throws -> Data {
        guard let store else { throw UserDataStore.StoreError.notABackup }
        return try await store.exportBackup()
    }

    /// Replaces all the user's data. Throws, with nothing changed, if it is not a backup that this version can read.
    func importBackup(_ backup: Data) async throws {
        guard let store else { throw UserDataStore.StoreError.notABackup }
        try await store.importBackup(backup)
        data = try await store.load()
        await refresh()
    }

    /// A species that is not in the box's list gets a verdict too, with any copies that could become it.
    func verdict(for id: SpeciesID) async -> SpeciesVerdict? {
        guard let results else { return nil }
        if let known = results.box[id] { return known }
        let copies = data.imported + data.manual
        return await Task.detached {
            results.engine.verdict(for: id, copies: results.engine.copies(of: id, in: copies))
        }.value
    }

    private func refresh() async {
        updates.setOfflineOnly(data.preferences.offlineOnly)
        guard let game else { return }
        generation += 1
        let mine = generation, data = data, changed = updates.changedSpecies
        isSettled = false
        let results = await Task.detached(priority: .userInitiated) { Self.results(game, data, changed) }.value
        guard mine == generation else { return }  // a later change is on its way
        self.results = results
        isSettled = true
    }

    private nonisolated static func results(_ game: GameData, _ data: UserData, _ changed: Set<SpeciesID>) -> Results {
        var sources = [TargetSource(user: data.targets, species: game.species), TargetSource(game.bundled, changed: changed)]
        if !data.preferences.showGeneratedTargets { sources = sources.map { $0.droppingGenerated() } }
        let engines = Dictionary(uniqueKeysWithValues: League.allCases.map {
            ($0, VerdictEngine(species: game.species, dex: game.dex, league: $0, bestBuddy: data.preferences.bestBuddy, sources: sources))
        })
        let engine = engines[data.preferences.selectedLeague]!
        return Results(engine: engine, box: engine.box(data.imported + data.manual),
                       coverage: engines.mapValues(\.speciesWithTargets.count))
    }
}

extension League {
    /// "2 species with targets"
    static func coverageText(_ count: Int) -> String { count == 0 ? "No species with targets" : "\(count) species with targets" }
}
