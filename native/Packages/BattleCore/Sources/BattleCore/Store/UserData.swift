import Foundation

/// Everything the app keeps for the user. `UserDataStore` reads and writes it.
///
/// Any change to what is encoded, here or in a type used here, needs a new `UserDataStore.schemaVersion` and
/// a way to read the old one.
public struct UserData: Codable, Equatable, Sendable {
    /// The user's own IV targets. No two have the same `key`; the methods below see to that.
    public var targets: [UserTarget] = []
    /// Targets from the old app that could not be read, as they were.
    public var unreadableTargets: [LegacyTarget] = []
    /// Targets that the old app had copied to pre-evolutions by mistake, removed during the migration.
    public var prunedTargets: [LegacyTarget] = []

    /// The rows of the last PokeGenie export. A new import replaces them all.
    public private(set) var imported: [OwnedCopy] = []
    /// When `imported` was exported or imported. Nil if there never was an import.
    public private(set) var importedAt: Date?
    /// Rows of that file that could not be read. Nil if there never was an import, or if it was made with
    /// schema version 1, which did not have this.
    public private(set) var skippedRows: Int?
    /// Pokemon the user typed in.
    public private(set) var manual: [OwnedCopy] = []

    public var preferences = Preferences()
    /// What was taken from the old app's files. Nil until that was done.
    public var migration: MigrationRecord?
    /// What the quizzes before schema version 3 left. Nothing adds to it any more, and nothing deletes it. Not in schema version 1.
    public internal(set) var practiceHistory: PracticeHistory?
    /// What the user knows of counts, timings and types. Nil until something was answered or `practiceHistory` was taken over. Not
    /// before schema version 3, like the next one.
    public private(set) var mastery: Mastery?
    /// The leagues in which a round against a team was all right, in the order of `League.allCases`.
    private var flawless: [League]?
    /// The ids of the Pokemon that a question was about, sorted. Not before schema version 4.
    private var met: [String]?
    /// Nil if there are none. Not before schema version 5.
    private var corrections: [ShadowCorrection]?

    public init() {}

    // MARK: Practice

    public var flawlessLeagues: [League] { flawless ?? [] }
    public var metSpecies: Set<SpeciesID> { Set((met ?? []).map(SpeciesID.init)) }

    /// Adds the answers of a round from the one at `first` on, so that a round saved half way can be saved again at its end and
    /// counts nothing twice. Does nothing without a new answer.
    public mutating func record(_ round: Round, from first: Int = 0, in league: League, moves: Moves, on today: PracticeDay) {
        guard round.given.count > first else { return }
        var mastery = mastery ?? Mastery()
        mastery.record(round, from: first, moves: moves, on: today)
        self.mastery = mastery
        let new = Set(round.given.dropFirst(first).compactMap(\.question.opponent?.id.rawValue)).subtracting(met ?? [])
        if !new.isEmpty { met = ((met ?? []) + new).sorted() }
        if round.kind == .team, round.isFlawless, !flawlessLeagues.contains(league) {
            flawless = League.allCases.filter { $0 == league || flawlessLeagues.contains($0) }
        }
    }

    /// Whether the misses of the older quizzes wait for `takeOverHistory`.
    public var hasOldHistory: Bool { mastery == nil && practiceHistory != nil }

    /// Makes `mastery` from what the older quizzes left, once; see `Mastery(migrating:)`. The history itself stays.
    /// - Parameter rankings: Of every league.
    public mutating func takeOverHistory(moves: Moves, rankings: [Rankings], on today: PracticeDay) {
        guard hasOldHistory, let practiceHistory else { return }
        mastery = Mastery(migrating: practiceHistory, moves: moves, rankings: rankings, on: today)
    }

    // MARK: Targets

    /// Adds a target. One with the same species, league and name gets the new spec instead.
    public mutating func setTarget(species: String, league: League, name: String, spec: RawJSON,
                                   at date: Date = Date()) {
        let new = UserTarget(updatedAt: date, species: species, league: league, name: name, spec: spec)
        if let index = targets.firstIndex(where: { $0.key == new.key }) {
            targets[index].spec = spec
            targets[index].updatedAt = date
        } else {
            targets.append(new)
        }
    }

    /// Changes a target in place. Throws `nameTaken` if another target has the new species, league and name.
    public mutating func editTarget(_ uid: UUID, species: String, league: League, name: String, spec: RawJSON,
                                    at date: Date = Date()) throws {
        guard let index = targets.firstIndex(where: { $0.uid == uid }) else { throw UserDataError.noSuchRecord }
        let new = UserTarget(uid: uid, updatedAt: date, species: species, league: league, name: name, spec: spec)
        guard !targets.contains(where: { $0.uid != uid && $0.key == new.key }) else { throw UserDataError.nameTaken }
        targets[index] = new
    }

