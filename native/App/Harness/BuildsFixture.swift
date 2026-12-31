#if DEBUG
import BattleCore
import Foundation

/// One species for each state of the Pokemon page. Made up; nobody's real data.
let buildsFixture: [(species: String, copies: [String])] = [
    // Twelve copies, one of each place among the builds, with and without a strict floor met.
    ("Quagsire", ["0/14/6@20", "1/15/8@18", "0/13/0@21", "2/13/7@20", "5/5/13@15", "4/4/11@22", "15/1/0@20", "10/13/15@24",
                  "5/11/13@20", "13/13/5@19.5", "2/4/14@20"]),
    ("Wooper", ["12/1/8@23"]),
    // A tie, and others behind it.
    ("Azumarill", ["1/14/11@20", "1/14/12@30", "15/0/14@20", "12/10/9@25"]),
    // One copy, already at its level.
    ("Lapras", ["0/10/11@22"]),
    // Nobody in a build.
    ("Clodsire", ["10/13/3@20", "7/3/8@20", "12/14/4@25"]),
    // Too high, all or some.
    ("Corviknight", ["15/15/15@35", "10/10/10@30"]),
    ("Stunfisk (Galarian)", ["0/15/11@20", "12/7/10@35", "7/3/3@40"]),
    // A best buddy at level 51.
    // As Sableye (Mega) the first two are over 1500 CP, so the game lowers them. A shadow cannot Mega Evolve.
    ("Sableye", ["0/14/11@51", "1/14/14@40", "14/3/8@25", "4/15/14@20"]),
    ("Sableye (Shadow)", ["2/15/13@20"]),
    // Nothing published in Great League; stat floors only in Ultra League.
    ("Gyarados", ["0/2/5@12.5", "8/5/7@8"]),
    ("Baxcalibur", ["1/15/15@25", "8/12/3@20"]),
    // Builds in Ultra League: in two of them, near one, in none. Florges is over 2500 CP.
    ("Talonflame", ["1/14/15@30", "10/8/11@25", "12/13/13@25", "6/12/12@28"]),
    ("Fletchling", ["2/15/13@20"]),
    ("Florges", ["15/15/15@30", "10/12/13@35"]),
]

extension Fixture {
    /// 1 Lapras, 2 Azumarill, 27 Sableye and 620 Tinkatink, 20 of them evolved. IVs and levels are from a fixed sequence, so many
    /// Tinkatink share theirs.
    func fillMany(_ store: UserDataStore, at date: Date) async throws {
        let table = try GameData.bundledOnly().species
        var csv = "Name,Form,Gender,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky\n"
        var state: UInt64 = 7
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        for (name, count) in [("Lapras", 1), ("Azumarill", 2), ("Sableye", 27), ("Tinkaton", 20), ("Tinkatink", 600)] {
            let base = table[table.id(named: name)!]!.base
            for _ in 0..<count {
                let ivs = IVs(next(16), next(16), next(16))!, level = CPMultiplier.table[name == "Tinkaton" ? 20 + next(18) : 2 * next(24)]
                csv += "\(name),Normal,,\(IVMath.cp(base, ivs, at: level)),\(ivs.attack),\(ivs.defense),\(ivs.stamina),\(level.level),0,\(next(30) == 0 ? 1 : 0)\n"
            }
        }
        let pokemon = PokeGenieCSV(Data(csv.utf8))!.pokemon
        try await store.update { $0.replaceImported(with: pokemon, at: date) }
    }

    func fillBuilds(_ store: UserDataStore, at date: Date) async throws {
        let table = try GameData.bundledOnly().species
        var csv = "Name,Form,Gender,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky\n"
        for (name, copies) in buildsFixture {
            let base = table[table.id(named: name)!]!.base
            let isShadow = name.hasSuffix(" (Shadow)")
            let parts = name.replacing(" (Shadow)", with: "").split(separator: "(").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " )")) }
            for copy in copies {
                let sides = copy.split(separator: "@"), numbers = sides[0].split(separator: "/").map { Int($0)! }
                let ivs = IVs(numbers[0], numbers[1], numbers[2])!, level = CPMultiplier.table.first { $0.level == Double(sides[1])! }!
                csv += "\(parts[0]),\(parts.count > 1 ? parts[1] : "Normal"),,\(IVMath.cp(base, ivs, at: level)),\(numbers[0]),\(numbers[1]),\(numbers[2]),\(level.level),\(isShadow ? 1 : 0),0\n"
            }
        }
        let pokemon = PokeGenieCSV(Data(csv.utf8))!.pokemon
        try await store.update { data in
            data.replaceImported(with: pokemon, at: date)
            // Typed in without a CP, so without a level.
            data.addManual(OwnedPokemon(species: "Jellicent", cp: 0, ivs: IVs(1, 15, 12)!, level: .nan), at: date)
            data.addManual(OwnedPokemon(species: "Jellicent", cp: 1080, ivs: IVs(9, 11, 12)!, level: 19), at: date)
        }
    }
}
#endif
