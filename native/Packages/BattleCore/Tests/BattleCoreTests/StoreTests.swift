@testable import BattleCore
import Foundation
import Testing

@Suite struct StoreTests {
    private let spec = RawJSON(Data(#"{"attack": 0.0, "defense": 143, "ivs": [[0, 15, 15]]}"#.utf8))!

    private func mon(_ species: String, cp: Int = 1500, level: Double = 20.5) -> OwnedPokemon {
        OwnedPokemon(species: species, cp: cp, ivs: IVs(0, 15, 14)!, level: level, gender: .female)
    }

    /// Data with something in every field, and dates that do not end on a second.
    private func fill(_ data: inout UserData) {
        data.setTarget(species: "Flab\u{E9}b\u{E9}", league: .ultra, name: "\"a\"\n", spec: spec)
        data.unreadableTargets = [LegacyTarget(species: "X", league: nil, name: nil, value: .number("NaN"))]
        data.prunedTargets = [LegacyTarget(species: "Marill", league: "Great", name: "x", value: spec)]
        data.replaceImported(with: [mon("Azumarill"), mon("Odd", level: .nan), mon("Odd", level: -.infinity)], skippedRows: 3)
        try! data.correctShadow(data.imported[1].uid, at: Date(timeIntervalSince1970: 1.5))
        data.addManual(mon("Ninetales (Alolan) (Shadow)"))
        data.preferences.showGeneratedTargets = false
        data.preferences.setSkipsIntro("iv_checker", true)
        data.preferences.selectedLeague = .master
        data.preferences.bestBuddy = true
        data.preferences.offlineOnly = true
        data.preferences.play = .pvpoke
        data.migration = MigrationRecord()
        data.preferences.waitsAfterAnswer = true
        data.practiceHistory = try! JSONDecoder().decode(PracticeHistory.self, from: Data("""
            {"records":{"timing":{"bestStreak":3,"lastPlayed":820000000.5,"misses":[{"count":1,"item":{"ids":["A","B"],"kind":"timing"}}],"sessions":2}}}
            """.utf8))
        data.record(perfectRound(), in: .ultra, moves: try! Shipped.moves.get(), on: Shipped.today)
    }

    private func perfectRound() -> Round {
        var random = seeded(1), round = Round(try! Shipped.roster(.ultra).nextTeam(Mastery(), on: Shipped.today), using: &random)!
        while !round.isOver {
            if case .call(let call) = round.question { round.answer(.call(after: call.charge.moves)) } else { round.answer(round.question.options.first(where: round.question.isRight)) }
            round.advance()
        }
        return round
    }

    private static let newFields = ["skippedRows", "practiceHistory", "isOfflineOnly", "playName"]
    /// What version 3 added, `met` of version 4 and `corrections` of version 5.
    private static let newestFields = ["mastery", "flawless", "isWaitingAfterAnswers", "met", "corrections"]

    /// Version 1 had none of `newFields`. During development there were also files of it with the last two, and of
    /// version 2 with one of the first two.
    @Test(arguments: [(1, newFields), (1, Array(newFields[..<2])), (2, newFields.filter { $0 != "skippedRows" }),
                      (2, newFields.filter { $0 != "practiceHistory" }), (2, [])])
    func olderFilesAreRead(_ version: Int, _ missing: [String]) async throws {
        let container = try Container()
        try await container.store().update { fill(&$0) }
        let data = try await container.store().load()
        let bytes = try Data(contentsOf: container.storeFile)
        guard var document = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              var fields = document["data"] as? [String: Any],
              var preferences = fields["preferences"] as? [String: Any] else { throw CocoaError(.coderInvalidValue) }
        #expect(document["schemaVersion"] as? Int == 5)
        for field in missing + Self.newestFields { #expect((fields.removeValue(forKey: field) ?? preferences.removeValue(forKey: field)) != nil, "\(field)") }
        fields["imported"] = withoutCorrections(fields["imported"])
        fields["preferences"] = preferences
        document["schemaVersion"] = version
        document["data"] = fields
        try JSONSerialization.data(withJSONObject: document).write(to: container.storeFile)

        let store = container.store()
        let old = try await store.load()
        #expect(try await store.opening() == .normal)
        #expect(old.skippedRows == (missing.contains("skippedRows") ? nil : 3))
        #expect(old.practiceHistory == (missing.contains("practiceHistory") ? nil : data.practiceHistory))
        #expect(old.targets == data.targets && old.imported.map(\.pokemon.canonical) == data.imported.map(\.pokemon.canonical) && old.shadowCorrections.isEmpty && old.manual == data.manual)
        #expect(old.importedAt == data.importedAt && old.migration == data.migration)
        #expect(data.mastery != nil && data.flawlessLeagues == [.ultra] && data.preferences.waitsAfterAnswer)
        #expect(old.mastery == nil && old.flawlessLeagues.isEmpty && old.metSpecies.isEmpty && data.metSpecies.count == 3 && old.hasOldHistory == !missing.contains("practiceHistory"))
        var expected = data.preferences
        expected.waitsAfterAnswer = false
        if missing.contains("isOfflineOnly") { (expected.offlineOnly, expected.play) = (false, .pogodives) }
        #expect(old.preferences == expected)
        let round = perfectRound(), moves = try Shipped.moves.get()
        try await store.update { data in
            data.record(round, in: .great, moves: moves, on: Shipped.today)
            data.addManual(mon("New"))
        }
        let saved = try await container.store().load()
        #expect(saved.mastery?.bestStreak == 10 && saved.flawlessLeagues == [.great] && saved.manual.count == 2)
        #expect(saved.practiceHistory == old.practiceHistory)
    }

    /// The mark on a row that version 5 added, without which it is a shadow like any other.
    private func withoutCorrections(_ rows: Any?) -> Any? {
        (rows as? [[String: Any]])?.map { $0.filter { $0.key != "corrected" } }
    }

    /// Version 4 had no corrections of shadows.
    @Test func version4IsRead() async throws {
        let container = try Container()
        try await container.store().update { fill(&$0) }
        let data = try await container.store().load()
        guard var document = try JSONSerialization.jsonObject(with: Data(contentsOf: container.storeFile)) as? [String: Any], var fields = document["data"] as? [String: Any] else { throw CocoaError(.coderInvalidValue) }
        #expect((fields.removeValue(forKey: "corrections") as? [Any])?.count == 1)
        fields["imported"] = withoutCorrections(fields["imported"])
        (document["schemaVersion"], document["data"]) = (4, fields)
        try JSONSerialization.data(withJSONObject: document).write(to: container.storeFile)
        let store = container.store(), old = try await store.load()
        #expect(try await store.opening() == .normal)
        #expect(old.shadowCorrections.isEmpty && old.imported.count == 3 && old.imported.allSatisfy { !$0.isCorrected })
        #expect(old.metSpecies == data.metSpecies && old.mastery == data.mastery && old.manual == data.manual && old.targets == data.targets && old.preferences == data.preferences)
        // And corrected from then on.
        try await store.update { try $0.correctShadow($0.imported[0].uid) }
        #expect(try await container.store().load().imported[0].pokemon.isShadow)
    }

    /// Version 3 did not have the Pokemon that were asked about.
    @Test func version3IsRead() async throws {
        let container = try Container()
        try await container.store().update { fill(&$0) }
        let data = try await container.store().load()
        guard var document = try JSONSerialization.jsonObject(with: Data(contentsOf: container.storeFile)) as? [String: Any], var fields = document["data"] as? [String: Any] else { throw CocoaError(.coderInvalidValue) }
        #expect((fields.removeValue(forKey: "met") as? [String])?.count == 3)
        (document["schemaVersion"], document["data"]) = (3, fields)
        try JSONSerialization.data(withJSONObject: document).write(to: container.storeFile)
        let store = container.store(), old = try await store.load()
        #expect(try await store.opening() == .normal)
        #expect(old.metSpecies.isEmpty && old.mastery == data.mastery && old.flawlessLeagues == data.flawlessLeagues && old.preferences == data.preferences)
    }

    @Test func savedDataReadsBackTheSame() async throws {
        let container = try Container()
        #expect(try await container.store().opening() == .empty)
        #expect(!FileManager.default.fileExists(atPath: container.storeFolder.path))  // reading writes nothing

        let store = container.store()
        try await store.update { fill(&$0) }
        let data = try await store.load()
        #expect(data.skippedRows == 3)
        #expect(data.mastery?.items.count == 6 && data.mastery?.streak == 10 && data.flawlessLeagues == [.ultra])
        #expect(data.imported[1].isCorrected && data.imported[1].pokemon.isShadow && data.shadowCorrections.count == 1)
        #expect(data.imported[1].pokemon.level.isNaN && data.imported[2].pokemon.level == -.infinity)
        #expect(data.targets[0].spec.text == #"{"attack":0.0,"defense":143,"ivs":[[0,15,15]]}"#)
        #expect(data.manual[0].pokemon.name == "Ninetales (Alolan)" && data.manual[0].pokemon.isShadow)
        let reopened = container.store()
        #expect(try await reopened.load() == data)
        #expect(try await reopened.opening() == .normal)
    }

    @Test func deletedManualEntryCanBePutBack() {
        var data = UserData()
        for name in ["A", "B", "C"] { data.addManual(mon(name)) }
        let all = data.manual
        data.removeManual(all[1].uid)
        data.restoreManual(all[1], at: 1)
        data.restoreManual(all[1], at: 1)
        #expect(data.manual == all)
    }

    @Test func targetsHaveUniqueNames() throws {
        var data = UserData()
        let early = Date(timeIntervalSince1970: 1), late = Date(timeIntervalSince1970: 2)
        data.setTarget(species: "Azumarill", league: .great, name: "A", spec: spec, at: early)
        data.setTarget(species: "Azumarill", league: .great, name: "A", spec: .object([]), at: late)
        #expect(data.targets.count == 1 && data.targets[0].updatedAt == late && data.targets[0].spec == .object([]))
        data.setTarget(species: "Azumarill", league: .great, name: "B", spec: spec, at: early)
        let (a, b) = (data.targets[0].uid, data.targets[1].uid)
        #expect(throws: UserDataError.nameTaken) {
            try data.editTarget(b, species: "Azumarill", league: .great, name: "A", spec: spec)
        }
        try data.editTarget(b, species: "Azumarill", league: .ultra, name: "A", spec: spec, at: late)
        #expect(data.targets[1].uid == b && data.targets[1].league == .ultra && data.targets[1].updatedAt == late)
        data.removeTarget(a)
        #expect(data.targets.map(\.uid) == [b])
        #expect(throws: UserDataError.noSuchRecord) {
            try data.editTarget(a, species: "X", league: .great, name: "A", spec: spec)
        }
        // Two spellings of one letter are two names, as in the old app's file, though Swift has them equal.
        data.setTarget(species: "X", league: .great, name: "\u{E9}", spec: spec)
        data.setTarget(species: "X", league: .great, name: "e\u{301}", spec: spec)
        #expect(data.targets.count == 3)
    }

    @Test func manualEntriesAreEditedOneByOne() throws {
        var data = UserData()
        data.addManual(mon("A"))
        data.addManual(mon("A"))
        data.addManual(mon("B"))
        let uids = data.manual.map(\.uid)
        #expect(Set(uids).count == 3)
        try data.editManual(uids[1], mon("C", cp: 10))
        data.removeManual(uids[0])
        #expect(data.manual.map(\.uid) == [uids[1], uids[2]])
        #expect(data.manual.map(\.pokemon.name) == ["C", "B"])
        #expect(throws: UserDataError.noSuchRecord) { try data.editManual(uids[0], mon("D")) }
    }

    @Test func damagedFileFallsBackToThePreviousVersion() async throws {
        let container = try Container()
        let store = container.store()
        try await store.update { $0.addManual(mon("One")) }
        try await store.update { $0.addManual(mon("Two")) }
        let bad = Data("{\"format\"".utf8)
        try bad.write(to: container.storeFile)

        let second = container.store()
        #expect(try await second.opening() == .previousVersion)
        #expect(try await second.load().manual.map(\.pokemon.name) == ["One"])
        let names = try #require(try DiskFiles().names(in: container.storeFolder))
        let aside = try #require(names.first { $0.contains("unreadable") })
        #expect(try Data(contentsOf: container.storeFolder.appending(path: aside)) == bad)
        // Still there if the app stops before it saves again.
        #expect(try await container.store().load().manual.map(\.pokemon.name) == ["One"])
        try await second.update { $0.addManual(mon("Three")) }
        #expect(try await container.store().load().manual.map(\.pokemon.name) == ["One", "Three"])
    }

    @Test func nothingReadableIsLostAndNotEmpty() async throws {
        let container = try Container()
        try container.write(Data("x".utf8), to: container.storeFile)
        try container.write(Data("y".utf8), to: container.previousFile)
        #expect(try await container.store().opening() == .lost)
        // The next launch still knows.
        let store = container.store()
        #expect(try await store.opening() == .lost)
        #expect(try await store.load() == UserData())
        #expect(try DiskFiles().names(in: container.storeFolder)?.count == 2)
    }

    @Test func newerSchemaIsNeverOverwritten() async throws {
        let newer = Data(#"{"format":"gobattlekit-user-data","schemaVersion":6,"data":{"what":"ever"}}"#.utf8)
        for (other, isCurrent) in [(nil, true), (Data("bad".utf8), false)] as [(Data?, Bool)] {
            let container = try Container()
            try container.write(newer, to: isCurrent ? container.storeFile : container.previousFile)
            if let other { try container.write(other, to: container.storeFile) }
            let store = container.store()
            await #expect(throws: UserDataStore.StoreError.newerSchema(6)) { try await store.load() }
            await #expect(throws: UserDataStore.StoreError.newerSchema(6)) { try await store.update { fill(&$0) } }
            #expect(try Data(contentsOf: isCurrent ? container.storeFile : container.previousFile) == newer)
            #expect(try DiskFiles().names(in: container.storeFolder)?.count == (isCurrent ? 1 : 2))
        }

        // Also if it appears while the store is open.
        let container = try Container()
        let store = container.store()
        try await store.update { fill(&$0) }
        let data = try await store.load()
        try newer.write(to: container.storeFile)
        await #expect(throws: UserDataStore.StoreError.newerSchema(6)) { try await store.update { $0.clearImported() } }
        #expect(try Data(contentsOf: container.storeFile) == newer)
        #expect(try await store.load() == data)
        try Data("other".utf8).write(to: container.storeFile)
        await #expect(throws: UserDataStore.StoreError.changedOnDisk) { try await store.update { $0.clearImported() } }
        await #expect(throws: UserDataStore.StoreError.newerSchema(6)) { try await store.importBackup(newer) }
    }

    @Test func fileThatCannotBeReadIsNotTakenForDamaged() async throws {
        let container = try Container()
        try await container.store().update { fill(&$0) }
        let store = container.store(FaultyFiles(failing: 1, readsToo: true))
        await #expect(throws: FaultyFiles.Failure.self) { try await store.load() }
        #expect(try DiskFiles().names(in: container.storeFolder) == ["user-data.json"])
        #expect(try await store.load().manual.count == 1)  // the next try works
    }

    @Test func backupHoldsEverything() async throws {
        let container = try Container(), other = try Container()
        let store = container.store()
        try await store.update { fill(&$0) }
        let backup = try await store.exportBackup()
        let restored = other.store()
        try await restored.update { $0.addManual(mon("Gone")) }
        try await restored.importBackup(backup)
        #expect(try await restored.load() == store.load())
        #expect(try await other.store().load() == store.load())
        #expect(try await restored.exportBackup() == backup)

        // What this phone knows of its own old files stays.
        try await restored.update { $0.migration?.merged = ["user_thresholds.json": "here"] }
        try await restored.importBackup(backup)
        #expect(try await restored.load().migration?.merged == ["user_thresholds.json": "here"])

        let before = try await restored.load()
        for bad in ["", "{}", #"{"format":"other","schemaVersion":1}"#,
                    #"{"format":"gobattlekit-user-data","schemaVersion":1}"#] {
            await #expect(throws: UserDataStore.StoreError.notABackup) {
                try await restored.importBackup(Data(bad.utf8))
            }
        }
        #expect(try await restored.load() == before)
    }

    @Test func changeThatThrowsIsNotKept() async throws {
        let container = try Container()
        let store = container.store()
        try await store.update { fill(&$0) }
        let data = try await store.load()
        await #expect(throws: UserDataError.nameTaken) {
            try await store.update { data in
                data.removeManual(data.manual[0].uid)
                throw UserDataError.nameTaken
            }
        }
        await #expect(throws: UserDataError.nameTaken) {
            try await store.update({ $0.clearImported() }, check: { _, _ in throw UserDataError.nameTaken })
        }
        #expect(try await store.load() == data)
        #expect(try await container.store().load() == data)
    }

    @Test(arguments: FaultyFiles.Fault.allCases)
    func failedSaveLeavesTheOldDataOrTheNew(_ fault: FaultyFiles.Fault) async throws {
        var failures = 0
        while true {
            let container = try Container()
            try await container.store().update { $0.addManual(mon("One")) }
            try await container.store().update { $0.addManual(mon("Two")) }
            let files = FaultyFiles(failing: failures + 1, fault)
            let store = container.store(files)
            let result = await Task { try await store.update { $0.addManual(mon("Three")) } }.result
            guard files.didFail else { break }
            failures += 1

            let reopened = container.store()
            let names = try await reopened.load().manual.map(\.pokemon.name)
            #expect([["One", "Two"], ["One", "Two", "Three"]].contains(names), "\(fault) \(failures)")
            #expect(try await reopened.opening() == .normal, "\(fault) \(failures)")
            if fault == .silent && failures == 2 {
                #expect(throws: UserDataStore.StoreError.writeNotVerified) { try result.get() }
            }
            if fault == .before || fault == .torn {
                #expect(throws: (any Error).self) { try result.get() }
                #expect(names == ["One", "Two"])
                #expect(try await store.load().manual.count == 2)
            }
            try await reopened.update { $0.addManual(mon("Four")) }
            #expect(try await container.store().load().manual.map(\.pokemon.name) == names + ["Four"])
        }
        #expect(failures == 5)  // folder, new file, copy of the old, two renames
    }

    // MARK: JSON and SHA-256

    @Test func readsWhatPythonReads() throws {
        struct Case: Decodable { let text: String; let canonical: String? }
        let cases: [Case] = try golden("python_json")
        #expect(cases.count > 60)
        for c in cases {
            #expect(RawJSON(Data(c.text.utf8))?.canonical == c.canonical, "\(c.text)")
        }
    }

    @Test func oddJSON() throws {
        #expect(RawJSON(Data([0x22, 0xFF, 0x22])) == nil)
        #expect(RawJSON(Data(String(repeating: "[", count: 1_000_000).utf8)) == nil)
        var replaced = false
        #expect(RawJSON(Data(#""a\ud83d""#.utf8), replacedCharacters: &replaced)?.text == #""a\ufffd""#)
        #expect(replaced)
        #expect(RawJSON(Data(#""\ufffd""#.utf8), replacedCharacters: &replaced) != nil && !replaced)
        let value = try #require(RawJSON(Data(#"{"b":1.50,"a":true}"#.utf8)))
        #expect(value.text == #"{"b":1.50,"a":true}"# && value.canonical == #"{"a":true,"b":1.50}"#)
        #expect(value["b"]?.double == 1.5 && value["c"] == nil)
        #expect(value.pythonEquals(RawJSON(Data(#"{"a":1,"b":1.5}"#.utf8))!))
        #expect(!value.pythonEquals(RawJSON(Data(#"{"a":1}"#.utf8))!))
    }

    @Test func sha256MatchesPython() throws {
        #expect(sha256(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        // hashlib on b"a" * n, around the lengths where the padding needs another block.
        for (count, start) in [(55, "9f4390f8d30c2dd9"), (56, "b35439a4ac6f0948"), (63, "7d3e74a05d7db15b"),
                               (64, "ffe054fe7ae0cb6d"), (119, "31eba51c313a5c08"), (120, "2f3d335432c70b58")] {
            #expect(sha256(Data(repeating: 0x61, count: count)).hasPrefix(start), "\(count)")
        }
    }
}
