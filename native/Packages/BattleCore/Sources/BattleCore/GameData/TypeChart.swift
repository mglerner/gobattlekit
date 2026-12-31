/// How well an attack of one type hits a defender of one type.
public enum Effectiveness: Hashable, CaseIterable, Sendable {
    /// Ascending, the order of the quiz's answers.
    case doubleResisted, notVeryEffective, neutral, superEffective

    /// What it does to the damage, as in gopvpsim.
    public var multiplier: Double {
        switch self {
        case .doubleResisted: 0.390625
        case .notVeryEffective: 0.625
        case .neutral: 1
        case .superEffective: 1.6
        }
    }

    /// The power of 1.6 that `multiplier` is.
    public var step: Int {
        switch self {
        case .doubleResisted: -2
        case .notVeryEffective: -1
        case .neutral: 0
        case .superEffective: 1
        }
    }
}

public enum PokemonType: String, CaseIterable, Sendable {
    case normal, fire, water, electric, grass, ice, fighting, poison, ground
    case flying, psychic, bug, rock, ghost, dragon, dark, steel, fairy

    public var name: String { rawValue.capitalized }

    public func effectiveness(against defender: PokemonType) -> Effectiveness {
        let matchups = Self.chart[self]!
        return if matchups.strong.contains(defender) { .superEffective }
        else if matchups.weak.contains(defender) { .notVeryEffective }
        else if matchups.veryWeak.contains(defender) { .doubleResisted }
        else { .neutral }
    }

    /// How well this hits a Pokemon of one or two types, in steps of 1.6: 2 is 2.56x, -1 is 0.625x. The steps of the two types
    /// add up, so no decimals need comparing: what is above 0 is super effective, below 0 resisted.
    public func steps(against defenders: [PokemonType]) -> Int { defenders.reduce(0) { $0 + effectiveness(against: $1).step } }

    /// What is not neutral, by attacker.
    private struct Matchups {
        var strong: Set<PokemonType> = []
        var weak: Set<PokemonType> = []
        var veryWeak: Set<PokemonType> = []
    }

    private static let chart: [PokemonType: Matchups] = [
        .normal: Matchups(weak: [.rock, .steel], veryWeak: [.ghost]),
        .fire: Matchups(strong: [.grass, .ice, .bug, .steel], weak: [.fire, .water, .rock, .dragon]),
        .water: Matchups(strong: [.fire, .ground, .rock], weak: [.water, .grass, .dragon]),
        .electric: Matchups(strong: [.water, .flying],
                            weak: [.electric, .grass, .dragon],
                            veryWeak: [.ground]),
        .grass: Matchups(strong: [.water, .ground, .rock],
                         weak: [.fire, .grass, .poison, .flying, .bug, .dragon, .steel]),
        .ice: Matchups(strong: [.grass, .ground, .flying, .dragon], weak: [.fire, .water, .ice, .steel]),
        .fighting: Matchups(strong: [.normal, .ice, .rock, .dark, .steel],
                            weak: [.poison, .flying, .psychic, .bug, .fairy],
                            veryWeak: [.ghost]),
        .poison: Matchups(strong: [.grass, .fairy],
                          weak: [.poison, .ground, .rock, .ghost],
                          veryWeak: [.steel]),
        .ground: Matchups(strong: [.fire, .electric, .poison, .rock, .steel],
                          weak: [.grass, .bug],
                          veryWeak: [.flying]),
        .flying: Matchups(strong: [.grass, .fighting, .bug], weak: [.electric, .rock, .steel]),
        .psychic: Matchups(strong: [.fighting, .poison], weak: [.psychic, .steel], veryWeak: [.dark]),
        .bug: Matchups(strong: [.grass, .psychic, .dark],
                       weak: [.fire, .fighting, .poison, .flying, .ghost, .steel, .fairy]),
        .rock: Matchups(strong: [.fire, .ice, .flying, .bug], weak: [.fighting, .ground, .steel]),
        .ghost: Matchups(strong: [.psychic, .ghost], weak: [.dark], veryWeak: [.normal]),
        .dragon: Matchups(strong: [.dragon], weak: [.steel], veryWeak: [.fairy]),
        .dark: Matchups(strong: [.psychic, .ghost], weak: [.fighting, .dark, .fairy]),
        .steel: Matchups(strong: [.ice, .rock, .fairy], weak: [.fire, .water, .electric, .steel]),
        .fairy: Matchups(strong: [.fighting, .dragon, .dark], weak: [.fire, .poison, .steel]),
    ]
}
