import Foundation

/// Moves by gamemaster id, such as `ICE_BEAM`.
public struct DiveMoveset: Hashable, Sendable {
    public let fast: String
    public let charged: [String]

    init(fast: String, charged: [String]) {
        self.fast = fast
        self.charged = charged
    }

    /// From "BUBBLE / HYDRO_PUMP, ICE_BEAM".
    init(label: String) {
        let sides = label.split(separator: "/", maxSplits: 1).map(String.init)
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespaces) }
        fast = sides.first.map(trim) ?? ""
        charged = sides.dropFirst().flatMap { $0.split(separator: ",").map { trim(String($0)) } }
    }
}

/// How both sides play: when they shield, bait and throw.
public struct DivePlay: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let pvpoke = DivePlay(rawValue: "pvpoke")
    /// PoGoDives' own strategy.
    public static let pogodives = DivePlay(rawValue: "pogodives")
}

/// Which IVs the opponents have.
public struct DiveOpponentIVs: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// PvPoke's default IVs.
    public static let pvpokeDefault = DiveOpponentIVs(rawValue: "pvpoke")
    public static let rankOne = DiveOpponentIVs(rawValue: "rank1")
}

/// The assumptions a set of battles was simulated under, apart from the play.
public struct DiveSetting: Hashable, Sendable {
    public let opponentIVs: DiveOpponentIVs
    /// Whether the dive's own Pokemon baits shields.
    public let baits: Bool

    public init(opponentIVs: DiveOpponentIVs, baits: Bool) {
        self.opponentIVs = opponentIVs
        self.baits = baits
    }

    /// What pogodives.com shows first.
    public static let standard = DiveSetting(opponentIVs: .pvpokeDefault, baits: true)
}

/// Shields each side starts with.
public struct DiveShields: Hashable, Sendable {
    public let own: Int
    public let opponent: Int

    public init(own: Int, opponent: Int) {
        self.own = own
        self.opponent = opponent
    }

    /// Such as "1v2", own shields first.
    public var label: String { "\(own)v\(opponent)" }
}

/// How one battle ends for the dive's own Pokemon.
public enum DiveOutcome: Int, Comparable, Sendable {
    case loss, tie, win

    public static func < (a: DiveOutcome, b: DiveOutcome) -> Bool { a.rawValue < b.rawValue }
}

/// One IV spread of the dive's species, at the highest level that fits under the caps.
public struct DiveSpread: Hashable, Sendable {
    public let ivs: IVs
    public let level: Double
    public let cp: Int
    /// As in battle: a shadow's bonus and penalty are in.
    public let stats: StatTriple
    /// Attack without the shadow bonus, which decides who throws first when both throw a charged move.
    public let unshadowedAttack: Double
    /// By stat product; 1 is best.
    public let rank: Int
}

/// One opponent of a dive.
public struct DiveOpponent: Hashable, Sendable {
    public struct Spread: Hashable, Sendable {
        public let ivs: IVs
        public let level: Double
        public let cp: Int
        public let stats: StatTriple
        public let unshadowedAttack: Double
    }

    /// Unique in a file, and the only thing to join files on: their order can differ.
    /// Usually the species' display name, but a second moveset of one species has a name of its own.
    public let name: String
    /// Without " (Shadow)".
    public let species: String
    public let isShadow: Bool
    /// Its attack can change in battle, like Aegislash's.
    public let changesForm: Bool
    public let moveset: DiveMoveset
    public let spreads: [DiveOpponentIVs: Spread]
}

