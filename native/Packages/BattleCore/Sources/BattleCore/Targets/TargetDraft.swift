import Foundation

/// One of the user's targets while it is being written, as the text in the form's fields.
public struct TargetDraft: Hashable, Sendable {
    public enum Field: Hashable, Sendable { case species, name, attack, defense, hp, onlyTop, ivs }

    public var league: League
    /// Display name. Empty until one is chosen.
    public var species = ""
    public var name = ""
    /// Lowest stats. Empty and 0 are any.
    public var attack = "", defense = "", hp = ""
    /// Lowest acceptable rank. Empty and 0 are any.
    public var onlyTop = ""
    /// The only acceptable spreads, such as "0/15/15, 1/14/15". Empty is any.
    public var ivs = ""
    public var notes = ""
    /// What it was made from. What the form does not show is kept from here, also what this version does not know.
    private var original: RawJSON?

    public init(league: League, species: String = "") {
        self.league = league
        self.species = species
    }

    public init(editing target: UserTarget) {
        self.init(target.spec, target.league, target.species, target.name)
    }

    /// The user's own copy of any target, with every condition. `taken` are the names it must not have.
    public init(copying target: LibraryTarget, credit: String?, taken: Set<String>) {
        var json = target.json
        if !target.isMine, case .object(let members) = json {
            // The user's numbers now, so neither an expert's nor simulated ones. The credit says where they came from.
            json = .object(members.filter { !["class", "source"].contains($0.key) }
                + (credit.map { [.init(key: "source", value: .string($0))] } ?? []))
        }
        let name = target.checked.name
        let names = [target.isMine ? "\(name) copy" : name] + (2...(taken.count + 3)).map { "\(name) copy \($0)" }
        self.init(json, target.league, target.speciesName, names.first { !taken.contains($0) }!)
    }

    private init(_ spec: RawJSON, _ league: League, _ species: String, _ name: String) {
        (self.league, self.species, self.name, original) = (league, species, name, spec)
        guard let target = Target(stored: spec) else { return }
        func text(_ floor: Double) -> String { floor == 0 ? "" : RawJSON.numberText(floor) }
        attack = text(target.attack)
        defense = text(target.defense)
        hp = text(target.stamina.rounded(.up))  // the same condition, as HP is whole
        if let top = target.onlyTop, top != 0 { onlyTop = "\(top)" }
        ivs = (target.ivs ?? []).map { "\($0.attack)/\($0.defense)/\($0.stamina)" }.joined(separator: ", ")
        notes = target.summary ?? ""
    }

    /// Set if what it was made from has conditions that could not be read, which saving replaces.
    public var replacesUnreadable: Bool { original.map { Target(stored: $0) == nil } ?? false }

    /// Credit that is kept.
    public var source: String? { original?["source"]?.string }

    public var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What to correct, by field, in words for the user.
    public func problems(in table: SpeciesTable) -> [Field: String] {
        var problems: [Field: String] = [:]
        if species.isEmpty {
            problems[.species] = "Choose a Pokemon."
        } else if table.id(named: species) == nil {
            problems[.species] = "The game data has no Pokemon called \(species)."
        }
        if trimmedName.isEmpty { problems[.name] = "Give it a name." }
        for (field, text) in [(Field.attack, attack), (.defense, defense)] where Self.number(text) == nil {
            problems[field] = "This has to be a number, such as 105.3."
        }
        if Self.whole(hp) == nil { problems[.hp] = "This has to be a whole number." }
        if Self.whole(onlyTop) == nil { problems[.onlyTop] = "This has to be a whole number." }
        if Self.spreads(ivs) == nil { problems[.ivs] = "Write IVs from 0 to 15 like this: 0/15/15, 1/14/15." }
        return problems
    }

    /// The target as typed. Nil while a condition cannot be read.
    public var target: Target? { spec.flatMap { Target(stored: $0) } }

