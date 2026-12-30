@testable import BattleCore
import Foundation
import Testing

@Suite struct TargetLibraryTests {
    private static let table = try! gopvpsimSpecies()
    private static let dex = DexNumbers(gamemaster: try! goldenData("gopvpsim_gamemaster"), species: table)!
    private static let bundled = BundledTargets(species: table)!
    private var table: SpeciesTable { Self.table }

    private func own(_ species: String, _ name: String, _ spec: String, _ league: League = .great) -> UserTarget {
        UserTarget(updatedAt: Date(timeIntervalSince1970: 0), species: species, league: league, name: name, spec: RawJSON(spec)!)
    }

    private func library(_ own: [UserTarget] = [], _ change: (inout Preferences) -> Void = { _ in }) -> TargetLibrary {
        var preferences = Preferences()
        change(&preferences)
        return TargetLibrary(species: table, dex: Self.dex, bundled: Self.bundled, own: own, preferences: preferences,
                             gamemasterHash: Self.bundled.vintages[.great]!.gamemasterHash)
    }

    private func id(_ text: String) -> SpeciesID { SpeciesID(rawValue: text) }

    // MARK: The list

    /// The number that every row shows is the number of spreads that a target's own page lists.
    @Test(arguments: League.allCases) func countsAreTheSpreads(league: League) throws {
        let library = library()
        let targets = library.targets(in: league)
        #expect(targets.count == (league == .great ? 234 : 3))
        for target in targets {
            let detail = try #require(library.detail(target.ref))
            #expect(detail.spreads.count == target.qualifying, "\(target.speciesName) \(target.storedName)")
            #expect(detail.spreads.map(\.rank) == detail.spreads.map(\.rank).sorted())
            #expect(target.rarity?.contains("4096") == true)
        }
    }

