import BattleCore
import Foundation

/// Everything that fits a query, for the league and the settings of one state of the app.
struct SearchResults: Sendable {
    struct SpeciesHit: Identifiable, Sendable {
        let species: Species
        /// "3 copies, 5 targets in Great League"
        let detail: String
        var id: SpeciesID { species.id }
    }
    struct CopyHit: Identifiable, Sendable {
        let copy: OwnedCopy
        /// Its place on that page, the best first.
        let position: Int
        /// The page to open. Nil if the game data does not know the Pokemon.
        let page: SpeciesID?
        let detail: String
        /// Nil if there are no targets, or it is not in the game data.
        let verdict: CopyVerdict?
        let types: [PokemonType]?
        var id: String { "\(copy.uid)/\(page?.rawValue ?? "")" }
        var ivText: String { "\(copy.pokemon.ivs.attack)/\(copy.pokemon.ivs.defense)/\(copy.pokemon.ivs.stamina)" }
    }
    struct TargetHit: Identifiable, Sendable {
        let target: CheckedTarget
        let species: Species
        var id: String { "\(species.id.rawValue)/\(target.id)" }
    }

    var species: [SpeciesHit] = []
    var copies: [CopyHit] = []
    var targets: [TargetHit] = []

    var isEmpty: Bool { species.isEmpty && copies.isEmpty && targets.isEmpty }

    /// Blocking.
    init(_ query: SearchQuery, index: SearchIndex, results: AppModel.Results, copies: [OwnedCopy]) {
        let engine = results.engine, league = engine.league.label
        /// Of the species that have copies in the box.
        var verdicts: [SpeciesID: SpeciesVerdict?] = [:]
        func verdict(_ id: SpeciesID) -> SpeciesVerdict? {
            if let known = verdicts[id] { return known }
            let verdict = results.box[id]
            verdicts[id] = .some(verdict)
            return verdict
        }
        let owned = Dictionary(grouping: copies) { engine.checker.species.id(named: $0.pokemon.species) }
        /// As many as its page will list. One that is checked as its evolution counts for itself too.
        func copyCount(_ id: SpeciesID) -> Int {
            if let known = verdict(id) { return known.copies.count }
            return engine.copies(of: id, in: engine.earlier(than: id).union([id]).flatMap { owned[$0] ?? [] }).count
        }

        if query.ivs == nil {
            species = index.species(query.name).map { species in
                let copies = copyCount(species.id), targets = engine.targets(for: species.id).count
                return SpeciesHit(species: species, detail: Self.count(copies, "copy", "copies") + ", "
                    + (targets == 0 && engine.switchedOffCount(for: species.id) > 0 ? "simulated targets switched off"
                        : Self.count(targets, "target", "targets").lowercased()) + " in \(league) League")
            }
            targets = engine.speciesWithTargets.flatMap { id -> [TargetHit] in
                guard let species = engine.checker.species[id] else { return [] }
                return engine.targets(for: id)
                    .filter { SearchIndex.Name(species.name + " " + $0.name).score(query.name) != nil }
                    .map { TargetHit(target: $0, species: species) }
            }
            .sorted { ($0.species.name, $0.target.name) < ($1.species.name, $1.target.name) }
        }

        self.copies = copies.filter { copy in
            let pokemon = copy.pokemon
            if let ivs = query.ivs, !"\(pokemon.ivs.attack)/\(pokemon.ivs.defense)/\(pokemon.ivs.stamina)".hasPrefix(ivs) { return false }
            return query.name.words.isEmpty || SearchIndex.Name(pokemon.species).score(query.name) != nil
        }
        .flatMap { copy -> [CopyHit] in
            let pages = engine.builds(of: copy.pokemon)
            guard !pages.isEmpty else { return [CopyHit(copy: copy, position: 0, page: nil, detail: "Not in the game data, so not checked.", verdict: nil, types: nil)] }
            return pages.map { page in
                let found = verdict(page), facts = copy.pokemon.cpText + ". "
                let position = found?.copies.firstIndex { $0.id == copy.id } ?? 0
                let checked = found.map { $0.noTargets ?? $0.copies[position].notedHeadline }
                let becomes = found.map { $0.species.name == copy.pokemon.species ? "" : "As \($0.species.name): " } ?? ""
                return CopyHit(copy: copy, position: position, page: page, detail: facts + becomes + (checked ?? "No targets in \(league) League."),
                               verdict: found.flatMap { $0.noTargets == nil ? $0.copies[position] : nil }, types: engine.checker.species[page]?.types)
            }
        }
        .sorted { ($0.page?.rawValue ?? "", $0.position, $0.copy.pokemon.species) < ($1.page?.rawValue ?? "", $1.position, $1.copy.pokemon.species) }
    }

    private static func count(_ count: Int, _ one: String, _ many: String) -> String {
        count == 0 ? "No \(many)" : "\(count) \(count == 1 ? one : many)"
    }
}
