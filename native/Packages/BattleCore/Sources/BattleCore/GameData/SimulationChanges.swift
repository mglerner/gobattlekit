import Foundation

/// What a battle simulation reads, compared between two PvPoke gamemasters: the one that battles were simulated with
/// and another. For telling whether results still hold for one species.
///
/// Anything that differs counts, also a field this code does not know. Left out are only the fields that gopvpsim's
/// simulator does not read, the default IVs of other leagues, and moves in a movepool that the simulated moveset does not use.
public struct SimulationChanges: Sendable {
    // gopvpsim's NON_SIM_POKEMON_FIELDS and NON_SIM_MOVE_FIELDS in scripts/sweep_cache.py. If they change there,
    // hashes made with these stop agreeing with its own, and results look older than the game data when they are not.
    public static let ignoredSpeciesFields: Set = ["dex", "buddyDistance", "thirdMoveCost", "released", "searchPriority", "nicknames"]
    public static let ignoredMoveFields: Set = ["archetype", "abbreviation"]
    private static let movepools = ["fastMoves", "chargedMoves", "eliteMoves", "legacyMoves", "extraChargedMoves"]

    private struct Side: Sendable {
        /// Only species and moves that differ in some way, to keep this small.
        var species: [String: [String: RawJSON]] = [:]
        var moves: [String: [String: RawJSON]] = [:]
    }
    private let before, after: Side
    /// Species and the forms they change into in battle.
    private let forms: [String: Set<String>]
    /// Moves that a change of form brings, such as Cramorant's missiles.
    private let formMoves: [String: Set<String>]

    /// Nil if either is not a gamemaster. Blocking: takes a moment.
    public init?(from before: Data, to after: Data) {
        guard var before = Self.side(before), var after = Self.side(after) else { return nil }
        forms = Self.forms(before).merging(Self.forms(after)) { $0.union($1) }
        formMoves = Self.formMoves(before).merging(Self.formMoves(after)) { $0.union($1) }
        for (id, fields) in before.species where after.species[id] == fields { (before.species[id], after.species[id]) = (nil, nil) }
        for (id, fields) in before.moves where after.moves[id] == fields { (before.moves[id], after.moves[id]) = (nil, nil) }
        (self.before, self.after) = (before, after)
    }

    /// Whether anything that a simulation of this species with this moveset in this league read is different now.
    public func affects(_ id: SpeciesID, _ moveset: DiveMoveset, in league: League) -> Bool {
        let ids = [id.rawValue] + (forms[id.rawValue] ?? [])
        return ids.contains { isChanged($0, moveset, league) }
    }

    private func isChanged(_ id: String, _ moveset: DiveMoveset, _ league: League) -> Bool {
        var used = Set([moveset.fast] + moveset.charged)
        if let old = before.species[id], let new = after.species[id] {
            guard Self.compared(old, league) == Self.compared(new, league),
                  Self.pool(old).intersection(used) == Self.pool(new).intersection(used) else { return true }
        } else if before.species[id] != nil || after.species[id] != nil {
            return true
        }
        used.formUnion(formMoves[id] ?? [])
        return used.contains { before.moves[$0] != after.moves[$0] }
    }

    /// Without the movepools, and of the IVs that PvPoke gives an opponent only those of the league. (gopvpsim reads the ones for level 40
    /// only in battles that end there.)
    private static func compared(_ fields: [String: RawJSON], _ league: League) -> [String: RawJSON] {
        var fields = fields.filter { !movepools.contains($0.key) }
        fields["defaultIVs"] = fields["defaultIVs"]?["cp\(league.maxCP)"]
        return fields
    }

    private static func pool(_ fields: [String: RawJSON]) -> Set<String> {
        Set(movepools.flatMap { name -> [String] in
            guard case .array(let moves)? = fields[name] else { return [] }
            return moves.compactMap(\.string)
        })
    }

    private static func side(_ gamemaster: Data) -> Side? {
        guard let json = RawJSON(gamemaster), case .array(let species)? = json["pokemon"], case .array(let moves)? = json["moves"] else { return nil }
        func fields(_ entry: RawJSON, without ignored: Set<String>) -> [String: RawJSON] {
            Dictionary((entry.members ?? []).filter { !ignored.contains($0.key) }.map { ($0.key, $0.value) }) { $1 }
        }
        var side = Side()
        for entry in species { if let id = entry["speciesId"]?.string { side.species[id] = fields(entry, without: ignoredSpeciesFields) } }
        for entry in moves { if let id = entry["moveId"]?.string { side.moves[id] = fields(entry, without: ignoredMoveFields) } }
        return side.species.isEmpty || side.moves.isEmpty ? nil : side
    }

    /// Both ways, because some forms only name the one they come from.
    private static func forms(_ side: Side) -> [String: Set<String>] {
        var forms: [String: Set<String>] = [:]
        for (id, fields) in side.species {
            guard let other = fields["formChange"]?["alternativeFormId"]?.string, other != id else { continue }
            forms[id, default: []].insert(other)
            forms[other, default: []].insert(id)
        }
        return forms
    }

    private static func formMoves(_ side: Side) -> [String: Set<String>] {
        side.species.compactMapValues { fields in
            // "ANY" is no move, so nothing about it can differ.
            fields["formChange"]?["moveId"]?.string.map { [$0] }
        }
    }
}