    @Test func saysPlainlyHowFewQualify() throws {
        let library = library()
        let few = try #require(library.target(.bundled(id("tinkaton"), .great, name: "Gen bulk 145.10")))
        #expect(few.rarity == "Strict: only 1 of 4096 IV spreads meets it.")
        #expect(few.checked.name == "Defense 145.10" && few.storedName == "Gen bulk 145.10")
        #expect(library.target(.bundled(id("tinkaton"), .great, name: "Gen bulk 143.72"))?.rarity
                == "Strict: only 26 of 4096 IV spreads meet it.")
        let person = try #require(library.target(.bundled(id("florges"), .ultra, name: "Inadequance")))
        #expect(person.rarity == "Only 3 of 4096 IV spreads meet it." && person.label?.dated == "2026-06 or earlier")
    }

    /// The short forms say what the sentences say.
    @Test func pills() throws {
        let library = library([own("Medicham", "All", #"{"attack": 100, "defense": 130.5, "stamina": 138, "onlytop": 20}"#), own("Medicham", "Listed", #"{"ivs": [[7,15,13],[6,15,14]]}"#),
                               own("Medicham", "Any", "{}"), own("Medicham", "Bad", #"{"attack": "x"}"#)])
        let mine = Dictionary(uniqueKeysWithValues: library.targets(in: .great).filter(\.isMine).map { ($0.storedName, $0.checked.pills) })
        #expect(mine["All"] == ["Atk 100.00+", "Def 130.50+", "HP 138+", "IV rank 20 or better"])
        #expect(mine["Listed"] == ["7/15/13", "6/15/14"] && mine["Any"] == ["Any IVs"] && mine["Bad"] == .some(nil))
        for target in library.targets(in: .ultra) + library.targets(in: .great) { #expect(target.checked.pills?.isEmpty != true) }
    }

    /// Over the list: how many targets a copy meets, never of those that nothing can be checked against.
    @Test func targetsMet() throws {
        let own = [own("Azumarill", "Any", #"{"attack": 1}"#), own("Azumarill", "Never", #"{"attack": 999}"#), own("Azumarill", "Bad", #"{"attack": "x"}"#),
                   own("Gyarados", "Not owned", #"{"attack": 1}"#), own("Nobody", "Unknown", #"{"attack": 1}"#)]
        let library = library(own) { $0.showGeneratedTargets = false }
        func met(_ copies: [OwnedCopy]) -> TargetsMet {
            let engine = VerdictEngine(species: table, dex: Self.dex, league: .great, bestBuddy: false, sources: [TargetSource(user: own, species: table)])
            return TargetsMet(library.targets(in: .great), in: engine.box(copies))
        }
        func copy(_ ivs: IVs, level: Double = 20, cp: Int = 500) -> OwnedCopy { 
            OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Azumarill", cp: cp, ivs: ivs, level: level, gender: nil))
        }
        let one = met([copy(IVs(0, 15, 15)!)])
        #expect(one.figure == "1 of 3" && one.text == "targets met by a Pokemon of yours" && one.doubt == "2 targets cannot be checked")
        #expect(one.sentence(.mine(own[0].uid)) == "Met by 0/15/15" && one.sentence(.mine(own[1].uid)) == nil)
        #expect(met([]).figure == "0 of 3")
        #expect(met((0..<5).map { copy(IVs(0, 15, $0)!) }).sentence(.mine(own[0].uid))?.hasSuffix(" and 3 more") == true)
        let unsure = met([copy(IVs(0, 15, 15)!, level: .nan, cp: 0)])
        #expect(unsure.met == 0 && unsure.doubt == "1 more if a copy still fits the CP limit; 2 targets cannot be checked")
    }

    /// The labels count at level 50, so they must not be used at 51.
    @Test func countsFollowTheLevelCap() throws {
        let library = library { $0.bestBuddy = true }
        let ref = TargetRef.bundled(id("medicham"), .great, name: try #require(
            Self.bundled.targets[id("medicham")]?.items(in: .great)?.first?.name))
        let target = try #require(library.target(ref))
        #expect(target.maxLevel == 51)
        #expect(target.qualifying == library.detail(ref)?.spreads.count)
    }

    /// With other game data, the count beside a target is the number of spreads listed under it, not what the label says.
    @Test func countsFollowTheGameData() throws {
        let text = String(decoding: try goldenData("gopvpsim_gamemaster"), as: UTF8.self)
        let entry = try #require(text.firstRange(of: /"speciesId"\s*:\s*"medicham"/)), entryEnd = text.index(entry.upperBound, offsetBy: 2000, limitedBy: text.endIndex)!
        let attack = try #require(text[entry.upperBound..<entryEnd].firstRange(of: /"atk"\s*:\s*121/))
        let changed = Data(text.replacingCharacters(in: attack, with: "\"atk\": 124").utf8)
        let newer = try #require(SpeciesTable(gamemaster: changed)), medicham = id("medicham")
        #expect(newer[medicham]?.base.attack == 124)
        let library = TargetLibrary(species: newer, dex: Self.dex, bundled: try #require(BundledTargets(species: newer)), own: [],
                                    preferences: Preferences(), gamemasterHash: "newer", changed: [medicham])
        let ref = TargetRef.bundled(medicham, .great, name: "Gen attack 114.28"), detail = try #require(library.detail(ref))
        #expect(detail.target.label?.qualifying == 21 && detail.spreads.count == 193)
        #expect(detail.target.rarity == "Strict: 193 of 4096 IV spreads meet it.")
        #expect(library.targets(in: .great).first { $0.ref == ref }?.qualifying == 193)
        #expect(detail.target.warning == "It may be out of date: the stats or types of Medicham have changed since.")
        #expect(library.target(.bundled(id("tinkaton"), .great, name: "Gen bulk 145.10"))?.warning == nil)
        #expect(self.library().target(ref)?.warning == nil)
        #expect(self.library().target(.bundled(id("florges"), .ultra, name: "Inadequance"))?.warning == "It may be out of date: moves have changed since.")
    }

    @Test func ownTargetsAreNeverLeftOut() throws {
        let targets = [own("Medicham", "a", #"{"defense": 137.5}"#), own("Nobody", "b", "{}"), own("Medicham", "bad", #"{"attack": "x"}"#),
                       own("Medicham", "sim", #"{"defense": 130, "class": "generated"}"#), own("Medicham", "ultra", "{}", .ultra)]
        let on = library(targets).targets(in: .great).filter(\.isMine)
        #expect(on.map(\.storedName) == ["a", "bad", "sim", "b"])
        #expect(on.map(\.use) == [.checked, .checked, .checked, .unknownSpecies])
        #expect(on[1].qualifying == nil && on[1].checked.target == nil && on[1].shared == nil && on[3].qualifying == nil)

        let off = library(targets) { $0.showGeneratedTargets = false }.targets(in: .great)
        #expect(off.map(\.storedName) == ["a", "bad", "sim", "b"])  // no bundled Great target is hand-written
        #expect(off.map(\.use) == [.checked, .checked, .hidden, .unknownSpecies])
    }

    /// Every target that a verdict names can be opened, and is the same one.
    @Test(arguments: League.allCases) func targetsOfVerdictsAreFound(league: League) throws {
        let own = [own("Medicham", "a", #"{"defense": 137.5}"#), own("Medicham", "a", #"{"defense": 1}"#, .ultra),
                   own("Medicham (Shadow)", "a", #"{"defense": 2}"#), own("Medicham", "bad", #"{"attack": "x"}"#)]
        let library = library(own)
        let engine = library.engine(league, [TargetSource(user: own, species: Self.table), TargetSource(Self.bundled)])
        for id in engine.speciesWithTargets {
            for checked in engine.targets(for: id) {
                let ref = try #require(library.ref(of: checked, for: id, in: league))
                let found = try #require(library.target(ref))
                #expect(found.checked.id == checked.id && found.checked.target == checked.target)
                #expect(found.species?.id == id && found.league == league)
                if case .mine = ref { #expect(self.library().ref(of: checked, for: id, in: league) == nil) }
            }
        }
    }

    @Test func filters() {
        let all = library([own("Medicham", "sim", #"{"class": "generated"}"#, .ultra)]).targets(in: .ultra)
        func names(_ filter: TargetFilter) -> [String] { all.filter(filter.includes).map(\.storedName) }
        #expect(names(.all).count == 4)
        #expect(names(.mine) == ["sim"] && names(.simulated) == ["sim"])
        #expect(names(.handwritten).count == 3)
    }

    // MARK: One target

    @Test func searchNotes() throws {
        let library = library()
        func notes(_ species: String) throws -> [String] {
            let name = try #require(Self.bundled.targets[id(species)]?.items(in: .great)?.first?.name)
            return try #require(library.detail(.bundled(id(species), .great, name: name))).searchNotes
        }
        #expect(try notes("stunfisk_galarian") == ["This string ignores the form, so it also finds Stunfisk."])
        #expect(try notes("medicham") == ["This string finds the whole evolution family, so also Meditite."])
        #expect(try notes("altaria_shadow") == ["This string finds the whole evolution family, so also Swablu (Shadow)."])
        #expect(try notes("wartortle") == ["This string also finds shadow Wartortle, whose stats differ.",
                                           "This string finds the whole evolution family, so also Blastoise and Squirtle."])
    }

    @Test func noLinkForListedSpreads() throws {
        let library = library()
        #expect(library.detail(.bundled(id("florges"), .ultra, name: "Inadequance"))?.link == nil)
        #expect(library.detail(.bundled(id("tinkaton"), .great, name: "Gen bulk 145.10"))?.link != nil)
    }

    /// Every simulated target is named after the one stat that it asks for, and its description is in plain words.
    @Test func simulatedTargetsInPlainWords() {
        let targets = League.allCases.flatMap { library().targets(in: $0) }.filter { $0.checked.provenance == .generated }
        #expect(targets.count > 200)
        for target in targets {
            guard let asked = target.checked.target else { Issue.record("\(target.storedName)"); continue }
            #expect(target.checked.name.hasPrefix("Defense ") == (asked.attack == 0 && asked.stamina == 0 && asked.defense > 0), "\(target.storedName)")
            #expect(target.checked.name.hasPrefix("Defense ") || target.checked.name.hasPrefix("Attack "))
            // "Bulk", as they used to be called, still finds them.
            #expect(target.checked.searchName.contains("Bulk ") == target.checked.name.hasPrefix("Defense "))
            if let summary = asked.summary { #expect(!table.tidied(summary).contains(/bulkpoint|breakpoint|CMP/), "\(summary)") }
        }
        // One that asks for more keeps a truthful name.
        let more = Target(stored: .object([.init(key: "defense", value: .number("145.1")), .init(key: "stamina", value: .number("120"))]))
        #expect(VerdictEngine.shownName("Gen bulk 145.10", more) == "Bulk 145.10")
    }

    @Test func tidiesOnlySimulatedDescriptions() {
        #expect(table.tidied("Clears strongest in-range bulkpoints vs altaria shadow, corsola galarian, azumarill +37 more.")
                == "With this much Defense, at least one attack of each of these does 1 less damage per hit: Altaria (Shadow), Corsola (Galarian), Azumarill, and 37 more. "
                + "That can change a battle, but does not win it by itself.")
        #expect(table.tidied("Clears strongest in-range breakpoints/CMP vs quagsire, azumarill +2 more.")
                == "With this much Attack, at least one of your attacks does 1 more damage per hit to each of these, or you win charge-move ties against it: "
                + "Quagsire, Azumarill, and 2 more. That can change a battle, but does not win it by itself.")
        #expect(table.tidied("Clears x vs quagsire.") == "Clears x vs Quagsire.")
        for text in ["Beats Azumarill vs all.", "", "vs a +3 more"] { #expect(table.tidied(text) == text) }
    }

    // MARK: The form

    @Test func writesATarget() throws {
        var draft = TargetDraft(league: .great)
        #expect(Set(draft.problems(in: table).keys) == [.species, .name])
        draft.species = "Medicham"
        draft.name = " Mine\n"
        draft.attack = "105,5"
        draft.hp = "0"
        draft.onlyTop = "20"
        draft.ivs = "0/15/15 , 1/14/15;2/13/14"
        #expect(draft.problems(in: table).isEmpty)
        #expect(draft.trimmedName == "Mine")
        #expect(draft.spec == RawJSON(#"{"attack": 105.5, "defense": 0, "stamina": 0, "onlytop": 20, "ivs": [[0,15,15],[1,14,15],[2,13,14]]}"#))
    }

    @Test func rejectsWhatCannotBeRead() {
        for (field, text) in [(\TargetDraft.attack, "1e5"), (\.attack, "-1"), (\.defense, "1.2.3"), (\.hp, "10.5"), (\.hp, "nan"),
                              (\.onlyTop, "ten"), (\.ivs, "16/0/0"), (\.ivs, "1/2"), (\.ivs, "1/2/3/4"), (\.ivs, "/1/2"),
                              (\.ivs, "1//2")] as [(WritableKeyPath<TargetDraft, String>, String)] {
            var draft = TargetDraft(league: .great, species: "Medicham")
            draft.name = "x"
            draft[keyPath: field] = text
            #expect(draft.spec == nil && draft.problems(in: table).count == 1, "\(text)")
        }
    }

    /// Opening a target and saving it changes nothing, whatever it holds.
    @Test func editingKeepsEverything() throws {
        for spec in [#"{"attack": 0, "defense": 0, "stamina": 0, "ivs": [[0,14,15],[0,15,3]]}"#,
                     #"{"attack": 105.33, "defense": 137.5, "stamina": 120, "onlytop": 50, "class": "generated", "source": "s", "future": [1, 2], "desc": "d"}"#] {
            let draft = TargetDraft(editing: own("Medicham", "x", spec))
            let saved = try #require(draft.spec)
            #expect(saved.canonical == RawJSON(spec)!.canonical)
        }
    }

    @Test func changedNumbersAreNoLongerSimulated() throws {
        var draft = TargetDraft(editing: own("Medicham", "x", #"{"defense": 137.5, "class": "generated", "source": "s"}"#))
        draft.notes = "n"
        #expect(draft.target?.targetClass == .generated)
        draft.defense = "120"
        #expect(draft.target?.targetClass == nil && draft.target?.source == "s")
    }

    @Test func copiesKeepListedSpreads() throws {
        let library = library([own("Medicham", "x", #"{"ivs": [[0,14,15]], "extra": 1}"#)])
        let mine = try #require(library.targets(in: .great).first { $0.isMine })
        let copy = TargetDraft(copying: mine, credit: nil, taken: ["x", "x copy"])
        #expect(copy.name == "x copy 2" && copy.target?.ivs == [IVs(0, 14, 15)!] && copy.spec?["extra"] != nil)

        let bundled = try #require(library.target(.bundled(id("florges"), .ultra, name: "Inadequance")))
        let other = TargetDraft(copying: bundled, credit: "from the app", taken: [])
        #expect(other.name == "Inadequance" && other.target?.ivs?.count == 3 && other.source == "from the app")
        #expect(other.league == .ultra && other.species == "Florges")

        let simulated = try #require(library.target(.bundled(id("tinkaton"), .great, name: "Gen bulk 145.10")))
        #expect(TargetDraft(copying: simulated, credit: "c", taken: []).target?.targetClass == nil)
    }

    @Test func previewCountsAndReach() throws {
        let library = library()
        var draft = TargetDraft(league: .great, species: "Tinkaton")
        #expect(library.preview(draft)?.qualifying == 4096)
        draft.defense = "145.1"
        let preview = try #require(library.preview(draft))
        #expect(preview.sentence == "Only 1 of 4096 IV spreads meets it." && preview.asks == "Defense 145.10 or more.")
        let reach = try #require(preview.reach[.defense])
        #expect(reach.contains(145.1) && !reach.contains(146))
        draft.defense = "146"
        #expect(library.preview(draft)?.sentence == "No IV spread meets it at level 50.")
        #expect(library.preview(draft)?.reach[.defense] == reach)
        draft.defense = "x"
        #expect(library.preview(draft) == nil)
    }

    @Test func clash() {
        let target = own("Medicham", "x", "{}")
        let library = library([target])
        var draft = TargetDraft(league: .great, species: "Medicham")
        draft.name = "x "
        #expect(library.clash(with: draft, editing: nil)?.uid == target.uid)
        #expect(library.clash(with: draft, editing: target.uid) == nil)
        draft.league = .ultra
        #expect(library.clash(with: draft, editing: nil) == nil)
    }

    // MARK: Sharing

    @Test func importSaysWhatItWouldDo() throws {
        let library = library([own("Medicham", "old", #"{"defense": 137.5}"#), own("Medicham", "same", #"{"defense": 130}"#)])
        let items = try library.readImport(#"""
            {"Medicham": {"Great": {"old": {"defense": 138}, "same": {"defense": 130.0}, "new": {"ivs": [[0,15,15]]}}},
             "medicham": {"Great": {"x": {"attack": 1}}}, "Missingno": {"Ultra": {"y": {"attack": 1}}}}
            """#)
        #expect(items.count == 5)
        guard case .replaces(let before) = items[0].outcome else { Issue.record(); return }
        #expect(before.asks == "Defense 137.50 or more.")
        #expect(items[1].outcome == .unchanged && items[2].outcome == .new && items[2].qualifying == 1)
        #expect(items[3].outcome == .rejected("The game data in this app has no Pokemon called \"medicham\". Did you mean \"Medicham\"?"))
        #expect(items[4].outcome == .rejected("The game data in this app has no Pokemon called \"Missingno\"."))
        #expect(items[4].qualifying == nil)
    }

    @Test func severalTextsAtOnce() throws {
        let first = SharedTarget(species: "Medicham", league: .great, name: "a", target: Target(attack: 105))
        let second = SharedTarget(species: "Azumarill", league: .ultra, name: "b", target: Target(ivs: [IVs(0, 15, 15)!]))
        let items = try library().readImport("\n" + first.text + "\n\n" + second.text + "\n" + first.text)
        #expect(items.prefix(2).map(\.shared) == [first, second])
        #expect(items[2].outcome == .rejected("The text has two targets by this name. Only the first can be added."))
    }

    @Test func strict() {
        for text in ["", "  ", "hello", #"{"Medicham": {"Great": {"x": {"atack": 1}}}}"#, "GoBattleKit Threshold v2\nSpecies: Medicham"] {
            #expect(throws: TargetImportError.self) { try library().readImport(text) }
        }
    }

    /// What goes out comes back in, but for the notes.
    @Test func everyBundledTargetCanBeShared() throws {
        let library = library()
        for league in League.allCases {
            for target in library.targets(in: league) {
                let shared = try #require(target.shared)
                let items = try library.readImport(shared.text)
                let item = try #require(items.first)
                #expect(item.shared.species == target.speciesName && item.shared.name == target.storedName)
                #expect(item.outcome == .new && item.qualifying == target.qualifying)
            }
        }
    }
}
