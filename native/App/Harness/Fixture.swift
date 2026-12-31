#if DEBUG
import BattleCore
import Foundation

/// Made-up data for screenshots and UI tests, written afresh into a folder of its own on every launch.
enum Fixture: String {
    /// A first launch.
    case empty
    /// 60 imported Pokemon of 16 species and forms, three typed in, and a target of the user's own.
    case box
    /// 3000 imported Pokemon of several hundred species.
    case big
    /// An empty box, but a few rounds were played: some Pokemon met and none known.
    case practice
    /// Four weeks of practice: many known, some due again.
    case practiceMany = "practice-many"
    /// The data of schema version 2, with results of the quizzes that the app had then.
    case practiceOld = "practice-old"
    /// What a player who used the Python app finds on the first launch: its files, and nothing of this app's.
    case legacy
    /// The same with damaged files and targets.
    case legacyDamaged = "legacy-damaged"
    /// Brought over before, and then the Python app was used again.
    case legacyChanged = "legacy-changed"
    /// This app's own data was lost, and the Python app's files are still there.
    case legacyLost = "legacy-lost"
    /// The Python app's targets, but no Pokemon.
    case legacyTargets = "legacy-targets"
    /// This app's own data was lost, and there never was a Python app.
    case lost
    /// `box`, but the save after it, which deleted the user's own target, is damaged.
    case previous
    /// The data was saved by a newer version of the app, so it does not open.
    case newerData = "newer-data"
    /// `box`, and more targets of the user's own: see TargetsFixture.swift.
    case targets
    /// The states of the Pokemon page; see `buildsFixture`.
    case builds
    /// Few and many copies of one species: see `fillMany`.
    case many

    var environment: AppEnvironment {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fixture-\(rawValue)")
        let documents = folder.appending(path: "Documents")
        // Now, because the harness may put a shared file there before the data is opened.
        try? FileManager.default.removeItem(at: folder)
        return AppEnvironment(folder: { folder }, documents: { documents }, prepare: { store in
            guard !FileManager.default.fileExists(atPath: folder.appending(path: "user-data.json").path) else { throw CocoaError(.fileWriteFileExists) }
            try await self.fill(store, folder)
        }, today: { Self.today })
    }

    private static let today = PracticeDay("2026-12-28")!

