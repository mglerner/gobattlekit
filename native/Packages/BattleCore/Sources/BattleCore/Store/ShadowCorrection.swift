import Foundation

/// What the user says of an imported Pokemon that the file has wrong: that it is a shadow, or that it is none.
///
/// It is applied to every later import. A row of a file has no identity, so it is matched by what the file says of it other than
/// the shadow mark: name, form, IVs, CP and level. Powered up or evolved, it is another row.
public struct ShadowCorrection: Codable, Equatable, Sendable, Identifiable {
    /// The Pokemon as it really is, with the uid of its row when it was corrected.
    public let copy: OwnedCopy
    /// How many rows with these numbers the file had right when it was corrected, which are other Pokemon.
    fileprivate(set) var others: Int

    public var id: UUID { copy.uid }

    public enum State: Equatable, Sendable {
        case applied
        /// The file has it right by now.
        case inFile
        /// No row has these numbers, or not enough of them.
        case noCopy
    }

    /// Which rows are wrong, and what became of each correction.
    ///
    /// Of rows with the same numbers as many are changed as there are corrections, minus those that the file has right by now.
    /// - Parameter rows: As in the file.
    static func apply(_ corrections: [ShadowCorrection], to rows: [OwnedCopy]) -> (wrong: Set<UUID>, states: [UUID: State]) {
        var wrong: Set<UUID> = [], states: [UUID: State] = [:]
        guard !corrections.isEmpty else { return (wrong, states) }
        let keys = Set(corrections.map(\.copy.pokemon.unmarked)), groups = Dictionary(grouping: rows.map { ($0, $0.pokemon.unmarked) }.filter { keys.contains($0.1) }, by: \.1)
        for (key, group) in Dictionary(grouping: corrections, by: \.copy.pokemon.unmarked) {
            let isShadow = group[0].copy.pokemon.isShadow
            var candidates = (groups[key] ?? []).map(\.0).filter { $0.pokemon.isMarkedShadow != isShadow }
            let right = (groups[key] ?? []).count - candidates.count
            var inFile = min(group.count, max(0, right - group[0].others))
            for correction in group {
                let same = candidates.firstIndex { $0.uid == correction.id } ?? candidates.firstIndex { $0.pokemon.isLucky == correction.copy.pokemon.isLucky && $0.pokemon.gender == correction.copy.pokemon.gender }
                if inFile > 0 {
                    inFile -= 1
                    states[correction.id] = .inFile
                } else if let index = same ?? candidates.indices.first {
                    wrong.insert(candidates.remove(at: index).uid)
                    states[correction.id] = .applied
                } else { states[correction.id] = .noCopy }
            }
        }
        return (wrong, states)
    }
}

extension UserData {
    /// The rows of the import as the file has them.
    private var rows: [OwnedCopy] { imported.map(\.asInFile) }

    public var correctionStates: [UUID: ShadowCorrection.State] { ShadowCorrection.apply(shadowCorrections, to: rows).states }

    /// Says of an imported Pokemon that it is the opposite of what it is now. Of one that was corrected, or of its double when that
    /// was, this takes the correction back.
    public mutating func correctShadow(_ uid: UUID, at date: Date = Date()) throws {
        guard let row = imported.first(where: { $0.uid == uid }) else { throw UserDataError.noSuchRecord }
        let isShadow = !row.pokemon.isMarkedShadow, key = row.pokemon.unmarked, states = correctionStates
        let group = shadowCorrections.filter { $0.copy.pokemon.unmarked == key }
        if let old = group.first(where: { $0.id == uid && $0.copy.pokemon.isShadow != isShadow })
            ?? group.first(where: { states[$0.id] == .applied && $0.copy.pokemon.isShadow != isShadow }) {
            return removeCorrection(old.id)
        }
        // Of the older ones only those that still say something: that is, of a row that is there.
        let kept = group.filter { $0.copy.pokemon.isShadow == isShadow && states[$0.id] != .noCopy }
        let right = rows.count { $0.pokemon.unmarked == key && $0.pokemon.isMarkedShadow == isShadow }
        let others = right - kept.count { states[$0.id] == .inFile }
        let new = ShadowCorrection(copy: OwnedCopy(uid: uid, updatedAt: date, pokemon: row.pokemon.marked(shadow: isShadow)), others: others)
        restoreCorrections(shadowCorrections.filter { $0.copy.pokemon.unmarked != key } + (kept + [new]).map { correction in
            var correction = correction
            correction.others = others
            return correction
        })
    }

