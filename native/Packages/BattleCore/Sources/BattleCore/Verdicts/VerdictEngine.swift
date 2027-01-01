import Foundation

/// A set of targets to check against, and where it comes from.
public struct TargetSource: Sendable {
    public let set: TargetSet
    public let origin: TargetSet.Origin
    /// By league, for the generated ones.
    public let vintages: [League: BundledTargets.Vintage]
    /// The set as it was before `droppingGenerated()`, so that nobody says that there is nothing. Nil if nothing was dropped.
    private let whole: TargetSet?
    private let bundled: BundledTargets?
    /// Species whose own game data is not what the generated targets were computed with.
    private let changed: Set<SpeciesID>

    public init(_ bundled: BundledTargets, changed: Set<SpeciesID> = []) {
        self.init(bundled.targets, .bundled, bundled.vintages, whole: nil, bundled: bundled, changed: changed)
    }

    public init(user targets: [UserTarget], species: SpeciesTable) {
        self.init(TargetSet(targets, species: species), .user, [:], whole: nil)
    }

    private init(_ set: TargetSet, _ origin: TargetSet.Origin, _ vintages: [League: BundledTargets.Vintage], whole: TargetSet?,
                 bundled: BundledTargets? = nil, changed: Set<SpeciesID> = []) {
        (self.set, self.origin, self.vintages, self.whole) = (set, origin, vintages, whole)
        (self.bundled, self.changed) = (bundled, changed)
    }

    /// For a user who switched the simulated targets off.
    public func droppingGenerated() -> TargetSource {
        TargetSource(set.droppingGenerated(), origin, vintages, whole: whole ?? set, bundled: bundled, changed: changed)
    }

    func label(of id: SpeciesID, in league: League, target name: String) -> BundledTargets.Label? {
        bundled?.label(of: id, in: league, target: name)
    }

    func hasChanged(_ id: SpeciesID) -> Bool { changed.contains(id) }

    func droppedCount(for id: SpeciesID, in league: League) -> Int {
        whole.map { ($0[id]?.items(in: league)?.count ?? 0) - (set[id]?.items(in: league)?.count ?? 0) } ?? 0
    }

    func hasDropped(in league: League) -> Bool {
        whole?.entries.contains { entry in entry.id.map { droppedCount(for: $0, in: league) > 0 } ?? false } ?? false
    }
}

/// The only maker of verdicts: one league, one level cap, one choice of targets.
///
/// The one exception to the level cap: at a cap of 50, a copy that is above it already, at 50.5 or 51, must be a best
/// buddy. It is checked and ranked at a cap of 51, and its verdict says so.
///
/// Which species a copy is checked as, and what meets a target, is `TargetChecker`'s rule, applied to each
/// source of targets apart; a copy is then a hit if it is one in any source. A copy also has a place among those of what it can become
/// and that has builds, with or without targets: see `builds(of:)`. Mega and Primal forms are not in that rule, which is
/// Python's: a copy is checked as those too, beside what it is checked as anyway, because it stays what it is.
public struct VerdictEngine: Sendable {
    public let checker: TargetChecker
    /// For copies that are above the level cap of `checker` already. Nil if none can be.
    private let bestBuddyChecker: TargetChecker?
    private let earlier: [SpeciesID: Set<SpeciesID>]
    /// The Mega and Primal forms that a Pokemon can take, now or once it has evolved.
    private let temporary: [SpeciesID: [SpeciesID]]
    /// What it is or can become that has builds, for each species.
    private let buildable: [SpeciesID: [SpeciesID]]
    private let speciesWithBuilds: Set<SpeciesID>
    private let sources: [(source: TargetSource, evolutions: [SpeciesID: [SpeciesID]])]
    private let dex: DexNumbers
    private let formOverLimit: FormOverLimit