    public mutating func removeTarget(_ uid: UUID) { targets.removeAll { $0.uid == uid } }

    // MARK: Pokemon

    public mutating func replaceImported(with pokemon: [OwnedPokemon], skippedRows: Int? = nil, at date: Date = Date()) {
        imported = OwnedCopy.corrected(pokemon.map { OwnedCopy(updatedAt: date, pokemon: $0) }, by: shadowCorrections)
        importedAt = date
        self.skippedRows = skippedRows
    }

    public mutating func addManual(_ pokemon: OwnedPokemon, at date: Date = Date()) {
        manual.append(OwnedCopy(updatedAt: date, pokemon: pokemon))
    }

    public mutating func editManual(_ uid: UUID, _ pokemon: OwnedPokemon, at date: Date = Date()) throws {
        guard let index = manual.firstIndex(where: { $0.uid == uid }) else { throw UserDataError.noSuchRecord }
        manual[index] = OwnedCopy(uid: uid, updatedAt: date, pokemon: pokemon)
    }

    public mutating func removeManual(_ uid: UUID) { manual.removeAll { $0.uid == uid } }

    /// Puts back what `removeManual` took away, at its old place.
    public mutating func restoreManual(_ copy: OwnedCopy, at index: Int) {
        guard !manual.contains(where: { $0.uid == copy.uid }) else { return }
        manual.insert(copy, at: min(index, manual.count))
    }

    /// The corrections stay, for the next import.
    public mutating func clearImported() { (imported, skippedRows) = ([], nil) }

    /// In the order in which they were made.
    public var shadowCorrections: [ShadowCorrection] { corrections ?? [] }

    /// Also to undo a change of them.
    public mutating func restoreCorrections(_ all: [ShadowCorrection]) {
        corrections = all.isEmpty ? nil : all
        imported = OwnedCopy.corrected(imported, by: all)
    }
}

public enum UserDataError: Error, Equatable {
    case nameTaken
    case noSuchRecord
}

/// One of the user's own IV targets.
public struct UserTarget: Codable, Equatable, Sendable, Identifiable {
    public let uid: UUID
    public fileprivate(set) var updatedAt: Date
    /// Display name, as in the old app and in shared targets.
    public let species: String
    public let league: League
    public let name: String
    /// The target itself, not interpreted here.
    public fileprivate(set) var spec: RawJSON

    public var id: UUID { uid }

    init(uid: UUID = UUID(), updatedAt: Date, species: String, league: League, name: String, spec: RawJSON) {
        self.uid = uid
        self.updatedAt = updatedAt
        self.species = species
        self.league = league
        self.name = name
        self.spec = spec
    }

    var key: String { LegacyTarget(self).key }
}

extension League: Codable {}

/// A Pokemon the user has, from an import or typed in.
public struct OwnedCopy: Sendable, Identifiable {
    public let uid: UUID
    public let updatedAt: Date
    /// With what the user corrected.
    public let pokemon: OwnedPokemon
    /// Whether the file has its shadow mark the other way round.
    public let isCorrected: Bool

    public var id: UUID { uid }

    init(uid: UUID = UUID(), updatedAt: Date, pokemon: OwnedPokemon, isCorrected: Bool = false) {
        self.isCorrected = isCorrected
        self.uid = uid
        self.updatedAt = updatedAt
        self.pokemon = pokemon
    }
}

extension OwnedCopy: Equatable {
    /// By `canonical`, so that a level of NaN does not make a copy differ from itself.
    public static func == (a: OwnedCopy, b: OwnedCopy) -> Bool {
        a.uid == b.uid && a.updatedAt == b.updatedAt && a.pokemon.canonical == b.pokemon.canonical && a.isCorrected == b.isCorrected
    }
}

