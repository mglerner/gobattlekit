/// A species' base stats, as in the PvPoke gamemaster.
public struct BaseStats: Hashable, Sendable {
    public let attack: Int
    public let defense: Int
    public let stamina: Int

    /// Nil outside 0...100000, so nothing computed from base stats can overflow or be NaN.
    public init?(attack: Int, defense: Int, stamina: Int) {
        let valid = 0...100_000
        guard valid.contains(attack), valid.contains(defense), valid.contains(stamina) else { return nil }
        self.attack = attack
        self.defense = defense
        self.stamina = stamina
    }
}

/// Individual values (IVs): 0 to 15 in each stat.
public struct IVs: Hashable, Sendable {
    public let attack: Int
    public let defense: Int
    public let stamina: Int

    /// Nil if any value is outside 0...15.
    public init?(_ attack: Int, _ defense: Int, _ stamina: Int) {
        let valid = 0...15
        guard valid.contains(attack), valid.contains(defense), valid.contains(stamina) else { return nil }
        self.attack = attack
        self.defense = defense
        self.stamina = stamina
    }

    private init(index: Int) {
        attack = index / 256
        defense = index / 16 % 16
        stamina = index % 16
    }

    /// All 4096 spreads, ascending by attack, then defense, then stamina.
    public static let all: [IVs] = (0..<4096).map(IVs.init(index:))

    /// Position in `all`.
    var index: Int { attack * 256 + defense * 16 + stamina }

    public var sum: Int { attack + defense + stamina }
}

/// The three stats that spreads are compared on. Stamina is floored HP; the others are not floored.
public struct StatTriple: Hashable, Sendable {
    public let attack: Double
    public let defense: Double
    public let stamina: Int

    public init(attack: Double, defense: Double, stamina: Int) {
        self.attack = attack
        self.defense = defense
        self.stamina = stamina
    }

    /// Unfloored stat product, the quantity ranks are ordered by.
    public var product: Double { attack * defense * Double(stamina) }
}

/// A spread's stats at the level it would be powered up to.
public struct LeveledStats: Hashable, Sendable {
    public let level: Double
    public let cp: Int
    public let stats: StatTriple

    /// Floored attack x defense x stamina.
    public var statProduct: Int { Int(stats.product.rounded(.down)) }
    /// Floored defense x stamina.
    public var bulkProduct: Int { Int((stats.defense * Double(stats.stamina)).rounded(.down)) }
}

public enum League: String, CaseIterable, Sendable {
    case great, ultra, master

    public var maxCP: Int {
        switch self {
        case .great: 1500
        case .ultra: 2500
        case .master: 10000
        }
    }

    /// The highest level a Pokemon that is not a best buddy is built to.
    ///
    /// Same table as gopvpsim's `LEAGUES`: Master counts the best buddy level in, because without a
    /// CP cap everyone uses it.
    public var maxLevel: Double {
        switch self {
        case .great, .ultra: 50
        case .master: 51
        }
    }

    /// The highest level of a best buddy, in any league.
    public static let bestBuddyMaxLevel = 51.0
}

/// What a shadow's defense is multiplied by.
public enum ShadowDefense: Double, Sendable {
    /// 5/6 as the 32-bit float the game stores. Same constant as gopvpsim's `SHADOW_DEF_MULT`.
    case game = 0.8333333134651184
    /// 5/6 as a double, which the Python app uses. Only for comparing with it.
    case legacyFiveSixths = 0.8333333333333334
}

/// The IV maths, ported from src/gobattlekit/data/iv_checker.py; gopvpsim's is the same but for the
/// level caps and `ShadowDefense`. The order of floating-point operations is the Python's, so results
/// are the same doubles. Do not reorder.
///
/// `maxLevel` never has a default: pass `League.maxLevel`, or `League.bestBuddyMaxLevel` for a best buddy.
public enum IVMath {
    private static let shadowAttack = 6.0 / 5.0

    /// CP at one level; never below 10.
    public static func cp(_ base: BaseStats, _ ivs: IVs, at cpm: CPMultiplier) -> Int {
        let raw = Double(base.attack + ivs.attack)
            * Double(base.defense + ivs.defense).squareRoot()
            * Double(base.stamina + ivs.stamina).squareRoot()
            * cpm.squared
            / 10
        return max(10, Int(raw.rounded(.down)))
    }