    /// - Parameters:
    ///   - bestBuddy: Power up to level 51 also where the league's normal cap is 50.
    ///   - speciesWithBuilds: In this league.
    ///   - formOverLimit: Another rule than the app's, for tests.
    public init(species: SpeciesTable, dex: DexNumbers, league: League, bestBuddy: Bool, sources: [TargetSource],
                speciesWithBuilds: Set<SpeciesID> = [], formOverLimit: FormOverLimit = .rule) {
        self.formOverLimit = formOverLimit
        checker = TargetChecker(species: species, league: league,
                                maxLevel: bestBuddy ? League.bestBuddyMaxLevel : league.maxLevel)
        bestBuddyChecker = checker.maxLevel >= League.bestBuddyMaxLevel ? nil
            : TargetChecker(species: species, league: league, maxLevel: League.bestBuddyMaxLevel)
        var earlier: [SpeciesID: Set<SpeciesID>] = species.evolution.lines.values.reduce(into: [:]) { earlier, line in
            for (position, id) in line.enumerated() { earlier[id, default: []].formUnion(line[..<position]) }
        }
        var temporary: [SpeciesID: [SpeciesID]] = [:]
        for form in species.all {
            // Not what the families say of it: see `TemporaryForm`.
            guard let base = form.temporary?.base else { continue }
            earlier[form.id] = earlier[base, default: []].union([base])
            for id in earlier[form.id]! { temporary[id, default: []].append(form.id) }
        }
        (self.earlier, self.temporary, self.speciesWithBuilds) = (earlier, temporary, speciesWithBuilds)
        var buildable: [SpeciesID: [SpeciesID]] = [:]
        for id in speciesWithBuilds.sorted(by: { $0.rawValue < $1.rawValue }) where !id.isTemporaryForm {
            for now in earlier[id, default: []].union([id]) where species[now]?.isShadow == species[id]?.isShadow { buildable[now, default: []].append(id) }
        }
        self.buildable = buildable
        self.dex = dex
        let checker = checker
        self.sources = sources.map { ($0, checker.evolutions(with: $0.set)) }
    }

    public var league: League { checker.league }

    /// Every species with a target in this league.
    public var speciesWithTargets: Set<SpeciesID> {
        Set(sources.flatMap { source, _ in
            source.set.entries.compactMap { entry in entry.items(in: league)?.isEmpty == false ? entry.id : nil }
        })
    }

    /// How many targets of a species are not used because simulated targets are switched off.
    public func switchedOffCount(for id: SpeciesID) -> Int { sources.reduce(0) { $0 + $1.source.droppedCount(for: id, in: league) } }

    public func targets(for id: SpeciesID) -> [CheckedTarget] {
        sources.flatMap { source, _ in
            (source.set[id]?.items(in: league) ?? []).map { item in
                let provenance = item.provenance(in: source.origin)
                return CheckedTarget(
                    id: "\(source.origin).\(item.name)",
                    name: provenance == .generated ? Self.shownName(item.name, item.target) : source.origin == .bundled ? Self.withoutCondition(item.name) : item.name,
                    target: item.target, provenance: provenance,
                    source: item.target?.source ?? source.set[id]?.sources,
                    vintage: provenance == .generated ? source.vintages[league] : nil,
                    label: source.label(of: id, in: league, target: item.name),
                    hasChangedSince: provenance == .generated && source.hasChanged(id))
            }
        }
    }

    /// The whole box, with every copy in at least one place.
    public func box(_ copies: [OwnedCopy]) -> BoxVerdict {
        var species: Set<SpeciesID> = []
        var unrecognized: [OwnedCopy] = []
        for copy in copies {
            let places = builds(of: copy.pokemon)
            if places.isEmpty { unrecognized.append(copy) }
            species.formUnion(places)
        }
        // A row lists what the page of its species lists, also a copy that is checked as something else.
        let bySpecies = Dictionary(grouping: copies) { checker.species.id(named: $0.pokemon.species) }
        let verdicts = species.compactMap { id -> SpeciesVerdict? in
            let near = earlier(than: id).union([id]).flatMap { bySpecies[$0] ?? [] }
            return verdict(for: id, copies: self.copies(of: id, in: near))
        }
            .sorted { ($0.species.name, $0.id.rawValue) < ($1.species.name, $1.id.rawValue) }
        let checked = Set(verdicts.flatMap { $0.copies.filter { !$0.targets.isEmpty }.map(\.id) })
        let left = Dictionary(grouping: verdicts.flatMap(\.copies).filter { !checked.contains($0.id) }, by: \.id)
        func isOver(_ copy: CopyVerdict) -> Bool { if case .overCP = copy.build { true } else { false } }
        let past = left.filter { $0.value.allSatisfy(isOver) }
        return BoxVerdict(
            league: league,
            hits: verdicts.filter { $0.hitCount > 0 },
            possible: verdicts.filter { $0.hitCount == 0 && $0.possibleCount > 0 },
            misses: verdicts.filter { !$0.targets.isEmpty && $0.hitCount == 0 && $0.possibleCount == 0 },
            switchedOff: verdicts.filter { $0.targets.isEmpty && $0.switchedOffCount > 0 },
            withoutTargets: verdicts.filter { $0.targets.isEmpty && $0.switchedOffCount == 0 },
            hasSwitchedOff: sources.contains { $0.source.hasDropped(in: league) },
            unrecognized: unrecognized,
            copyCount: copies.count,
            hitCopyCount: Set(verdicts.flatMap { $0.copies.filter { $0.metCount > 0 }.map(\.id) }).count,
            checkedCopies: checked,
            pastCap: Set(past.keys),
            pastCapEvolved: Set(past.filter { $0.value.allSatisfy { $0.evolvesFrom != nil } }.keys),
            withoutData: verdicts.filter { $0.targets.isEmpty && $0.switchedOffCount == 0 && !speciesWithBuilds.contains($0.id) },
            speciesCount: Set(copies.map { copy in checker.species.id(named: copy.pokemon.species).flatMap { checker.species[$0]?.unshadowedName } ?? copy.pokemon.species }).count)
    }

