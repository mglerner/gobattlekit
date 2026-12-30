import Foundation

// The words of the quizzes. Every explanation is worked out from the question's own numbers.

private func turnsText(_ turns: Int) -> String { turns == 1 ? "1 turn" : "\(turns) turns" }

extension MoveCountQuestion {
    public var prompt: String {
        kind == .firstCharge ? "How many times must \(species.name) use \(fast.name) to charge \(charged.name)?"
            : "\(species.name) uses \(charged.name) 4 times. How many times must it use \(fast.name) before each one?"
    }

    /// What is known before answering. Not the energy: that would make it plain division.
    public var hint: String { "\(fast.name) takes \(turnsText(fast.turns))." }

    public var explanation: String {
        let facts = "\(fast.name) gives \(fast.energyGain) energy, \(charged.name) costs \(charged.energy)."
        guard kind == .firstCharge, let count = charged.fastMovesNeeded(with: fast, charges: 1)?[0] else {
            return facts + " Energy left over counts towards the next one."
        }
        let enough = count * fast.energyGain
        if count == 1 { return facts }
        return facts + " That makes \(enough) after \(count), but only \(enough - fast.energyGain) after \(count - 1)."
    }
}

extension MoveCountAnswer {
    public var text: String {
        switch self {
        case .count(let count): "\(count)"
        case .more: "More than \(Self.largestCount)"
        case .sequence(let counts): counts.map(String.init).joined(separator: ", ")
        }
    }
}

extension TimingQuestion {
    public var prompt: String { "How many fast moves should you use before you throw a charged move?" }

    /// How many turns into one of the opponent's fast moves the user's `count`th one ends, if both began together.
    public func turnsIntoTheirs(after count: Int) -> Int { count * yours.turns % theirs.turns }

    public var explanation: String {
        let (yours, theirs) = (yours.turns, theirs.turns)
        guard case .pattern(let pattern) = correctAnswer else {
            if theirs == 1 { return "Theirs takes 1 turn, so every one of yours ends together with one of theirs." }
            if yours == theirs { return "Both take \(turnsText(yours)), so they always end together." }
            return "Your \(yours) turns are a multiple of their \(theirs), so every one of yours ends together with one of theirs."
        }
        let into = turnsIntoTheirs(after: pattern.start)
        let first = pattern.start == 1 ? "your first fast move" : "\(pattern.start) of your fast moves"
        return "After \(first), theirs is \(turnsText(into)) into its \(theirs). None of yours ends later in theirs, "
            + "so throwing then gives away the fewest turns. It comes round again every \(pattern.step) of yours."
    }
}

extension ChargeTiming {
    /// "2, 5, 8, 11, ..."
    public var text: String {
        switch self {
        case .pattern(let pattern): pattern.moments().map(String.init).joined(separator: ", ") + ", ..."
        case .doesNotMatter: "Doesn't matter"
        }
    }

    /// For reading aloud.
    public var spokenText: String {
        switch self {
        case .pattern(let pattern): "\(pattern.start), then every \(pattern.step) more"
        case .doesNotMatter: text
        }
    }
}

extension TypeQuestion {
    public var prompt: String { "How effective is a \(attacker.name) attack against a \(defender.name) type?" }

    public var explanation: String {
        correctAnswer == .neutral ? "\(attacker.name) attacks do normal damage to \(defender.name) types."
            : "\(attacker.name) attacks do \(correctAnswer.multiplierText) damage to \(defender.name) types."
    }
}

extension PokemonType {
    public var name: String { rawValue.capitalized }
}

extension Effectiveness {
    public var text: String {
        switch self {
        case .doubleResisted: "Double resisted"
        case .notVeryEffective: "Not very effective"
        case .neutral: "Neutral"
        case .superEffective: "Super effective"
        }
    }

    /// "1.6x", rounded to at most three decimals: 0.390625 is "0.391x".
    public var multiplierText: String {
        multiplier.formatted(.number.precision(.fractionLength(0...3)).locale(Locale(identifier: "en_US_POSIX"))) + "x"
    }
}

extension QuizScore {
    /// One word or two over the result of a round. Nil without a finished question.
    public var cheer: String? {
        percent.map {
            switch $0 {
            case 100...: "Flawless"
            case 80...: "Sharp"
            case 50...: "Getting there"
            default: "Keep at it"
            }
        }
    }
}
