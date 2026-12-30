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
    /// `box`, and more targets of the user's own: see TargetsFixture.swift.
    case targets

    var environment: AppEnvironment {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fixture-\(rawValue)")
        return AppEnvironment(folder: { folder }) { store in
            // The store reads nothing before its first call, which is below.
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            try await self.fill(store)
        }
    }

    private func fill(_ store: UserDataStore) async throws {
        let date = Date(timeIntervalSince1970: 1_798_500_000)  // 28 December 2026
        switch self {
        case .empty: break
        case .box:
            try await store.update { data in
                data.replaceImported(with: PokeGenieCSV(Data(boxFixtureCSV.utf8))!.pokemon, at: date)
                data.addManual(OwnedPokemon(species: "Medicham", cp: 1431, ivs: IVs(7, 15, 13)!, level: 47), at: date)
                data.addManual(OwnedPokemon(species: "Jellicent", cp: 1080, ivs: IVs(1, 15, 12)!, level: 19), at: date)
                data.addManual(OwnedPokemon(species: "Lapras", cp: 1290, ivs: IVs(10, 11, 15)!, level: 19.5), at: date)
                data.setTarget(species: "Medicham", league: .great, name: "My bulky one",
                               spec: RawJSON(#"{"attack": 105, "defense": 137.5, "stamina": 0}"#)!, at: date)
            }
        case .targets:
            try await Fixture.box.fill(store)
            try await store.update { $0.targets += try targetsFixture() }
        case .big:
            let species = try GameData.load().species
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
            try await store.update { $0.replaceImported(with: pokemon, at: date) }
        }
    }
}
#endif
