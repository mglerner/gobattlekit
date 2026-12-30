import Foundation

/// Why pasted text was rejected.
public struct TargetImportError: LocalizedError, Hashable, Sendable {
    /// As the Python app words it, which the goldens compare.
    public let message: String
    /// For the user.
    public let explanation: String
    public var errorDescription: String? { explanation }

    init(_ message: String, explanation: String? = nil) { (self.message, self.explanation) = (message, explanation ?? message) }
}

/// A target on its way into or out of the app. Both formats are also used outside it, by the Python app and
/// by pogodives.com's "Copy for IV scanner", so neither may change. Ported from
/// src/gobattlekit/data/user_thresholds.py.
///
/// Reading is strict, because a target with a misread condition would match nearly everything. Whether the
/// species exists is for the caller to check.
public struct SharedTarget: Hashable, Sendable {
    static let header = "GoBattleKit Threshold v1"

    /// Display name.
    public let species: String
    public let league: League
    public let name: String
    public let target: Target

    public init(species: String, league: League, name: String, target: Target) {
        self.species = species
        self.league = league
        self.name = name
        self.target = target
    }

    /// The "GoBattleKit Threshold v1" text. It has no room for the description, and a line break inside a
    /// name or a source is not escaped.
    public var text: String {
        var lines = [
            Self.header,
            "Species: \(species)",
            "League: \(league.label)",
            "Name: \(name)",
            "Attack: \(RawJSON.numberText(target.attack))",
            "Defense: \(RawJSON.numberText(target.defense))",
            "Stamina: \(RawJSON.numberText(target.stamina))",
            "OnlyTop: \(target.onlyTop ?? 0)",
        ]
        if let ivs = target.ivs, !ivs.isEmpty { lines.append("Ivs: \(Target.json(ivs).spacedText)") }
        if let targetClass = target.targetClass { lines.append("Class: \(targetClass.rawValue)") }
        if let source = target.source, !source.isEmpty { lines.append("Source: \(source)") }
        return lines.joined(separator: "\n")
    }

    /// Reads the "GoBattleKit Threshold v1" text. Lines it does not know are ignored, so that newer versions
    /// can add some.
    public init(text: String) throws(TargetImportError) {
        let lines = pythonLines(pythonStrip(text)).map { pythonStrip($0) }
        guard lines.first == Self.header else { throw TargetImportError("Not a valid GoBattleKit threshold.") }
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            let scalars = line.unicodeScalars
            guard let colon = scalars.firstIndex(of: ":") else { continue }
            let key = pythonStrip(String(scalars[..<colon]))
            fields[key] = pythonStrip(String(scalars[scalars.index(after: colon)...]))
        }
        func required(_ field: String) throws(TargetImportError) -> String {
            guard let value = fields[field] else { throw TargetImportError("Missing field: \(field)") }
            return value
        }
        let species = try required("Species"), leagueName = try required("League"), name = try required("Name")
        let attackText = try required("Attack"), defenseText = try required("Defense")
        let staminaText = try required("Stamina"), onlyTopText = try required("OnlyTop")

        guard let league = League(rawValue: leagueName.lowercased()) else {
            throw TargetImportError("Unknown league '\(leagueName)' (expected one of \(Self.leagueList)).")
        }
        guard !name.isEmpty else { throw TargetImportError("Name cannot be empty.") }
        guard let attack = pythonFloat(attackText), let defense = pythonFloat(defenseText),
              let stamina = pythonFloat(staminaText), stamina.isFinite,
              let onlyTop = pythonFloat(onlyTopText), onlyTop.isFinite
        else { throw TargetImportError("Invalid stat values.") }

        // Checked by the same rules as the JSON format, as in Python.
        var members: [RawJSON.Member] = [
            .init(key: "attack", value: .number(attack)),
            .init(key: "defense", value: .number(defense)),
            .init(key: "stamina", value: .number(stamina.rounded(.towardZero))),
            .init(key: "onlytop", value: .number(onlyTop.rounded(.towardZero))),
        ]
        if let text = fields["Ivs"] {
            guard let ivs = RawJSON(text) else { throw TargetImportError("Invalid Ivs list.") }
            members.append(.init(key: "ivs", value: ivs))
        }
        for (field, key) in [("Class", "class"), ("Source", "source")] {
            if let value = fields[field], !value.isEmpty { members.append(.init(key: key, value: .string(value))) }
        }
        self.init(species: species, league: league, name: name,
                  target: try Target(shared: .object(members), at: name))
    }

    /// Reads `{species: {League: {name: target}}}`, in order. One bad target rejects them all.
    public static func parse(json text: String) throws(TargetImportError) -> [SharedTarget] {
        guard let json = RawJSON(text) else { throw TargetImportError("Not valid JSON.") }
        guard let speciesMembers = json.members, !speciesMembers.isEmpty else {
            throw TargetImportError("Expected {species: {League: {name: target}}}.")
        }
        var shared: [SharedTarget] = []
        for species in speciesMembers {
            guard let leagues = species.value.members, !leagues.isEmpty else {
                throw TargetImportError("\(species.key): expected {League: {name: target}}.")
            }
            for member in leagues {
                guard let league = League(rawValue: member.key.lowercased()) else {
                    throw TargetImportError(
                        "\(species.key): unknown league '\(member.key)' (expected one of \(leagueList)).")
                }
                let place = "\(species.key)/\(league.label)"
                guard let targets = member.value.members, !targets.isEmpty else {
                    throw TargetImportError("\(place): expected {name: target}.")
                }
                for item in targets {
                    guard !pythonStrip(item.key).isEmpty else {
                        throw TargetImportError("\(place): target name cannot be empty.")
                    }
                    shared.append(SharedTarget(species: species.key, league: league, name: item.key,
                                               target: try Target(shared: item.value, at: "\(place)/\(item.key)")))
                }
            }
        }
        return shared
    }

    private static var leagueList: String { League.allCases.map(\.label).joined(separator: ", ") }
}