    private func fill(_ store: UserDataStore, _ folder: URL) async throws {
        let date = Date(timeIntervalSince1970: 1_798_500_000)  // 28 December 2026
        switch self {
        case .empty: break
        case .legacy: try write(legacyFixture, in: folder)
        case .legacyDamaged: try write(legacyDamagedFixture, in: folder)
        case .legacyChanged:
            try write(legacyFixture, in: folder)
            let names = try GameData.bundledOnly().species.evolutionLineNames
            _ = try await LegacyMigration(documents: folder.appending(path: "Documents"), evolutionLines: names).run(store)
            try write(["Documents/gobattlekit_cache/user_thresholds.json":
                #"{"Medicham": {"Great": {"Added later": {"attack": 105.5, "defense": 0, "stamina": 0}}}}"#], in: folder)
        case .legacyLost:
            try write(legacyFixture, in: folder)
            try write(["user-data.json": "damaged"], in: folder)
        case .legacyTargets: try write(legacyFixture.filter { $0.key.hasSuffix("/user_thresholds.json") }, in: folder)
        case .lost: try write(["user-data.json": "damaged"], in: folder)
        case .previous:
            // Another store, because this one would remember what it saved.
            let store = UserDataStore(folder: folder)
            try await Fixture.box.fill(store, folder)
            try await store.update { $0.targets = [] }
            try write(["user-data.json": "damaged"], in: folder)
        case .newerData: try write(["user-data.json": #"{"format":"gobattlekit-user-data","schemaVersion":99}"#], in: folder)
        case .box:
            try await store.update { data in
                data.replaceImported(with: PokeGenieCSV(Data(boxFixtureCSV.utf8))!.pokemon, skippedRows: 0, at: date)
                data.addManual(OwnedPokemon(species: "Medicham", cp: 1431, ivs: IVs(7, 15, 13)!, level: 47), at: date)
                data.addManual(OwnedPokemon(species: "Jellicent", cp: 1080, ivs: IVs(1, 15, 12)!, level: 19), at: date)
                data.addManual(OwnedPokemon(species: "Lapras", cp: 1290, ivs: IVs(10, 11, 15)!, level: 19.5), at: date)
                data.setTarget(species: "Medicham", league: .great, name: "My bulky one",
                               spec: RawJSON(#"{"attack": 105, "defense": 137.5, "stamina": 0}"#)!, at: date)
            }
        case .practice: try await store.update { try play(in: &$0, daysAgo: [3, 1, 1, 1], hasDrill: false) }
        case .practiceMany: try await store.update { try play(in: &$0, daysAgo: Array((1...28).reversed()), hasDrill: true) }
        case .practiceOld: try write(["user-data.json": oldPracticeData], in: folder)
        case .targets:
            try await Fixture.box.fill(store, folder)
            try await store.update { $0.targets += try targetsFixture() }
        case .builds: try await fillBuilds(store, at: date)
        case .many: try await fillMany(store, at: date)
        case .big:
            let species = try GameData.bundledOnly().species
            var csv = "Name,Form,Gender,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky\n"
            // Any species without a form in its name, with IVs and levels, from a fixed sequence.
            let names = Set(species.evolution.lines.values.joined()).compactMap { species[$0]?.name }.sorted()
                .filter { !$0.contains("(") }
            var state: UInt64 = 1
            func next(_ limit: Int) -> Int {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Int(state >> 33) % limit
            }
            for _ in 0..<3000 {
                let id = species.id(named: names[next(names.count)])!
                let ivs = IVs(next(16), next(16), next(16))!, level = CPMultiplier.table[10 + next(40)]
                let cp = IVMath.cp(species[id]!.base, ivs, at: level)
                csv += "\(species[id]!.name),Normal,,\(cp),\(ivs.attack),\(ivs.defense),\(ivs.stamina),\(level.level),0,0\n"
            }
            let pokemon = PokeGenieCSV(Data(csv.utf8))!.pokemon
            try await store.update { $0.replaceImported(with: pokemon, skippedRows: 0, at: date) }
        }
    }

    /// Real rounds in Great League, one a day, with a miss now and then.
    private func play(in data: inout UserData, daysAgo: [Int], hasDrill: Bool) throws {
        let game = try GameData.bundledOnly(), files = try PvPokeLibrary.Bundled.inApp()
        let moves = Moves(gamemaster: try files.data(.gamemaster))!
        let rankings = Rankings(try files.data(PvPokeFile(rankings: .great)), species: game.species)!
        let quizzes = Quizzes(moves: moves, rankings: [.great: rankings], teams: [.great: Roster(rankings, moves: moves, species: game.species, league: .great)!], timing: nil)
        var random = QuizRandom(SeededGenerator(state: 3)), asked = 0
        for ago in daysAgo {
            let day = Self.today.adding(-ago)
            for kind in hasDrill ? [Round.Kind.team, .drill(.counts), .drill(.counts)] : [.team] {
                var round = quizzes.round(kind, in: .great, data, on: day, using: &random)!
                while !round.isOver {
                    asked += 1
                    if case .call(let call) = round.question {
                        round.answer(.call(after: call.charge.moves))
                    } else {
                        round.answer(round.question.options.first { round.question.isRight($0) == !asked.isMultiple(of: 13) })
                    }
                    round.advance()
                }
                data.record(round, in: .great, moves: moves, on: day)
            }
        }
    }

    /// Files by path, dated June 2026.
    private func write(_ files: [String: String], in folder: URL) throws {
        for (path, text) in files {
            let file = folder.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_780_000_000)], ofItemAtPath: file.path)
        }
    }
}

/// As the app saved it before schema version 3, with a miss of each kind.
private let oldPracticeData = """
    {"format":"gobattlekit-user-data","schemaVersion":2,"data":{"imported":[],"manual":[],"targets":[],"prunedTargets":[],"unreadableTargets":[],"preferences":{"skippedIntros":[],"bestBuddy":false,\
    "showGeneratedTargets":true,"selectedLeague":"great"},"practiceHistory":{"records":{\
    "move_count_great":{"bestStreak":11,"lastPlayed":820000000,"misses":[{"count":2,"item":{"ids":["azumarill","BUBBLE","PLAY_ROUGH"],"kind":"firstCharge"}},\
    {"count":1,"item":{"ids":["altaria","DRAGON_BREATH","MOONBLAST"],"kind":"chargeSequence"}}],"sessions":4},\
    "timing":{"bestStreak":3,"lastPlayed":820000000,"misses":[{"count":1,"item":{"ids":["DRAGON_TAIL","THUNDER_FANG"],"kind":"timing"}}],"sessions":1},\
    "type":{"bestStreak":17,"lastPlayed":820000000,"misses":[{"count":1,"item":{"ids":["dragon","fairy"],"kind":"typeEffectiveness"}}],"sessions":1}}}}}
    """

extension GameData {
    /// What comes with the app.
    static func bundledOnly() throws -> GameData { try GameData(PvPokeLibrary.Bundled.inApp()) }
}

/// A file as Poke Genie shares it: iOS puts it in the Inbox and gives the app its address.
enum ImportFixture: String {
    /// 60 readable rows and two that are not.
    case box
    /// A picture by the name of a CSV.
    case damaged
    /// Only a header.
    case empty

    @MainActor func write(in documents: URL) -> URL {
        let data = switch self {
        case .box: Data((boxFixtureCSV + "\n61,Azumarill,Normal,,,,,,,,,,,\n62,Azumarill,Normal,,,900,120,16,0,0,20,20,0,0\n").utf8)
        case .damaged: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00])
        case .empty: Data(boxFixtureCSV.prefix { $0 != "\n" }.utf8)
        }
        let inbox = documents.appending(path: "Inbox"), file = inbox.appending(path: "poke_genie_export.csv")
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try? data.write(to: file)
        return file
    }
}
#endif