    /// What gets stored. Nil while a condition cannot be read.
    public var spec: RawJSON? {
        guard let attack = Self.number(attack), let defense = Self.number(defense), let hp = Self.whole(hp),
              let top = Self.whole(onlyTop), let ivs = Self.spreads(ivs) else { return nil }
        var target = Target(attack: attack, defense: defense, stamina: Double(hp), ivs: ivs.isEmpty ? nil : ivs,
                            onlyTop: top == 0 ? nil : top)
        let before = original.flatMap { Target(stored: $0) }
        let isUnchanged = before.map {
            ($0.attack, $0.defense, $0.stamina.rounded(.up)) == (target.attack, target.defense, target.stamina)
                && $0.ivs == target.ivs && $0.onlyTop == target.onlyTop
        } ?? false
        let summary = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        target.summary = summary.isEmpty ? nil : summary
        guard case .object(var members) = target.json else { return nil }
        for member in original?.members ?? []
        where !["attack", "defense", "stamina", "onlytop", "ivs", "desc"].contains(member.key) {
            // Numbers that the user changed are no longer the simulation's.
            if member.key == "class", member.value.string == TargetClass.generated.rawValue, !isUnchanged { continue }
            members.append(member)
        }
        return .object(members)
    }

    /// Any text of digits with at most one decimal separator; empty is 0.
    private static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
        if text.isEmpty { return 0 }
        guard text.wholeMatch(of: /[0-9]+(\.[0-9]*)?|\.[0-9]+/) != nil, let value = Double(text), value.isFinite else { return nil }
        return value
    }

    private static func whole(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return 0 }
        return text.allSatisfy { $0.isASCII && $0.isNumber } ? Int(text) : nil
    }

    private static func spreads(_ text: String) -> [IVs]? {
        var spreads: [IVs] = []
        for item in text.split(whereSeparator: { ",;".contains($0) || $0.isWhitespace }) {
            let values = item.split(separator: "/", omittingEmptySubsequences: false).map { whole(String($0)) }
            guard values.count == 3, !item.hasPrefix("/"), !item.hasSuffix("/"), !item.contains("//"),
                  let a = values[0], let d = values[1], let s = values[2], let ivs = IVs(a, d, s) else { return nil }
            spreads.append(ivs)
        }
        return spreads
    }
}

/// What a draft would do if it were saved.
public struct DraftPreview: Sendable {
    /// "Defense 137.50 or more."
    public let asks: String
    /// How many of the 4096 spreads meet it.
    public let qualifying: Int
    public let maxLevel: Double
    /// The lowest and the highest that any spread has at its level for the league.
    public let reach: [Stat: ClosedRange<Double>]

    public var sentence: String { LibraryTarget.rarity(qualifying, maxLevel: maxLevel) }
}

extension TargetLibrary {
    /// Nil if the species is not known or a condition cannot be read.
    public func preview(_ draft: TargetDraft) -> DraftPreview? {
        guard let id = species.id(named: draft.species), let target = draft.target else { return nil }
        let engine = engine(draft.league, [])
        let lines = engine.verdict(for: id, copies: [])?.lines ?? []
        return DraftPreview(
            asks: CheckedTarget(id: "", name: draft.name, target: target, provenance: .user, source: nil, vintage: nil).asks,
            qualifying: engine.checker.qualifying(anyOf: [target], for: id).count, maxLevel: engine.checker.maxLevel,
            reach: Dictionary(uniqueKeysWithValues: lines.map { ($0.stat, $0.range) }))
    }

    /// Another target of the user's with the species, league and name of the draft.
    public func clash(with draft: TargetDraft, editing uid: UUID?) -> UserTarget? {
        own.first { $0.uid != uid && $0.species == draft.species && $0.league == draft.league && $0.name == draft.trimmedName }
    }

    /// The names of the user's targets for a species and league.
    public func ownNames(species: String, league: League) -> Set<String> {
        Set(own.filter { $0.species == species && $0.league == league }.map(\.name))
    }
}
