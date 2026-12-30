/// A ranked Pokemon with PvPoke's moves, as a round asks about it.
public struct Opponent: Hashable, Sendable, Identifiable {
    public let id: SpeciesID
    /// "Shadow Sableye"
    public let name: String
    /// One or two.
    public let types: [PokemonType]
    public let fast: FastMove
    /// Different ones, each of which the fast move can charge.
    public let charged: [ChargedMove]
    /// A throw may change its form, and with it the fast move.
    public let changesForm: Bool

    /// Whether questions of this kind have one true answer for it.
    public func supports(_ format: DrillFormat) -> Bool {
        switch format {
        case .read: true
        case .count: !charged.isEmpty
        // A second charged move, because the count of the first was just asked. For now only moves that leave time to think.
        case .call: charged.count > 1 && fast.turns >= 2
        case .callAgain: supports(.call) && !changesForm
        }
    }

    func charge(_ move: ChargedMove, from energy: Int = 0) -> EnergyCharge {
        EnergyCharge(start: energy, gain: fast.energyGain, cost: move.energy)
    }
}

/// Whom a round can be against: the ranked Pokemon of a league, best first. Shadow and normal with the same moves are one.
public struct Roster: Sendable {
    public let league: League
    public let opponents: [Opponent]

    /// Nil if there is no team among them.
    public init?(_ rankings: Rankings, moves: Moves, species: SpeciesTable, league: League) {
        struct Key: Hashable { let name: String, moveset: [String] }
        func key(_ ranked: RankedSpecies) -> Key { Key(name: species[ranked.id]?.unshadowedName ?? ranked.name, moveset: ranked.moveset) }
        var seen: [Key: Bool] = [:]  // whether a normal form has these moves
        for ranked in rankings.top { seen[key(ranked), default: false] = seen[key(ranked)] == true || species[ranked.id]?.isShadow != true }
        var used: Set<Key> = []
        self.league = league
        opponents = rankings.top.compactMap { ranked in
            let key = key(ranked)
            guard used.insert(key).inserted, let known = species[ranked.id], !known.types.isEmpty,
                  let fast = ranked.moveset.first.flatMap({ moves.fast[$0] }), fast.energyGain > 0 else { return nil }
            var charged: [ChargedMove] = []
            for id in ranked.moveset.dropFirst() {
                guard let move = moves.charged[id], 1...EnergyCharge.cap ~= move.energy, !charged.contains(move) else { continue }
                charged.append(move)
            }
            return Opponent(id: ranked.id, name: seen[key] == true ? key.name : "Shadow " + key.name, types: known.types, fast: fast,
                            charged: charged, changesForm: known.changesForm)
        }
        if team(notIn: []) == nil { return nil }
    }

    /// The highest ranked three that were not played yet, or the highest of all if no team is left. The third is one that can be
    /// asked everything that the third is asked.
    public func nextTeam(after played: Set<SpeciesID>) -> [Opponent] { team(notIn: played) ?? team(notIn: [])! }

    private func team(notIn played: Set<SpeciesID>) -> [Opponent]? {
        let left = opponents.filter { !played.contains($0.id) }
        func first(for place: Int, except chosen: [Opponent], where isGood: (Opponent) -> Bool = { _ in true }) -> Opponent? {
            left.first { one in !chosen.contains(one) && Round.plan[place].allSatisfy(one.supports) && isGood(one) }
        }
        guard let third = first(for: 2, except: []), let one = first(for: 0, except: [third]) else { return nil }
        let two = first(for: 1, except: [third, one]) { !Round.moveChoices([one, $0, third]).isEmpty }
        return two.map { [one, $0, third] }
    }
}
