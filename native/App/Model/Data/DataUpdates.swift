import BattleCore
import Foundation
import Observation

/// What the app downloads: how old it is, whether it is being checked, and what went wrong.
///
/// Use it through the methods of `AppModel`. Nothing here is waited for by a verdict or a quiz: they work with
/// what is on the phone.
@MainActor @Observable
final class DataUpdates {
    /// The files in use, for the settings.
    struct Status: Sendable {
        /// ISO dates.
        var gamemasterDay = ""
        var isGamemasterDownloaded = false
        var rankingsDay = ""
        var areRankingsDownloaded = false
        /// When PvPoke was last asked for all of its files and answered.
        var checkedAt: Date?
        var diveCount = 0
        var diveBytes = 0
    }

    private(set) var status = Status()
    private(set) var isUpdating = false
    /// What went wrong the last time PvPoke was asked, or pogodives.com for its list. Nil if nothing did.
    private(set) var problem: DownloadProblem?
    private(set) var diveProblem: DownloadProblem?
    /// Dives being read or downloaded.
    private(set) var loadingDives: Set<DiveRequest> = []

    /// gopvpsim's hash of the gamemaster in use, as in `BundledTargets.Vintage`.
    private(set) var gamemasterHash = ""
    /// For which species the simulations in the app still hold. Nil until the data is open.
    private(set) var simulated: SimulatedData?
    /// Species whose stats or types are not those of the gamemaster in the app.
    private(set) var changedSpecies: Set<SpeciesID> = []

    @ObservationIgnored private let environment: DownloadEnvironment
    @ObservationIgnored private let gate: Gate
    @ObservationIgnored private var pvpoke: PvPokeLibrary?
    @ObservationIgnored private var dives: DiveLibrary?
    @ObservationIgnored private var diveTasks: [DiveRequest: Task<DiveAvailability, Never>] = [:]

    init(_ environment: DownloadEnvironment) {
        self.environment = environment
        gate = Gate(environment.transport)
    }

    var folder: URL { environment.folder() }

    func setOfflineOnly(_ offlineOnly: Bool) { gate.setOpen(!offlineOnly) }

    /// The newest game data on this phone. No network.
    func open() async throws -> GameData {
        let folder = environment.folder()
        let pvpoke = PvPokeLibrary(folder: folder, transport: gate, now: environment.now, bundled: try .inApp())
        self.pvpoke = pvpoke
        dives = DiveLibrary(folder: folder.appending(path: "dives"), bundle: Bundle.main.resourceURL, transport: gate,
                            now: environment.now)
        let prepare = environment.prepare
        let snapshot = try await Task.detached {
            try prepare(folder)
            return try GameSnapshot(pvpoke)
        }.value
        adopt(snapshot)
        await readStatus()
        return snapshot.game
    }

    /// Asks PvPoke for newer files, at most once a day unless `force`. Gives the new game data if there is any.
    func refresh(force: Bool) async -> GameData? {
        guard let pvpoke, let dives, !isUpdating else { return nil }
        isUpdating = true
        defer { isUpdating = false }
        problem = await withTaskGroup { group in
            for file in PvPokeFile.allCases { group.addTask { await pvpoke.refresh(file, force: force) } }
            var first: DownloadProblem?
            for await problem in group { first = first ?? problem }
            return first
        }
        if force { diveProblem = await dives.refreshList() }

        let known = gamemasterHash
        let snapshot = await Task.detached { () -> GameSnapshot? in
            guard let hash = try? pvpoke.currentGamemaster().hash, hash != known else { return nil }
            return try? GameSnapshot(pvpoke)
        }.value
        if let snapshot { adopt(snapshot) }
        await readStatus()
        return snapshot?.game
    }

    func dive(_ request: DiveRequest, in species: SpeciesTable) async -> DiveAvailability {
        guard let dives else { return .unavailable(.unreadable) }
        // Two views that ask for the same one share the download. It goes on if they leave the screen.
        if let task = diveTasks[request] { return await task.value }
        let task = Task { await dives.dive(request, in: species) }
        diveTasks[request] = task
        loadingDives.insert(request)
        let result = await task.value
        diveTasks[request] = nil
        loadingDives.remove(request)
        await readStatus()
        return result
    }

