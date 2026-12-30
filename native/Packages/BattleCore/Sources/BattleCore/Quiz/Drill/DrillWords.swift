import Foundation

// The words of a round against a team. Every number comes from the question itself, and none is energy above the cap.

/// What is said once a question is answered.
public struct DrillVerdict: Hashable, Sendable {
    /// "Not ready after 4: 44 of 60."
    public let headline: String
    /// At most two short lines.
    public let details: [String]

    /// For reading aloud, with whether it was right.
    public func spoken(isRight: Bool) -> String { ([isRight ? "Right." : "Missed.", headline] + details).joined(separator: " ") }
}

extension DrillQuestion {
    /// Where things stand: "Azumarill uses Bubble."
    public var setting: String {
        switch self {
        case .read(let question): question.setting
        case .count(let question): "\(question.opponent.name) uses \(question.opponent.fast.name)."
        case .call(let question): question.setting
        }
    }

    public var prompt: String {
        switch self {
        case .read: "How hard does it hit, by type?"
        case .count(let question): "How many to charge \(question.charged.name), from 0 energy?"
        case .call(let question): "Tap when \(question.isAgain ? "the next " : "")\(question.charged.name) is ready."
        }
    }

    /// - Parameter answer: Nil if the player asked to be shown.
    public func verdict(on answer: DrillAnswer?) -> DrillVerdict {
        switch (self, answer) {
        case (.read(let question), _): question.verdict(isRight: answer.map(isRight) ?? false)
        case (.count(let question), .count(let count)): question.verdict(on: count)
        case (.count(let question), _): question.verdict(on: nil)
        case (.call(let question), .call(let count)): question.verdict(on: count)
        case (.call(let question), _): question.verdict(on: nil)
        }
    }

    /// The fact in one line, which stays while the next question is asked: "Bubble to Play Rough: 6". Nil for a live question.
    public var receipt: String? {
        switch self {
        case .read(let question): "\(question.attack.name) into \(question.typing): \(question.factorText)"
        case .count(let question): "\(question.opponent.fast.name) to \(question.charged.name): \(question.charge.moves)"
        case .call: nil
        }
    }

    /// The same for the list of what was missed.
    public var fact: String {
        guard case .call(let question) = self else { return receipt! }
        return "\(question.opponent.fast.name) to \(question.isAgain ? "the next " : "")\(question.charged.name): \(question.charge.moves)"
    }
}

extension DrillAnswer {
    /// On a tile.
    public var text: String {
        switch self {
        case .read(let answer): answer.text
        case .count(let count), .call(let count): "\(count)"
        }
    }
}

extension ReadAnswer {
    public var text: String {
        switch self {
        case .resisted: "Resisted"
        case .neutral: "Neutral"
        case .superEffective: "Super effective"
        }
    }
}

extension ReadQuestion {
    /// "Water and Ground"
    var typing: String { opponent.types.map(\.name).joined(separator: " and ") }
    var setting: String { "\(attack.name) attack into \(opponent.name) (\(typing))." }

    /// What all types together make of it: "0.39x".
    public var factorText: String { factorTextOf(steps) }
    /// "Water 1.6x"
    public func factorText(for type: PokemonType) -> String { factorTextOf(attack.effectiveness(against: type).step) }

    fileprivate func verdict(isRight: Bool) -> DrillVerdict {
        let sum = opponent.types.count == 1 ? "\(typing) takes \(factorText) from \(attack.name)."
            : opponent.types.map { "\($0.name) \(factorText(for: $0))" }.joined(separator: ", ") + ": \(factorText)."
        return DrillVerdict(headline: isRight ? "\(answer.text)." : "It is \(answer.text.lowercased()).", details: [sum])
    }
}