    public mutating func removeCorrection(_ id: UUID) { restoreCorrections(shadowCorrections.filter { $0.id != id }) }
}

extension OwnedCopy {
    fileprivate var asInFile: OwnedCopy { isCorrected ? flipped(isCorrected: false) : self }

    fileprivate func flipped(isCorrected: Bool) -> OwnedCopy {
        OwnedCopy(uid: uid, updatedAt: updatedAt, pokemon: pokemon.marked(shadow: !pokemon.isMarkedShadow), isCorrected: isCorrected)
    }

    /// The rows of an import with the corrections applied, whether or not they had some already.
    static func corrected(_ copies: [OwnedCopy], by corrections: [ShadowCorrection]) -> [OwnedCopy] {
        let rows = copies.map(\.asInFile), wrong = ShadowCorrection.apply(corrections, to: rows).wrong
        return rows.map { wrong.contains($0.uid) ? $0.flipped(isCorrected: true) : $0 }
    }

    /// For comparing with a file.
    var canonicalInFile: String { asInFile.pokemon.markedByFlag.canonical }
}

extension OwnedPokemon {
    private static let suffix = " (Shadow)"

    /// The CSV of the old app can have it in the name.
    var isMarkedShadow: Bool { isShadow || name.hasSuffix(Self.suffix) }

    func marked(shadow: Bool) -> OwnedPokemon {
        OwnedPokemon(name: name.hasSuffix(Self.suffix) ? String(name.dropLast(Self.suffix.count)) : name, form: form, cp: cp, ivs: ivs, level: level,
                     isShadow: shadow, isLucky: isLucky, gender: gender)
    }

    var markedByFlag: OwnedPokemon { marked(shadow: isMarkedShadow) }

    /// What a correction is matched by: everything but the shadow mark, lucky and gender.
    fileprivate var unmarked: String {
        OwnedPokemon(name: marked(shadow: false).name, form: form, cp: cp, ivs: ivs, level: level, isShadow: false, isLucky: false, gender: nil).canonical
    }
}

// MARK: Words

extension SpeciesTable {
    /// What an imported Pokemon is if its shadow mark is wrong. Nil if there is no such Pokemon.
    public func opposite(of pokemon: OwnedPokemon) -> Species? { id(named: pokemon.marked(shadow: !pokemon.isMarkedShadow).species).flatMap { self[$0] } }
}

extension ShadowCorrection {
    /// The button on a row.
    public static func offer(for pokemon: OwnedPokemon) -> String { pokemon.isMarkedShadow ? "This one is not a shadow" : "This one is a shadow" }

    /// "15/6/10, 804 CP, counts as Sableye (Shadow) now."
    public static func notice(_ pokemon: OwnedPokemon) -> String {
        "\(pokemon.ivs.text), \(pokemon.cpText), counts as \(pokemon.species) now."
    }

    /// "Sableye 15/6/10, 804 CP, level 20"
    public var title: String {
        let pokemon = copy.pokemon
        return "\(pokemon.marked(shadow: false).species) \(pokemon.ivs.text), \(pokemon.cpText)" + (pokemon.level.isFinite ? ", level \(levelText(pokemon.level))" : "")
    }

    public func detail(_ state: State) -> String {
        let now = switch state {
        case .applied: "The file has it the other way round."
        case .inFile: "The file says so too by now."
        case .noCopy: "The last import has no copy with this CP, level and IVs."
        }
        return (copy.pokemon.isShadow ? "Is a shadow. " : "Is not a shadow. ") + now
    }

    /// Of an import. Nil without corrections.
    public static func summary(_ states: some Collection<State>) -> (title: String, detail: String)? {
        guard !states.isEmpty else { return nil }
        let applied = states.count { $0 == .applied }, inFile = states.count { $0 == .inFile }, lost = states.count { $0 == .noCopy }
        let parts = [inFile == 0 ? nil : "The file has \(inFile) right by now.",
                     lost == 0 ? nil : "\(lost) found no copy with the same CP, level and IVs."].compactMap(\.self)
        return ("\(applied == 0 ? "No" : "\(applied)") \(applied == 1 || states.count == 1 ? "correction" : "corrections") of yours applied",
                (["They say what is a shadow and what is not."] + parts).joined(separator: " "))
    }
}