    /// PvPoke's file in use, for the quizzes. Reads the disk, never the network.
    func data(_ file: PvPokeFile) async throws -> Data {
        guard let pvpoke else { throw GameData.Unreadable(file: file.name) }
        return try await Task.detached { try pvpoke.current(file).data }.value
    }

    private func adopt(_ snapshot: GameSnapshot) {
        gamemasterHash = snapshot.hash
        changedSpecies = snapshot.changedSpecies
        simulated = snapshot.simulated
    }

    private func readStatus() async {
        guard let pvpoke, let dives else { return }
        let usage = await dives.usage()
        status = await Task.detached {
            var status = Status(diveCount: usage.files, diveBytes: usage.bytes)
            if let copy = try? pvpoke.current(.gamemaster) {
                (status.gamemasterDay, status.isGamemasterDownloaded) = (copy.day, copy.isDownloaded)
            }
            // They are downloaded together. If they differ, say the oldest.
            let rankings = League.allCases.compactMap { try? pvpoke.current(PvPokeFile(rankings: $0)) }
            status.rankingsDay = rankings.map(\.day).min() ?? ""
            status.areRankingsDownloaded = rankings.allSatisfy(\.isDownloaded)
            let checks = PvPokeFile.allCases.map(pvpoke.checkedAt)
            status.checkedAt = checks.contains(nil) ? nil : checks.compactMap(\.self).min()
            return status
        }.value
    }
}

/// The game data made from one gamemaster, and how it compares with the one in the app.
private struct GameSnapshot: Sendable {
    let game: GameData
    let hash: String
    let changedSpecies: Set<SpeciesID>
    let simulated: SimulatedData

    /// Blocking.
    init(_ pvpoke: PvPokeLibrary) throws {
        let own = try pvpoke.bundled.data(.gamemaster)
        let (copy, hash) = try pvpoke.currentGamemaster()
        let snapshotHash = pvpoke.bundled.gamemasterHash
        if copy.isDownloaded {
            if let game = try? GameData(gamemaster: copy.data) {
                self.game = game
                self.hash = hash
                let before = SpeciesTable(gamemaster: own)
                changedSpecies = Set(game.species.all.filter { new in
                    before?[new.id].map { $0.base != new.base || $0.types != new.types } ?? true
                }.map(\.id))
                simulated = SimulatedData(snapshotHash: snapshotHash, currentHash: hash,
                                          changes: hash == snapshotHash ? nil : SimulationChanges(from: own, to: copy.data))
                return
            }
            // It could be read when it was saved, by another version of the app perhaps.
            pvpoke.cache(.gamemaster).remove()
        }
        game = try GameData(gamemaster: own)
        self.hash = pvpoke.bundled.gamemasterHash
        changedSpecies = []
        simulated = SimulatedData(snapshotHash: snapshotHash, currentHash: snapshotHash, changes: nil)
    }
}

extension GameData {
    private static func resource(_ name: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else { throw Unreadable(file: name) }
        return try Data(contentsOf: url)
    }

    /// The app's own targets on some gamemaster.
    fileprivate init(gamemaster: Data) throws {
        guard let species = SpeciesTable(gamemaster: gamemaster),
              let dex = DexNumbers(gamemaster: gamemaster, species: species) else { throw Unreadable(file: "gamemaster") }
        guard let bundled = BundledTargets(species: species) else { throw Unreadable(file: "bundled targets") }
        self.init(species: species, dex: dex, bundled: bundled,
                  dates: try JSONDecoder().decode(Dates.self, from: Self.resource("data_dates")))
    }

    fileprivate static func bundledFiles() throws -> PvPokeLibrary.Bundled {
        struct Hash: Decodable { let gamemaster_hash: String }
        let json = try resource("data_dates")
        let dates = try JSONDecoder().decode(Dates.self, from: json)
        let days = dates.rankings.compactMap { name, day in PvPokeFile(rawValue: name).map { ($0, day) } }
        return .init(data: { try resource($0.name) }, days: Dictionary(uniqueKeysWithValues: days),
                     gamemasterHash: try JSONDecoder().decode(Hash.self, from: json).gamemaster_hash)
    }
}

extension PvPokeLibrary.Bundled {
    /// The files that ship in the app.
    static func inApp() throws -> Self { try GameData.bundledFiles() }
}