    /// The species a copy is shown under: what it is checked as, and what it is or can become that has builds. Itself if there is neither.
    /// Empty if the gamemaster does not know it.
    public func builds(of pokemon: OwnedPokemon) -> [SpeciesID] {
        guard let current = checker.species.id(named: pokemon.species) else { return [] }
        var builds: [SpeciesID] = []
        for (source, evolutions) in sources {
            for id in checker.candidates(for: pokemon, current, targets: source.set, evolutions: evolutions)
            where !builds.contains(id) && (id == current || !id.isTemporaryForm) && hasTargets(source, id) { builds.append(id) }
        }
        builds += (buildable[current] ?? []).filter { !builds.contains($0) && checker.allowsGender(of: pokemon, as: $0) }
        if builds.isEmpty { builds = [current] }
        return builds + temporaryForms(of: current).map(\.id).filter { id in
            (speciesWithBuilds.contains(id) || sources.contains { hasTargets($0.source, id) }) && checker.allowsGender(of: pokemon, as: id)
        }
    }

    private func hasTargets(_ source: TargetSource, _ id: SpeciesID) -> Bool { source.set[id]?.items(in: league)?.isEmpty == false }

    /// The Mega and Primal forms that a Pokemon can take, now or once it has evolved, by name. None for a shadow.
    public func temporaryForms(of id: SpeciesID) -> [Species] {
        (checker.species[id]?.isShadow == false ? temporary[id] ?? [] : []).compactMap { checker.species[$0] }
    }

    /// What can evolve into this species, whatever the gender. Also for one in the middle of a line, such as Wartortle.
    /// For a Mega or Primal form, the Pokemon that takes it and what evolves into that.
    public func earlier(than id: SpeciesID) -> Set<SpeciesID> { earlier[id] ?? [] }

    /// The copies that are this species, can evolve into it, or can take this form.
    public func copies(of id: SpeciesID, in all: [OwnedCopy]) -> [OwnedCopy] {
        let line = earlier(than: id)
        return all.filter { copy in
            guard let current = checker.species.id(named: copy.pokemon.species) else { return false }
            if current == id { return true }
            return line.contains(current) && checker.species[current]?.isShadow == checker.species[id]?.isShadow
                && checker.allowsGender(of: copy.pokemon, as: id)
        }
    }

    /// - Parameter copies: Copies of the species, or of what evolves into it: see `builds(of:)`.
    public func verdict(for id: SpeciesID, copies: [OwnedCopy]) -> SpeciesVerdict? {
        guard let species = checker.species[id], let ranks = checker.rankTable(of: id) else { return nil }
        let targets = targets(for: id)
        let all = IVs.all.compactMap { ivs in checker.stats(of: id, ivs).map { (ivs: ivs, stats: $0.stats) } }
        let counts = targets.map { target in
            (target.id, all.count { target.target?.matches($0.stats, $0.ivs, rank: ranks.rank(of: $0.ivs)) ?? false })
        }
        let bestBuddyRanks = copies.contains { isAboveLevelCap($0.pokemon) } ? bestBuddyChecker?.rankTable(of: id) : nil
        let verdicts = copies.map { copy in
            if let bestBuddyChecker, let bestBuddyRanks, isAboveLevelCap(copy.pokemon), !isLowered(copy.pokemon, as: species) {
                return verdict(on: copy, as: species, targets, bestBuddyRanks, bestBuddyChecker)
            }
            return verdict(on: copy, as: species, targets, ranks, checker)
        }
        return SpeciesVerdict(
            species: species, league: league, maxLevel: checker.maxLevel, targets: targets, switchedOffCount: switchedOffCount(for: id),
            copies: verdicts.sorted(by: Self.precedes),
            lines: Self.lines(all.map(\.stats) + verdicts.compactMap { $0.stats?.stats }, targets),
            qualifyingCounts: Dictionary(counts, uniquingKeysWith: { first, _ in first }),
            caveat: Self.caveat(for: id))
    }

