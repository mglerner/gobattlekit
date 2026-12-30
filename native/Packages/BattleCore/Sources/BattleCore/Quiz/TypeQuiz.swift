/// How effective one type is against another. One attempt, one point.
public struct TypeQuestion: QuizQuestion {
    public static let points = [1]

    public let attacker: PokemonType
    public let defender: PokemonType
    public var kind: QuizKind { .typeEffectiveness }
    public var options: [Effectiveness] { Effectiveness.allCases }
    public var correctAnswer: Effectiveness { attacker.effectiveness(against: defender) }
    public var item: PracticeItem { PracticeItem(kind, [attacker.rawValue, defender.rawValue]) }
}

public struct TypeQuiz: QuestionSource {
    public init() {}

    public func nextQuestion(using random: inout some QuizRandomness) -> TypeQuestion {
        TypeQuestion(attacker: random.pick(PokemonType.allCases), defender: random.pick(PokemonType.allCases))
    }

    public func question(for item: PracticeItem) -> TypeQuestion? {
        let types = item.ids.compactMap(PokemonType.init)
        guard item.kind == .typeEffectiveness, types.count == 2 else { return nil }
        return TypeQuestion(attacker: types[0], defender: types[1])
    }
}