extension OwnedCopy: Codable {
    private enum CodingKeys: String, CodingKey {
        case uid, updatedAt, name, form, cp, ivs, level, shadow, lucky, gender
        /// Only if it is true. Not before schema version 5.
        case corrected
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let ivs = try values.decode([Int].self, forKey: .ivs)
        guard ivs.count == 3, let ivs = IVs(ivs[0], ivs[1], ivs[2]) else {
            throw DecodingError.dataCorruptedError(forKey: .ivs, in: values, debugDescription: "Not three IVs")
        }
        let gender = try values.decodeIfPresent(String.self, forKey: .gender).map { text in
            guard let gender = OwnedPokemon.Gender(rawValue: text) else {
                throw DecodingError.dataCorruptedError(forKey: .gender, in: values, debugDescription: text)
            }
            return gender
        }
        uid = try values.decode(UUID.self, forKey: .uid)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        isCorrected = try values.decodeIfPresent(Bool.self, forKey: .corrected) ?? false
        pokemon = OwnedPokemon(name: try values.decode(String.self, forKey: .name),
                               form: try values.decode(String.self, forKey: .form),
                               cp: try values.decode(Int.self, forKey: .cp),
                               ivs: ivs,
                               level: try values.decode(Double.self, forKey: .level),
                               isShadow: try values.decode(Bool.self, forKey: .shadow),
                               isLucky: try values.decode(Bool.self, forKey: .lucky),
                               gender: gender)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(uid, forKey: .uid)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(pokemon.name, forKey: .name)
        try values.encode(pokemon.form, forKey: .form)
        try values.encode(pokemon.cp, forKey: .cp)
        try values.encode([pokemon.ivs.attack, pokemon.ivs.defense, pokemon.ivs.stamina], forKey: .ivs)
        try values.encode(pokemon.level, forKey: .level)
        try values.encode(pokemon.isShadow, forKey: .shadow)
        try values.encode(pokemon.isLucky, forKey: .lucky)
        try values.encodeIfPresent(pokemon.gender?.rawValue, forKey: .gender)
        if isCorrected { try values.encode(true, forKey: .corrected) }
    }
}

extension OwnedPokemon {
    /// A Pokemon the user typed in, by display name. As in the old app, " (Shadow)" becomes the flag, and
    /// any other form stays in the name.
    public init(species: String, cp: Int, ivs: IVs, level: Double, gender: Gender? = nil) {
        let suffix = " (Shadow)"
        let isShadow = species.hasSuffix(suffix)
        self.init(name: isShadow ? String(species.dropLast(suffix.count)) : species, form: "", cp: cp, ivs: ivs,
                  level: level, isShadow: isShadow, isLucky: false, gender: gender)
    }

    /// A Pokemon the user typed in without its CP, so that its level is not known either.
    public init(species: String, ivs: IVs, gender: Gender? = nil) {
        self.init(species: species, cp: 0, ivs: ivs, level: .nan, gender: gender)
    }

    /// Entered without a CP. A PokeGenie row without one is unreadable, so this is never an imported Pokemon.
    public var hasNoCP: Bool { cp == 0 }
    /// "681 CP". Never "0 CP".
    public var cpText: String { hasNoCP ? "CP not entered" : "\(cp) CP" }

    /// Text that is equal for two Pokemon exactly if every field is.
    var canonical: String {
        RawJSON.array([
            .string(name), .string(form), .number("\(cp)"),
            .number("\(ivs.attack)"), .number("\(ivs.defense)"), .number("\(ivs.stamina)"),
            .string(level.isNaN ? "nan" : "\(level)"), .bool(isShadow), .bool(isLucky),
            gender.map { .string($0.rawValue) } ?? .null,
        ]).text
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    /// Whether targets that were simulated, rather than written by an expert, are shown.
    public var showGeneratedTargets = true
    /// The features whose intro the user turned off, by the old app's names for them (`introFeatures`).
    public private(set) var skippedIntros: [String] = []
    public var selectedLeague = League.great
    /// Whether to count on best buddy levels in Great and Ultra League.
    public var bestBuddy = false

    // Not in schema version 1. Nil for the default.
    private var isOfflineOnly: Bool?
    private var playName: String?
    private var isAskModelOff: Bool?
    /// Not before schema version 3.
    private var isWaitingAfterAnswers: Bool?

    /// Never download anything.
    public var offlineOnly: Bool {
        get { isOfflineOnly ?? false }
        set { isOfflineOnly = newValue ? true : nil }
    }

    /// Let the on-device model, where there is one, pick the facts that answer a question.
    public var asksModel: Bool {
        get { !(isAskModelOff ?? false) }
        set { isAskModelOff = newValue ? nil : true }
    }

    /// In a quiz, whether the next question waits for a tap also after a right answer.
    public var waitsAfterAnswer: Bool {
        get { isWaitingAfterAnswers ?? false }
        set { isWaitingAfterAnswers = newValue ? true : nil }
    }

    /// How both sides play in the simulated battles that matchups are read from.
    public var play: DivePlay {
        get { playName.map(DivePlay.init) ?? .pogodives }
        set { playName = newValue == .pogodives ? nil : newValue.rawValue }
    }

    /// The features that had an intro in the old app.
    public static let introFeatures = ["move_count_quiz", "timing_quiz", "type_quiz", "iv_checker", "user_iv_checker"]

    public init() {}

    public func skipsIntro(_ feature: String) -> Bool { skippedIntros.contains(feature) }

    public mutating func setSkipsIntro(_ feature: String, _ skips: Bool) {
        skippedIntros.removeAll { $0 == feature }
        if skips { skippedIntros = (skippedIntros + [feature]).sorted() }
    }
}