    /// For copies that would meet at least one of the targets.
    public func search(for id: SpeciesID, targets: [CheckedTarget]) -> SearchVerdict {
        let qualifying = checker.qualifying(anyOf: targets.compactMap(\.target), for: id)
        guard !qualifying.isEmpty, let species = checker.species[id] else { return .nothingQualifies }
        return SearchString(species: species, dex: dex[id], qualifying: qualifying).map(SearchVerdict.found) ?? .notSearchable
    }

    // MARK: -

    /// Only a best buddy gets there. A level that no Pokemon has is not above the cap.
    private func isAboveLevelCap(_ pokemon: OwnedPokemon) -> Bool {
        !pokemon.hasNoCP && pokemon.level > checker.maxLevel && CPMultiplier.index(of: pokemon.level) != nil
    }

    private func verdict(on copy: OwnedCopy, as species: Species, _ targets: [CheckedTarget],
                         _ ranks: RankTable, _ checker: TargetChecker) -> CopyVerdict {
        let pokemon = copy.pokemon
        var build = build(pokemon, as: species, ranks, checker), scaledFrom: Double?
        if isLowered(pokemon, as: species), let stats = checker.stats(of: species.id, pokemon.ivs), let rank = ranks.rank(of: pokemon.ivs) {
            (build, scaledFrom) = (.fits(stats, rank: rank), pokemon.level)
        }
        var results: [TargetVerdict] = []
        let mayBePastCap = pokemon.hasNoCP && canBePastCap(species, pokemon.ivs) && !isScaledDown(species)
        if case .fits(let stats, let rank) = build {
            results = targets.map { target in
                let outcome = outcome(of: target.target, stats.stats, pokemon.ivs, rank)
                // A miss stays one: past the cap it would not be checked at all.
                return TargetVerdict(target: target, outcome: outcome == .met && mayBePastCap ? .metIfUnderCap : outcome)
            }
        }
        let current = checker.species.id(named: pokemon.species)
        return CopyVerdict(copy: copy, evolvesFrom: current == species.id ? nil : pokemon.species, build: build,
                           targets: results, switchedOffCount: switchedOffCount(for: species.id), mayBePastCap: mayBePastCap, scaledFrom: scaledFrom, alwaysFits: isScaledDown(species),
                           builtAs: species, league: league,
                           maxLevel: checker.maxLevel, isBestBuddy: checker.maxLevel > self.checker.maxLevel)
    }

    /// Whether the game would lower one that is over the limit.
    func isScaledDown(_ species: Species) -> Bool { species.temporary != nil && formOverLimit == .scaledDown }

    /// Whether it lowers this one, whose level and CP are known.
    private func isLowered(_ pokemon: OwnedPokemon, as species: Species) -> Bool {
        guard isScaledDown(species), !pokemon.hasNoCP, let level = CPMultiplier.table.first(where: { $0.level == pokemon.level }) else { return false }
        return IVMath.cp(species.base, pokemon.ivs, at: level) > league.maxCP
    }

    /// Whether some level gives these IVs more than the league allows.
    private func canBePastCap(_ species: Species, _ ivs: IVs) -> Bool {
        IVMath.cp(species.base, ivs, at: CPMultiplier.table.last!) > league.maxCP
    }