/// A decoded CORE file: every IV spread of one species with one moveset, and how each does against every
/// opponent in every shield scenario.
///
/// It takes about 5 MB of memory. To look at many files, take what is needed from one (such as a
/// `DiveComparison`) before decoding the next.
///
/// Spec and reference: gopvpsim's docs/meta_export_format.md and `read_core` in scripts/meta_export.py.
public struct DiveCore: Sendable {
    public let league: League
    public let cup: String?
    /// Without " (Shadow)". `SpeciesTable.id(species:shadow:)` gives the id.
    public let species: String
    public let isShadow: Bool
    /// Its attack can change in battle, like Aegislash's.
    public let changesForm: Bool
    public let movesetIndex: Int
    public let moveset: DiveMoveset
    public let levelCap: DiveLevelCap
    public let stamps: DiveStamps
    /// In the file's order, which means nothing.
    public let opponents: [DiveOpponent]
    public let shields: [DiveShields]
    /// The play that pogodives.com shows first.
    public let defaultPlay: DivePlay
    /// In the file's order. Normally all 4096; fewer when the dive had an IV floor.
    public let spreads: [DiveSpread]
    /// The spread with the highest stat product. Nil if an IV floor left it out.
    public let rankOne: IVs?

    private let modes: [(play: DivePlay, setting: DiveSetting)]
    /// Indexed by `IVs.index`.
    private let rows: [Int?]
    /// Bits [opponent][shields][win, not loss][mode][spread].
    private let outcomes: [UInt8]

    /// Decodes off the caller's actor.
    @concurrent
    public static func decode(_ data: Data, publishedAs file: DiveFile? = nil) async throws(PgdxError) -> DiveCore {
        try DiveCore(data, publishedAs: file)
    }

    /// Only whom it was simulated against, from the header: far faster than the whole file.
    public static func opponents(in data: Data, publishedAs file: DiveFile) throws(PgdxError) -> [DiveOpponent] {
        let container = try PgdxContainer(data, headerOnly: true)
        if file.byteCount != data.count || file.headerCRC != container.headerCRC { throw .notAsPublished }
        let header: Header
        do { header = try JSONDecoder().decode(Header.self, from: container.headerJSON) } catch { throw .badHeader("\(error)") }
        let opponents = header.opponents.compactMap(\.decoded)
        guard opponents.count == header.opponents.count else { throw .inconsistent("an opponent") }
        return opponents
    }

