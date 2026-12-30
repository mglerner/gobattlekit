import Foundation

/// One target of a pasted text, and what adding it would do.
public struct ImportedTarget: Sendable, Identifiable {
    public enum Outcome: Hashable, Sendable {
        case new
        /// The user has another target by this name.
        case replaces(CheckedTarget)
        /// The user has it already.
        case unchanged
        /// The reason, for the user.
        case rejected(String)
    }

    /// The position in the text.
    public let id: Int
    public let shared: SharedTarget
    public let checked: CheckedTarget
    /// How many of the 4096 spreads meet it. Nil if the species is not known.
    public let qualifying: Int?
    public let maxLevel: Double
    public let outcome: Outcome

    public var rarity: String? { qualifying.map { LibraryTarget.rarity($0, maxLevel: maxLevel) } }
}

extension SharedTarget {
    /// Reads either format: "Copy for IV scanner" JSON, or one or more "GoBattleKit Threshold v1" texts.
    static func parse(_ text: String) throws(TargetImportError) -> [SharedTarget] {
        let trimmed = pythonStrip(text)
        guard !trimmed.isEmpty else { throw TargetImportError("There is no text.") }
        if trimmed.hasPrefix("{") { return try parse(json: trimmed) }
        var texts: [String] = []
        for line in trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            // Read as one text, the fields of a second target would replace those of the first.
            if texts.isEmpty || pythonStrip(String(line)) == header { texts.append(String(line)) } else { texts[texts.count - 1] += "\n" + line }
        }
        var shared: [SharedTarget] = []
        for text in texts { shared.append(try SharedTarget(text: text)) }
        return shared
    }
}

extension TargetLibrary {
    /// Reads pasted text and says what each target in it would do. Saves nothing. Text that is not right in every
    /// detail is an error as a whole; a target for a Pokemon that the app does not know is rejected on its own.
    public func readImport(_ text: String) throws(TargetImportError) -> [ImportedTarget] {
        let shared = try SharedTarget.parse(text)
        let all = species.all
        var seen: Set<[String]> = []
        return shared.enumerated().map { position, item in
            let target = item.target
            func checked(_ target: Target?, _ name: String) -> CheckedTarget {
                CheckedTarget(id: "\(position)", name: name, target: target,
                              provenance: target?.targetClass == .generated ? .generated : target?.targetClass == .expert ? .expert : .user,
                              source: target?.source, vintage: nil)
            }
            let engine = engine(item.league, [])
            let id = species.id(named: item.species)
            let existing = own.first { $0.species == item.species && $0.league == item.league && $0.name == item.name }
            let outcome: ImportedTarget.Outcome
            if id == nil {
                let wanted = item.species.lowercased()
                let close = all.first { $0.name.lowercased() == wanted || $0.id.rawValue == wanted }
                outcome = .rejected("The game data in this app has no Pokemon called \"\(item.species)\"."
                    + (close.map { " Did you mean \"\($0.name)\"?" } ?? ""))
            } else if !seen.insert([item.species, item.league.rawValue, item.name]).inserted {
                outcome = .rejected("The text has two targets by this name. Only the first can be added.")
            } else if let existing {
                let before = Target(stored: existing.spec)
                outcome = before == target ? .unchanged : .replaces(checked(before, existing.name))
            } else {
                outcome = .new
            }
            return ImportedTarget(id: position, shared: item, checked: checked(target, item.name),
                                  qualifying: id.map { engine.checker.qualifying(anyOf: [target], for: $0).count },
                                  maxLevel: engine.checker.maxLevel, outcome: outcome)
        }
    }
}