extension Target {
    private static let keys: Set = ["attack", "defense", "stamina", "ivs", "onlytop", "class", "source", "desc"]

    /// Why a stored target cannot be trusted, by the strict rules for shared ones: an unknown key could be a
    /// misspelled condition. Nil if it is fine.
    static func problem(in json: RawJSON) -> String? {
        do {
            _ = try Target(shared: json, at: "This target")
            return nil
        } catch {
            return error.message
        }
    }

    /// Reads a target strictly. `place` starts the message of any error.
    init(shared json: RawJSON, at place: String) throws(TargetImportError) {
        guard let members = json.members else { throw TargetImportError("\(place): target must be an object.") }
        let unknown = members.map(\.key).filter { !Self.keys.contains($0) }
        guard unknown.isEmpty else {
            let list = unknown.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
            let names = list.map { "'\($0)'" }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            throw TargetImportError("\(place): unknown keys: \(list.joined(separator: ", ")).",
                                    explanation: "\(place.replacing("/", with: ", ")): \(names) \(list.count == 1 ? "is not a field" : "are not fields"). Use attack, defense or stamina.")
        }
        func number(_ key: String, _ kind: String) throws(TargetImportError) -> Double {
            guard let value = json[key] else { return 0 }
            guard let number = value.double, number.isFinite, number >= 0 else {
                throw TargetImportError("\(place): '\(key)' must be a non-negative \(kind).")
            }
            return number
        }
        self.init(attack: try number("attack", "number"), defense: try number("defense", "number"),
                  stamina: try number("stamina", "number").rounded(.towardZero))

        let top = try number("onlytop", "integer")
        // 0 means no condition here, but a fraction below 1 becomes a 0 that matches nothing, as in Python.
        if top != 0 { onlyTop = Self.clamped(top.rounded(.towardZero)) }

        if let list = json["ivs"] {
            guard let spreads = Self.spreads(list), !spreads.isEmpty else {
                throw TargetImportError("\(place): 'ivs' must be a list of [atk, def, sta] triples (0-15).")
            }
            ivs = spreads
        }
        if let value = json["class"], value != .null {
            guard let known = value.string.flatMap(TargetClass.init) else {
                throw TargetImportError("\(place): 'class' must be one of expert, generated.")
            }
            targetClass = known
        }
        func text(_ key: String) throws(TargetImportError) -> String? {
            guard let value = json[key], value != .null else { return nil }
            guard let text = value.string else {
                throw TargetImportError("\(place): '\(key)' must be a string.")
            }
            return pythonStrip(text).isEmpty ? nil : text
        }
        source = try text("source")
        summary = try text("desc")
    }

    /// Nil unless every spread is three whole numbers from 0 to 15, written without a decimal point.
    private static func spreads(_ json: RawJSON) -> [IVs]? {
        guard case .array(let list) = json else { return nil }
        let spreads = list.compactMap { item -> IVs? in
            guard case .array(let values) = item, values.count == 3 else { return nil }
            let numbers = values.compactMap(\.int)
            return numbers.count == 3 ? IVs(numbers[0], numbers[1], numbers[2]) : nil
        }
        return spreads.count == list.count ? spreads : nil
    }
}

/// Python's str.splitlines(). Works on scalars, because Swift treats CR LF as a single Character.
private func pythonLines(_ text: String) -> [String] {
    let breaks: Set<Unicode.Scalar> = ["\n", "\r", "\u{B}", "\u{C}", "\u{1C}", "\u{1D}", "\u{1E}", "\u{85}",
                                       "\u{2028}", "\u{2029}"]
    // CR LF gives an extra empty line, which no caller minds.
    return text.unicodeScalars.split(omittingEmptySubsequences: false) { breaks.contains($0) }.map { String($0) }
}