    /// With `file`, also checks that this is the file the manifest lists. Takes some milliseconds.
    public init(_ data: Data, publishedAs file: DiveFile? = nil) throws(PgdxError) {
        let container = try PgdxContainer(data)
        if let file, file.byteCount != data.count || file.headerCRC != container.headerCRC { throw .notAsPublished }
        guard container.format == "pgdx-core", container.version == 2 else {
            throw .unsupportedFormat(container.format, version: container.version)
        }
        try container.require(["atk_iv", "def_iv", "hp_iv", "level_x2", "cp", "hp", "atk", "def", "raw_atk", "sp_rank"]
            .map { "spread." + $0 } + ["outcomes", "ref_scores"])
        let header: Header
        do { header = try JSONDecoder().decode(Header.self, from: container.headerJSON) } catch {
            throw .badHeader("\(error)")
        }

        guard let league = League(rawValue: header.league) else { throw .inconsistent("league \(header.league)") }
        guard let levelCap = DiveLevelCap(rawValue: header.level_cap.variant) else {
            throw .inconsistent("level cap \(header.level_cap.variant)")
        }
        self.league = league
        self.levelCap = levelCap
        cup = header.cup
        species = header.species
        isShadow = header.shadow
        changesForm = header.focal.form_change
        movesetIndex = header.moveset.index
        moveset = DiveMoveset(label: header.moveset.label)
        stamps = DiveStamps(engineHash: header.stamps.engine_hash, gamemasterHash: header.stamps.gamemaster_hash)
        defaultPlay = DivePlay(rawValue: header.default_policy)
        shields = header.scenarios.map { DiveShields(own: $0.focal_shields, opponent: $0.opponent_shields) }
        modes = header.modes.map {
            (DivePlay(rawValue: $0.policy ?? "pvpoke"),
             DiveSetting(opponentIVs: DiveOpponentIVs(rawValue: $0.opp_iv_setting), baits: $0.focal_baits))
        }

        let count = header.n_spreads
        guard count > 0, header.n_modes == modes.count, header.n_scenarios == shields.count,
              header.n_opponents == header.opponents.count,
              header.opponent_names == header.opponents.map(\.name)
        else { throw .inconsistent("counts") }
        guard header.modes.map(\.index) == Array(modes.indices),
              header.scenarios.map(\.index) == Array(shields.indices)
        else { throw .inconsistent("indices") }
        guard Set(header.opponent_names).count == header.n_opponents, Set(shields).count == shields.count,
              Set(modes.map { [$0.play.rawValue, $0.setting.opponentIVs.rawValue, "\($0.setting.baits)"] }).count
                == modes.count
        else { throw .inconsistent("repeated opponent, scenario or mode") }

        var opponents: [DiveOpponent] = []
        for opponent in header.opponents {
            guard let decoded = opponent.decoded,
                  modes.allSatisfy({ decoded.spreads[$0.setting.opponentIVs] != nil })
            else { throw .inconsistent("opponent \(opponent.name)") }
            opponents.append(decoded)
        }
        self.opponents = opponents

        func column(_ name: String) throws(PgdxError) -> [Int] {
            try container.integers("spread." + name, "u8", shape: [count], as: UInt8.self)
        }
        func wideColumn(_ name: String) throws(PgdxError) -> [Int] {
            try container.integers("spread." + name, "u16", shape: [count], as: UInt16.self)
        }
        let attackIV = try column("atk_iv"), defenseIV = try column("def_iv"), staminaIV = try column("hp_iv")
        let doubleLevel = try column("level_x2")
        let cp = try wideColumn("cp"), stamina = try wideColumn("hp"), rank = try wideColumn("sp_rank")
        let attack = try container.doubles("spread.atk", shape: [count])
        let defense = try container.doubles("spread.def", shape: [count])
        let unshadowedAttack = try container.doubles("spread.raw_atk", shape: [count])

        var spreads: [DiveSpread] = []
        var rows = [Int?](repeating: nil, count: IVs.all.count)
        for row in 0..<count {
            guard let ivs = IVs(attackIV[row], defenseIV[row], staminaIV[row]), rows[ivs.index] == nil else {
                throw .inconsistent("IVs of row \(row)")
            }
            rows[ivs.index] = row
            spreads.append(DiveSpread(
                ivs: ivs, level: Double(doubleLevel[row]) / 2, cp: cp[row],
                stats: StatTriple(attack: attack[row], defense: defense[row], stamina: stamina[row]),
                unshadowedAttack: unshadowedAttack[row], rank: rank[row]))
        }
        self.spreads = spreads
        self.rows = rows

        for reference in header.references {
            guard let row = reference.row else { continue }
            guard spreads.indices.contains(row), let ivs = IVs(list: reference.ivs), spreads[row].ivs == ivs else {
                throw .inconsistent("reference \(reference.name)")
            }
        }
        rankOne = header.references.first { $0.name == "sp_rank_1" }?.row.map { spreads[$0].ivs }

        outcomes = try container.bitRows(
            "outcomes", shape: [opponents.count, shields.count, 2, modes.count, count])
        let plane = modes.count * ((count + 7) / 8)
        let isValid = outcomes.withUnsafeBufferPointer { bits in
            stride(from: 0, to: bits.count, by: 2 * plane).allSatisfy { win in
                var invalid: UInt8 = 0
                for byte in win..<win + plane { invalid |= bits[byte] & ~bits[byte + plane] }
                return invalid == 0
            }
        }
        guard isValid else { throw .inconsistent("a win that is also a loss") }
        // Not used, but a file without them is not one gopvpsim would accept.
        _ = try container.integers(
            "ref_scores", "i16", shape: [header.references.count, modes.count, opponents.count, shields.count],
            as: Int16.self)
    }

