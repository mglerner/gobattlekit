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
    /// False if PvPoke lists a charged move that cannot be asked about.
    public let knowsAllMoves: Bool
    /// A throw may change its form, and with it the fast move.
    public let changesForm: Bool

    init(id: SpeciesID, name: String, types: [PokemonType], fast: FastMove, charged: [ChargedMove], knowsAllMoves: Bool = true, changesForm: Bool = false) {
        (self.id, self.name, self.types, self.fast, self.charged) = (id, name, types, fast, charged)
        (self.knowsAllMoves, self.changesForm) = (knowsAllMoves, changesForm)
    }

    /// Whether questions of this kind have one true answer for it.
    public func supports(_ format: DrillFormat) -> Bool {
        switch format {
        case .read: true
        case .count: !charged.isEmpty
        case .nextThrow: !NextThrowQuestion.all(self).isEmpty
        case .canThrow: CanThrowQuestion.moves(self) != nil
        // A second charged move, because the count of the first was just asked. For now only moves that leave time to think.
        case .call: charged.count > 1 && fast.turns >= 2
        case .callAgain: supports(.call) && !changesForm
        case .timing: false
        }
    }

    func charge(_ move: ChargedMove, from energy: Int = 0) -> EnergyCharge {
        EnergyCharge(start: energy, gain: fast.energyGain, cost: move.energy)
    }

    func item(_ move: ChargedMove) -> MasteryItem { .count(fast: fast.id, charged: move.id) }
    func item(_ attack: PokemonType) -> MasteryItem { .read(attack, SortedTyping(types)!) }
}

/// Whom a round can be against: the ranked Pokemon of a league, best first. Shadow and normal with the same moves are one.
public struct Roster: Sendable {
    public let league: League
    public let opponents: [Opponent]
    private let picker: TeamPicker

    /// Nil if there is no team among them.
    public init?(_ rankings: Rankings, moves: Moves, species: SpeciesTable, league: League) {
        guard let picker = TeamPicker(rankings: rankings, moves: moves, changesForm: { species[$0]?.changesForm == true }) else { return nil }
        struct Key: Hashable { let name: String, fast: String?, charged: Set<String> }
        func key(_ ranked: RankedSpecies) -> Key {
            Key(name: species[ranked.id]?.unshadowedName ?? ranked.name, fast: ranked.moveset.first, charged: Set(ranked.moveset.dropFirst()))
        }
        var seen: [Key: Bool] = [:]  // whether a normal form has these moves
        for ranked in rankings.top { seen[key(ranked), default: false] = seen[key(ranked)] == true || species[ranked.id]?.isShadow != true }
        var used: Set<Key> = []
        (self.league, self.picker) = (league, picker)
        opponents = rankings.top.compactMap { ranked in
            let key = key(ranked)
            guard used.insert(key).inserted, SortedTyping(ranked.types) != nil, let known = CountableMoves(ranked, moves) else { return nil }
            return Opponent(id: ranked.id, name: seen[key] == true ? key.name : "Shadow " + key.name, types: ranked.types, fast: known.fast,
                            charged: known.charged, knowsAllMoves: known.isComplete, changesForm: species[ranked.id]?.changesForm == true)
        }
    }

    /// The three that are due the most, in the order of their questions; see `TeamPicker`.
    public func nextTeam(_ mastery: Mastery, on today: PracticeDay) -> [Opponent] {
        picker.nextTeam(mastery, on: today).map { ranked in opponents.first { $0.id == ranked.id }! }
    }
}