    private func build(_ pokemon: OwnedPokemon, as species: Species, _ ranks: RankTable,
                       _ checker: TargetChecker) -> CopyVerdict.Build {
        // Without a CP: as if it were under the cap. `mayBePastCap` says that this was assumed.
        guard let level = pokemon.hasNoCP ? CPMultiplier.table[0]
            : CPMultiplier.table.first(where: { $0.level == pokemon.level }) else { return .unknownLevel }
        guard let stats = checker.stats(of: species.id, pokemon.ivs, from: level.level),
              let rank = ranks.rank(of: pokemon.ivs)
        else { return .overCP(IVMath.cp(species.base, pokemon.ivs, at: level)) }
        return .fits(stats, rank: rank)
    }

    /// Agrees with `Target.matches`, which has the last word.
    private func outcome(of target: Target?, _ stats: StatTriple, _ ivs: IVs, _ rank: Int) -> TargetVerdict.Outcome {
        guard let target else { return .unreadable }
        if target.matches(stats, ivs, rank: rank) { return .met }
        var shortfalls: [Shortfall] = Stat.allCases.compactMap { stat in
            let gap = stat.floor(in: target) - stat.value(in: stats)
            return gap > 0 ? .below(stat, by: gap) : nil
        }
        if let allowed = target.ivs, !allowed.contains(ivs) { shortfalls.append(.notListed(count: allowed.count)) }
        if let top = target.onlyTop, rank > top { shortfalls.append(.rank(rank, needed: top)) }
        // Not empty: `matches` checks these same conditions, except for a floor of NaN, which nothing meets.
        return shortfalls.isEmpty ? .unreadable : .missed(shortfalls)
    }

    private static func lines(_ all: [StatTriple], _ targets: [CheckedTarget]) -> [StatLine] {
        return Stat.allCases.compactMap { stat in
            let ticks = targets.compactMap { target -> StatLine.Tick? in
                guard let floor = target.target.map(stat.floor), floor > 0, floor.isFinite else { return nil }
                return .init(id: target.id, name: target.name, value: floor)
            }.sorted { $0.value < $1.value }
            let values = all.map(stat.value) + ticks.map(\.value)
            guard let low = values.min(), let high = values.max() else { return nil }
            return StatLine(stat: stat, range: low...high, ticks: ticks)
        }
    }

    /// Most targets met first, then IV rank; unchecked copies go last, in their given order. Only the order in which a page's copies are
    /// given to `CopyRanking`, which decides for the player and keeps this one in a tie.
    static func precedes(_ a: CopyVerdict, _ b: CopyVerdict) -> Bool {
        if a.metCount != b.metCount { return a.metCount > b.metCount }
        if a.possibleCount != b.possibleCount { return a.possibleCount > b.possibleCount }
        return (a.rank ?? .max) < (b.rank ?? .max)
    }

    /// "Gen bulk 145.10" from the threshold pipeline is "Defense 145.10" if defense is all that it asks for, else "Bulk 145.10".
    static func shownName(_ name: String, _ target: Target?) -> String {
        guard name.hasPrefix("Gen ") else { return name }
        let rest = name.dropFirst(4)
        if rest.hasPrefix("bulk "), let target, target.defense > 0, target.attack == 0, target.stamina == 0, target.ivs == nil, target.onlyTop == nil {
            return "Defense " + rest.dropFirst("bulk ".count)
        }
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }

    /// "General Bulk (def >= 120)" is "General Bulk": what it asks for is said beside it, in words.
    static func withoutCondition(_ name: String) -> String {
        name.replacing(/\s*\([^()]*(?:>=|<=)[^()]*\)$/, with: "")
    }

    static func caveat(for id: SpeciesID) -> String? {
        id == .aegislashBlade
            ? "Aegislash (Blade) is what the Shield form turns into in battle. These numbers treat Blade as powered up on its own, so its level and rank are not what you would see in a match."
            : nil
    }
}

extension TargetSet {
    /// The user's targets in the form that the checker reads.
    init(_ targets: [UserTarget], species: SpeciesTable) {
        var names: [String] = []
        var bySpecies: [String: [UserTarget]] = [:]
        for target in targets {
            if bySpecies[target.species] == nil { names.append(target.species) }
            bySpecies[target.species, default: []].append(target)
        }
        self.init(names.map { name in
            let leagues = League.allCases.compactMap { league -> RawJSON.Member? in
                let own = bySpecies[name]!.filter { $0.league == league }
                return own.isEmpty ? nil : .init(key: league.label, value: .object(own.map { .init(key: $0.name, value: $0.spec) }))
            }
            return Entry(key: name, id: species.id(named: name), json: .object(leagues))
        })
    }
}