    /// The plays this file holds.
    public var plays: [DivePlay] {
        modes.map(\.play).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// The settings this file holds for one play.
    public func settings(for play: DivePlay) -> [DiveSetting] { modes.filter { $0.play == play }.map(\.setting) }

    /// Nil if an IV floor left the spread out.
    public func spread(_ ivs: IVs) -> DiveSpread? { rows[ivs.index].map { spreads[$0] } }

    /// Against every opponent in every shield scenario: `outcomes[opponent * shields.count + shields]`, by
    /// position in `opponents` and `shields`. Nil if the file lacks the spread, play or setting.
    public func outcomes(of ivs: IVs, play: DivePlay, setting: DiveSetting) -> [DiveOutcome]? {
        guard let row = rows[ivs.index],
              let mode = modes.firstIndex(where: { $0.play == play && $0.setting == setting })
        else { return nil }
        let rowBytes = (spreads.count + 7) / 8
        return (0..<opponents.count * shields.count).map { cell in
            func bit(_ plane: Int) -> Int {
                let byte = outcomes[((cell * 2 + plane) * modes.count + mode) * rowBytes + row / 8]
                return Int(byte >> (7 - row % 8)) & 1
            }
            return DiveOutcome(rawValue: bit(0) + bit(1))!
        }
    }
}

extension IVs {
    fileprivate init?(list: [Int]) {
        guard list.count == 3 else { return nil }
        self.init(list[0], list[1], list[2])
    }
}

/// The parts of a CORE file's header that `DiveCore` reads.
private struct Header: Decodable {
    struct Focal: Decodable { let form_change: Bool }
    struct Moveset: Decodable { let index: Int; let label: String }
    struct LevelCap: Decodable { let variant: String }
    struct Stamps: Decodable { let engine_hash, gamemaster_hash: String }
    struct Scenario: Decodable { let index, focal_shields, opponent_shields: Int }
    struct Mode: Decodable { let index: Int; let opp_iv_setting: String; let focal_baits: Bool; let policy: String? }
    struct Reference: Decodable { let name: String; let ivs: [Int]; let row: Int? }
    struct Opponent: Decodable {
        struct Spread: Decodable {
            let ivs: [Int]
            let level: Double
            let cp, hp: Int
            let raw_atk, atk, def: Double
        }
        /// ["BUBBLE", ["HYDRO_PUMP", "ICE_BEAM"]]
        struct Moves: Decodable {
            let moveset: DiveMoveset
            init(from decoder: any Decoder) throws {
                var list = try decoder.unkeyedContainer()
                moveset = DiveMoveset(fast: try list.decode(String.self), charged: try list.decode([String].self))
            }
        }
        let name, species: String
        let shadow, form_change: Bool
        let moveset: Moves
        let by_iv_setting: [String: Spread]

        var decoded: DiveOpponent? {
            var spreads: [DiveOpponentIVs: DiveOpponent.Spread] = [:]
            for (setting, spread) in by_iv_setting {
                guard let ivs = IVs(list: spread.ivs) else { return nil }
                spreads[DiveOpponentIVs(rawValue: setting)] = DiveOpponent.Spread(
                    ivs: ivs, level: spread.level, cp: spread.cp,
                    stats: StatTriple(attack: spread.atk, defense: spread.def, stamina: spread.hp),
                    unshadowedAttack: spread.raw_atk)
            }
            return DiveOpponent(name: name, species: species, isShadow: shadow, changesForm: form_change,
                                moveset: moveset.moveset, spreads: spreads)
        }
    }

    let league, species, default_policy: String
    let cup: String?
    let shadow: Bool
    let focal: Focal
    let moveset: Moveset
    let level_cap: LevelCap
    let stamps: Stamps
    let n_spreads, n_opponents, n_scenarios, n_modes: Int
    let scenarios: [Scenario]
    let modes: [Mode]
    let references: [Reference]
    let opponent_names: [String]
    let opponents: [Opponent]
}