/// 1.6 to the power of `steps`: exact if three decimals are enough, else rounded to two. "0.625x", "0.39x", "1x".
func factorTextOf(_ steps: Int) -> String {
    let factor = pow(1.6, Double(steps)), isShort = abs(factor * 1000 - (factor * 1000).rounded()) < 1e-6
    return factor.formatted(.number.precision(.fractionLength(0...(isShort ? 3 : 2))).locale(Locale(identifier: "en_US_POSIX"))) + "x"
}

extension CountQuestion {
    /// Two chips: "Bubble +11", "Play Rough 60".
    public var facts: [String] { ["\(opponent.fast.name) +\(charge.gain)", "\(charged.name) \(charge.cost)"] }

    /// - Parameter count: The player's. Nil if the player asked to be shown.
    fileprivate func verdict(on count: Int?) -> DrillVerdict {
        let need = charge.moves, enough = charge.energyText(charged)
        guard let count, count != need else { return DrillVerdict(headline: "It takes \(need).", details: [enough]) }
        if count > need { return DrillVerdict(headline: "Ready before \(count). It takes \(need).", details: [enough]) }
        return DrillVerdict(headline: "Not ready after \(count): \(charge.energy(after: count)) of \(charge.cost).",
                            details: ["It takes \(need): \(charge.energy(after: need)) energy."])
    }
}

extension CallQuestion {
    fileprivate var setting: String {
        guard isAgain else { return "\(opponent.name) is attacking." }
        guard isAfterMiss else { return "Again." }
        return "As if thrown on time: " + (charge.start == 0 ? "no energy left." : "\(charge.start) energy left.")
    }

    /// Under the name of the move when it was called right: "after 4".
    public var countText: String { "after \(charge.moves)\(isAgain ? " more" : "")" }

    fileprivate func verdict(on count: Int?) -> DrillVerdict {
        let need = charge.moves, enough = charge.energyText(charged)
        guard let count, count != need else { return DrillVerdict(headline: "Ready \(countText).", details: [enough]) }
        guard count < need else { return DrillVerdict(headline: "One late. It was ready \(countText).", details: [enough]) }
        return DrillVerdict(headline: "\(numberWord(need - count)) early: \(charge.energy(after: count)) of \(charge.cost).",
                            details: ["Ready \(countText): \(charge.energy(after: need)) energy."])
    }
}

extension EnergyCharge {
    /// "66 energy, and Play Rough costs 60." With what it began with, if that was something.
    fileprivate func energyText(_ move: ChargedMove) -> String {
        "\(energy(after: moves)) energy, and \(move.name) costs \(cost)." + (leftOver == 0 ? " Nothing left over." : " \(leftOver) left over.")
    }
}

/// "One" to "Nine", then digits.
private func numberWord(_ number: Int) -> String {
    let words = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
    return words.indices.contains(number - 1) ? words[number - 1] : "\(number)"
}

extension Round.Slot {
    /// What the player did, for the list of what was missed.
    public var answerText: String {
        switch answer {
        case nil: "You asked to be shown."
        case .read(let read): "You said \(read.text.lowercased())."
        case .count(let count): "You said \(count)."
        case .call: question.verdict(on: answer).headline
        }
    }
}

extension Round {
    /// "8 of 10 right the first time". Only the questions that were answered count.
    public var scoreText: String { "\(right) of \(answered)" + (isComplete ? " right the first time" : "") }
    /// Nil if the round was played to its end.
    public var stoppedText: String? { isComplete ? nil : "You stopped after \(answered)." }
    public var isComplete: Bool { answered == slots.count }
    /// All right the first time, up to the end.
    public var isFlawless: Bool { right == slots.count }
}

extension Roster {
    /// Once, over the first question of a round.
    public var sourceText: String { "Three from PvPoke's \(league.label) League top \(Rankings.topCount), with PvPoke's moves." }
}

extension CallQuestion {
    /// Under the rail once the move was thrown.
    public var leftOverText: String { charge.leftOver == 0 ? "Nothing left over" : "\(charge.leftOver) left over" }
}
