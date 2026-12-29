/// How effective one type is against another. One attempt, one point.
public struct TypeQuestion: QuizQuestion {
    public static let points = [1]

    public let attacker: PokemonType
    public let defender: PokemonType
    public var kind: QuizKind { .typeEffectiveness }
    public var options: [Effectiveness] { Effectiveness.allCases }
    public var correctAnswer: Effectiveness { attacker.effectiveness(against: defender) }
}

public struct TypeQuiz: QuestionSource {
    public init() {}

    public func nextQuestion(using random: inout some QuizRandomness) -> TypeQuestion {
        TypeQuestion(attacker: random.pick(PokemonType.allCases), defender: random.pick(PokemonType.allCases))
    }
}
