/// A Pokemon that meets at least one target.
public struct TargetHit: Hashable, Sendable {
    public let pokemon: OwnedPokemon
    /// What it is now. Differs from the species that was checked if it still has to evolve.
    public let species: SpeciesID
    /// As the species that was checked, powered up from its present level.
    public let stats: LeveledStats
    /// Stat product rank as that species; nil unless a target asks for one.
    public let rank: Int?
    /// Names of the targets it meets, in the order of the target set.
    public let matched: [String]
}

/// A spread that meets a target.
public struct QualifyingSpread: Hashable, Sendable {
    public let rank: Int
    public let ivs: IVs
    public let stats: LeveledStats
}

/// Compares Pokemon and spreads with targets under one league's rules. Ported from
/// src/gobattlekit/data/iv_checker.py.
///
/// The Python app always uses level 51 and 5/6 for shadow defense; pass `League.bestBuddyMaxLevel` and
/// `.legacyFiveSixths` to agree with it.
///
/// Aegislash (Blade) is as in the Python: ranks and badges round it down to a whole level, the stats that
/// targets are compared with do not.
public struct TargetChecker: Sendable {
    public let species: SpeciesTable
    public let league: League
    public let maxLevel: Double
    public let shadowDefense: ShadowDefense

    public init(species: SpeciesTable, league: League, maxLevel: Double, shadowDefense: ShadowDefense = .game) {
        self.species = species
        self.league = league
        self.maxLevel = maxLevel
        self.shadowDefense = shadowDefense
    }

    /// The hits by the species they would be built as, each list in the order of `owned`.
    ///
    /// A species with targets of its own, in any league, is only checked as itself. Any other is checked as
    /// each species it can evolve into that has targets, final or not.
    ///
    /// A Pokemon that is already above `maxLevel` or over the CP cap gives no hit. At a cap of 50 that
    /// includes a best buddy that was scanned at level 50.5 or 51.
    public func hits(for owned: [OwnedPokemon], targets: TargetSet) -> [SpeciesID: [TargetHit]] {
        let evolutions = evolutions(with: targets)
        var ranks: [SpeciesID: RankTable] = [:]
        var hits: [SpeciesID: [TargetHit]] = [:]
        for pokemon in owned {
            guard let current = species.id(named: pokemon.species) else { continue }
            for id in candidates(for: pokemon, current, targets: targets, evolutions: evolutions) {
                guard let items = targets[id]?.items(in: league),
                      let stats = stats(of: id, pokemon.ivs, from: pokemon.level) else { continue }
                if ranks[id] == nil, items.contains(where: { $0.target?.onlyTop != nil }) {
                    ranks[id] = rankTable(of: id)
                }
                let rank = ranks[id]?.rank(of: pokemon.ivs)
                let matched = items.filter { $0.target?.matches(stats.stats, pokemon.ivs, rank: rank) ?? false }
                guard !matched.isEmpty else { continue }
                hits[id, default: []].append(TargetHit(pokemon: pokemon, species: current, stats: stats, rank: rank,
                                                       matched: matched.map(\.name)))
            }
        }
        return hits
    }

    /// One optional badge for each hit of a displayed group, all built as `id`.
    public func badges(for hits: [TargetHit], as id: SpeciesID) -> [ParetoBadge?] {
        guard let entry = species[id] else { return hits.map { _ in nil } }
        // From level 1, like the universe, not from the present level.
        let points = hits.map { hit in
            IVMath.comparisonStats(species: id, entry.base, hit.pokemon.ivs, maxLevel: maxLevel, maxCP: league.maxCP,
                                   shadow: entry.isShadow, shadowDefense: shadowDefense)?.stats ?? hit.stats.stats
        }
        let universe = IVMath.allStats(species: id, entry.base, maxLevel: maxLevel, maxCP: league.maxCP,
                                       shadow: entry.isShadow, shadowDefense: shadowDefense)
        return paretoBadges(hits: points, universe: universe)
    }

    /// The spreads that meet a target, best rank first.
    public func qualifying(_ target: Target, for id: SpeciesID) -> [QualifyingSpread] {
        guard let ranks = rankTable(of: id) else { return [] }
        return IVs.all.compactMap { ivs in
            guard let rank = ranks.rank(of: ivs), let stats = stats(of: id, ivs),
                  target.matches(stats.stats, ivs, rank: rank) else { return nil }
            return QualifyingSpread(rank: rank, ivs: ivs, stats: stats)
        }.sorted { $0.rank < $1.rank }
    }

    /// The spreads that meet at least one of the targets, in the order of `IVs.all`.
    public func qualifying(anyOf targets: [Target], for id: SpeciesID) -> [IVs] {
        let ranks = targets.contains { $0.onlyTop != nil } ? rankTable(of: id) : nil
        return IVs.all.filter { ivs in
            guard let stats = stats(of: id, ivs) else { return false }
            return targets.contains { $0.matches(stats.stats, ivs, rank: ranks?.rank(of: ivs)) }
        }
    }

    /// The species a Pokemon is checked as; see `hits(for:targets:)`. `evolutions` is `evolutions(with:)`.
    func candidates(for pokemon: OwnedPokemon, _ current: SpeciesID, targets: TargetSet,
                    evolutions: [SpeciesID: [SpeciesID]]) -> [SpeciesID] {
        (targets[current] != nil ? [current] : evolutions[current] ?? []).filter { allowsGender(of: pokemon, as: $0) }
    }

    func stats(of id: SpeciesID, _ ivs: IVs, from level: Double = 1) -> LeveledStats? {
        guard let entry = species[id] else { return nil }
        return IVMath.stats(entry.base, ivs, from: level, maxLevel: maxLevel, maxCP: league.maxCP,
                            shadow: entry.isShadow, shadowDefense: shadowDefense)
    }

    func rankTable(of id: SpeciesID) -> RankTable? {
        guard let entry = species[id] else { return nil }
        return RankTable(species: id, entry.base, maxLevel: maxLevel, maxCP: league.maxCP, shadow: entry.isShadow,
                         shadowDefense: shadowDefense)
    }

    /// For each species, the later members of its evolution lines that have targets, by id.
    ///
    /// Known to be wrong for Burmy, as in Python: its three cloaks share the line of Mothim, so an earlier
    /// cloak is also checked against targets of a later one.
    func evolutions(with targets: TargetSet) -> [SpeciesID: [SpeciesID]] {
        var evolutions: [SpeciesID: Set<SpeciesID>] = [:]
        for line in species.evolution.lines.values {
            for (position, id) in line.enumerated() where targets[id] != nil {
                // The gamemaster lists some shadows under a parent that has no shadow of its own, such as
                // Munchlax for Snorlax (Shadow). A plain Pokemon never evolves into a shadow.
                for earlier in line[..<position] where species[earlier]?.isShadow == species[id]?.isShadow {
                    evolutions[earlier, default: []].insert(id)
                }
            }
        }
        return evolutions.mapValues { $0.sorted { $0.rawValue < $1.rawValue } }
    }

    /// Species that differ by gender are "X" for males and "X (Female)". An unknown gender may be either.
    private func allowsGender(of pokemon: OwnedPokemon, as id: SpeciesID) -> Bool {
        guard let gender = pokemon.gender, let name = species[id]?.name else { return true }
        let suffix = " (Female)"
        if name.hasSuffix(suffix) { return gender == .female }
        return gender == .male || species.id(named: name + suffix) == nil
    }
}
