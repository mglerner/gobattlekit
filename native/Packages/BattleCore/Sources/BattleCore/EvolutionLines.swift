/// Which final forms each species can evolve into. Ported from gopvpsim's src/gopvpsim/evolution_lines.py,
/// but keyed by id instead of display name.
///
/// It says what the gamemaster's families say, not what is possible in the game: Mega forms count as
/// finals, and a plain Munchlax lists Snorlax (Shadow), because no Munchlax (Shadow) exists. Gender is
/// not considered: any Lechonk lists Oinkologne (Female).
public struct EvolutionLines: Sendable {
    /// Every species on the way to a final form, root first and the final last. A final with several roots
    /// has the members of all of them, so this is not always a single path.
    public let lines: [SpeciesID: [SpeciesID]]
    private let finals: [SpeciesID: [SpeciesID]]

    /// The final forms a species can become, by display name. A final form gives itself, and so does a
    /// species without a line.
    public func finalForms(of id: SpeciesID) -> [SpeciesID] { finals[id] ?? [id] }

    init(_ entries: [Gamemaster.Entry], idByName: [String: SpeciesID]) {
        // The walk follows the ids as written, duplicates included; `species` then maps each to its species.
        let byID = Dictionary(entries.map { ($0.speciesId, $0) }, uniquingKeysWith: { $1 })
        func species(_ entry: Gamemaster.Entry) -> SpeciesID { idByName[entry.speciesName]! }

        var familyIDs: [String] = []
        var families: [String: [Gamemaster.Entry]] = [:]
        for entry in entries {
            guard let family = entry.family?.id, !family.isEmpty else { continue }
            if families[family] == nil { familyIDs.append(family) }
            families[family, default: []].append(entry)
        }

        var lines: [SpeciesID: [SpeciesID]] = [:]
        for familyID in familyIDs {
            for line in Self.lines(in: families[familyID]!, species: species) {
                let final = line.last!
                let known = lines[final]?.dropLast() ?? []
                lines[final] = known + line.dropLast().filter { !known.contains($0) } + [final]
            }
        }

        // Finals that name a parent which does not list them: Galarian Weezing, Shadow Snorlax, and the
        // female forms, whose parent lists the male twice. Climb from each to its root.
        for entry in entries where lines[species(entry)] == nil && entry.evolutions.isEmpty {
            guard var parent = entry.parent else { continue }
            var line = [species(entry)]
            var seen: Set<String> = []
            while seen.insert(parent).inserted, let above = byID[parent] {
                line.insert(species(above), at: 0)
                guard let next = above.parent else { break }
                parent = next
            }
            lines[species(entry)] = line
        }

        var finals: [SpeciesID: Set<SpeciesID>] = [:]
        for (final, line) in lines {
            for member in line { finals[member, default: []].insert(final) }
        }
        let names = Dictionary(idByName.map { ($1, $0) }, uniquingKeysWith: { $1 })
        self.lines = lines
        self.finals = finals.mapValues { $0.sorted { names[$0]! < names[$1]! } }
    }

    /// Every path from a root of one family to a final form.
    private static func lines(in family: [Gamemaster.Entry],
                              species: (Gamemaster.Entry) -> SpeciesID) -> [[SpeciesID]] {
        let members = Dictionary(family.map { ($0.speciesId, $0) }, uniquingKeysWith: { $1 })
        var lines: [[SpeciesID]] = []
        var visited: Set<String> = []

        func walk(_ id: String, after path: [SpeciesID]) {
            guard let entry = members[id] else { return }
            let path = path + [species(entry)]
            // A final is reached again from each further root (Burmy's three cloaks all become Mothim).
            // Any other species is walked once, which is what stops a cycle.
            if entry.evolutions.isEmpty {
                visited.insert(id)
                lines.append(path)
            } else if visited.insert(id).inserted {
                for evolution in entry.evolutions { walk(evolution, after: path) }
            }
        }
        for root in family where root.parent == nil { walk(root.speciesId, after: []) }
        return lines
    }
}

extension Gamemaster.Entry {
    /// Nil also where the gamemaster has an empty string.
    fileprivate var parent: String? { family?.parent.flatMap { $0.isEmpty ? nil : $0 } }
    fileprivate var evolutions: [String] { family?.evolutions ?? [] }
}
