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

    @ObservationIgnored private let environment: DownloadEnvironment
    @ObservationIgnored private let gate: Gate
    /// Of the game data that was given out last. Screens ask `AppModel.game`, which has it once its verdicts are there.
    @ObservationIgnored private var gamemasterHash = ""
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
        let game = try await Task.detached {
            try prepare(folder)
            return try GameData(pvpoke)
        }.value
        gamemasterHash = game.simulated.currentHash
        await readStatus()
        return game
    }

    /// Asks PvPoke for newer files, at most once a day unless `force`. Gives the new game data if there is any.
    func refresh(force: Bool) async -> GameData? {
        // The app also comes to the front while the data opens. There is nothing to compare with yet, and it is asked again after that.
        guard let pvpoke, let dives, !isUpdating, !gamemasterHash.isEmpty else { return nil }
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
        let game = await Task.detached { () -> GameData? in
            guard let hash = try? pvpoke.currentGamemaster().hash, hash != known else { return nil }
            return try? GameData(pvpoke)
        }.value
        if let game { gamemasterHash = game.simulated.currentHash }
        await readStatus()
        return game
    }

    func dive(_ request: DiveRequest, in species: SpeciesTable) async -> DiveAvailability {
        guard let dives else { return .unavailable(.unreadable) }
        // Two views that ask for the same one share the download. It goes on if they leave the screen.
        if let task = diveTasks[request] { return await task.value }
        let task = Task { await dives.dive(request, in: species) }
        diveTasks[request] = task
        let result = await task.value
        diveTasks[request] = nil
        await readStatus()
        return result
    }

    /// PvPoke's file in use, for the quizzes. Reads the disk, never the network.
    func data(_ file: PvPokeFile) async throws -> Data {
        guard let pvpoke else { throw GameData.Unreadable(file: file.name) }
        return try await Task.detached { try pvpoke.current(file).data }.value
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

extension GameData {
    private static func resource(_ name: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else { throw Unreadable(file: name) }
        return try Data(contentsOf: url)
    }

    /// The newest on this phone, and how it compares with the one in the app. Blocking.
    fileprivate init(_ pvpoke: PvPokeLibrary) throws {
        let (copy, hash) = try pvpoke.currentGamemaster()
        if copy.isDownloaded {
            let own = try pvpoke.bundled.data(.gamemaster), snapshotHash = pvpoke.bundled.gamemasterHash
            let changes = hash == snapshotHash ? nil : SimulationChanges(from: own, to: copy.data)
            if let game = try? GameData(gamemaster: copy.data, since: SpeciesTable(gamemaster: own),
                                        SimulatedData(snapshotHash: snapshotHash, currentHash: hash, changes: changes)) {
                self = game
                return
            }
            // It could be read when it was saved, by another version of the app perhaps.
            pvpoke.cache(.gamemaster).remove()
        }
        try self.init(pvpoke.bundled)
    }

    /// The one in the app.
    init(_ bundled: PvPokeLibrary.Bundled) throws {
        let hash = bundled.gamemasterHash, own = try bundled.data(.gamemaster)
        try self.init(gamemaster: own, since: SpeciesTable(gamemaster: own), SimulatedData(snapshotHash: hash, currentHash: hash, changes: nil))
    }

    /// The app's own targets on some gamemaster.
    private init(gamemaster: Data, since before: SpeciesTable?, _ simulated: SimulatedData) throws {
        guard let species = SpeciesTable(gamemaster: gamemaster),
              let dex = DexNumbers(gamemaster: gamemaster, species: species) else { throw Unreadable(file: "gamemaster") }
        guard let bundled = BundledTargets(species: species) else { throw Unreadable(file: "bundled targets") }
        let changed = species.all.filter { new in before?[new.id].map { $0.base != new.base || $0.types != new.types } ?? true }
        self.init(species: species, dex: dex, bundled: bundled, dates: try JSONDecoder().decode(Dates.self, from: Self.resource("data_dates")),
                  changedSpecies: Set(changed.map(\.id)), simulated: simulated)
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