    /// The LOWEST level that shows this CP, or nil if none does.
    public static func level(forCP cp: Int, _ base: BaseStats, _ ivs: IVs) -> Double? {
        for cpm in CPMultiplier.table {
            let computed = Self.cp(base, ivs, at: cpm)
            if computed == cp { return cpm.level }
            if computed > cp { return nil }
        }
        return nil
    }

    /// Stats at the highest level, from `startLevel` to `maxLevel`, whose CP fits under `maxCP`.
    /// Nil if the start level is already over the cap or above `maxLevel`, or is not a real level.
    ///
    /// Shadow scales attack and defense but not CP. Whole-level species are NOT rounded down here;
    /// see `comparisonStats`.
    public static func stats(_ base: BaseStats, _ ivs: IVs, from startLevel: Double = 1,
                             maxLevel: Double, maxCP: Int, shadow: Bool,
                             shadowDefense: ShadowDefense = .game) -> LeveledStats? {
        guard let start = CPMultiplier.index(of: startLevel) else { return nil }
        var best: (cpm: CPMultiplier, cp: Int)?
        for cpm in CPMultiplier.table[start...] {
            guard cpm.level <= maxLevel else { break }
            let cp = Self.cp(base, ivs, at: cpm)
            guard cp <= maxCP else { break }  // CP never falls as level rises
            best = (cpm, cp)
        }
        guard let (cpm, cp) = best else { return nil }
        return LeveledStats(
            level: cpm.level, cp: cp,
            stats: StatTriple(
                attack: Double(base.attack + ivs.attack) * cpm.value * (shadow ? shadowAttack : 1),
                defense: Double(base.defense + ivs.defense) * cpm.value * (shadow ? shadowDefense.rawValue : 1),
                stamina: Int((Double(base.stamina + ivs.stamina) * cpm.value).rounded(.down))))
    }

    /// Stats as ranks and badges compare them: powered up from level 1, and Aegislash (Blade) by
    /// `legacyBladeWholeLevelStats`. Nil if the spread is over the cap even at level 1.
    public static func comparisonStats(species: SpeciesID, _ base: BaseStats, _ ivs: IVs, maxLevel: Double,
                                       maxCP: Int, shadow: Bool,
                                       shadowDefense: ShadowDefense = .game) -> LeveledStats? {
        if species == .aegislashBlade {
            return legacyBladeWholeLevelStats(base, ivs, maxLevel: maxLevel, maxCP: maxCP, shadow: shadow,
                                              shadowDefense: shadowDefense)
        }
        return stats(base, ivs, maxLevel: maxLevel, maxCP: maxCP, shadow: shadow, shadowDefense: shadowDefense)
    }

    /// Aegislash (Blade) powered up on its own, then rounded down to a whole level.
    ///
    /// Both the Python app and gopvpsim's `iv_rank` rank Blade this way. In battle, though, Blade is what
    /// Aegislash (Shield) turns into, at a level derived from the Shield's: see `_aegislash_alt_level` in
    /// gopvpsim's src/gopvpsim/formchange.py. How the app should treat Aegislash is undecided.
    public static func legacyBladeWholeLevelStats(_ base: BaseStats, _ ivs: IVs, maxLevel: Double, maxCP: Int,
                                                  shadow: Bool,
                                                  shadowDefense: ShadowDefense = .game) -> LeveledStats? {
        let best = stats(base, ivs, maxLevel: maxLevel, maxCP: maxCP, shadow: shadow, shadowDefense: shadowDefense)
        guard let best, best.level != best.level.rounded(.down) else { return best }
        return stats(base, ivs, maxLevel: best.level - 0.5, maxCP: maxCP, shadow: shadow,
                     shadowDefense: shadowDefense)
    }

    /// Comparison stats of every spread that fits under the cap. `paretoBadges` takes this as its universe.
    public static func allStats(species: SpeciesID, _ base: BaseStats, maxLevel: Double, maxCP: Int, shadow: Bool,
                                shadowDefense: ShadowDefense = .game) -> [StatTriple] {
        IVs.all.compactMap {
            comparisonStats(species: species, base, $0, maxLevel: maxLevel, maxCP: maxCP, shadow: shadow,
                            shadowDefense: shadowDefense)?.stats
        }
    }
}
