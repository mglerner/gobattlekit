/// Asks given questions of another quiz, each once in a random order, and then all of them again.
public struct ReviewQuiz<Question: QuizQuestion>: QuestionSource {
    /// Without the items that the quiz no longer asks.
    public let questions: [Question]
    private var waiting: [Question] = []

    /// Nil if there is nothing to ask.
    public init?(_ quiz: some QuestionSource<Question>, items: [PracticeItem]) {
        questions = items.compactMap(quiz.question)
        if questions.isEmpty { return nil }
    }

    public mutating func nextQuestion(using random: inout some QuizRandomness) -> Question {
        if waiting.isEmpty { waiting = questions }
        return waiting.remove(at: random.index(below: waiting.count))
    }

    public func question(for item: PracticeItem) -> Question? { questions.first { $0.item == item } }
}

/// Any quiz with one type of question.
public struct AnyQuiz<Question: QuizQuestion>: QuestionSource {
    private var quiz: any QuestionSource<Question>

    public init(_ quiz: any QuestionSource<Question>) { self.quiz = quiz }

    public mutating func nextQuestion(using random: inout some QuizRandomness) -> Question {
        quiz.nextQuestion(using: &random)
    }

    public func question(for item: PracticeItem) -> Question? { quiz.question(for: item) }
}
