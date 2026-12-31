import Foundation

// The words of a round. Every number comes from the question itself, and none is energy above the cap.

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
        case .nextThrow(let question):
            "\(question.opponent.name) threw \(question.charged.name) as soon as it could. \(question.charge.start) energy left."
        case .canThrow(let question): question.setting
        case .call(let question): question.setting
        case .timing(let question):
            "You: \(question.yours.name), \(turnsText(question.yours.turns)). They: \(question.theirs.name), \(turnsText(question.theirs.turns))."
        }
    }

    public var prompt: String {
        switch self {
        case .read: "How hard does it hit, by type?"
        case .count(let question): "How many to charge \(question.charged.name), from 0 energy?"
        case .nextThrow(let question): "How many \(question.opponent.fast.name) until the next one?"
        case .canThrow: "What does it have the energy for?"
        case .timing: "Throw after which of your moves?"
        case .call(let question): "Tap when \(question.isAgain ? "the next " : "")\(question.charged.name) is ready."
        }
    }

    /// - Parameter answer: Nil if the player asked to be shown.
    public func verdict(on answer: DrillAnswer?) -> DrillVerdict {
        switch (self, answer) {
        case (.read(let question), _): question.verdict(isRight: answer.map(isRight) ?? false)
        case (.count(let question), .count(let count)): question.charge.verdict(on: count, question.charged)
        case (.count(let question), _): question.charge.verdict(on: nil, question.charged)
        case (.nextThrow(let question), .count(let count)): question.charge.verdict(on: count, question.charged)
        case (.nextThrow(let question), _): question.charge.verdict(on: nil, question.charged)
        case (.canThrow(let question), _): question.verdict
        case (.timing(let question), .timing(let count)): question.verdict(on: count, isRight: question.isRight(after: count))
        case (.timing(let question), _): question.verdict(on: nil, isRight: true)
        case (.call(let question), .call(let count)): question.verdict(on: count)
        case (.call(let question), _): question.verdict(on: nil)
        }
    }

    /// The fact in one line, which stays while the next question is asked: "Bubble to Play Rough: 6". Nil for a live question.
    public var receipt: String? {
        switch self {
        case .read(let question): "\(question.attack.name) into \(question.typing): \(question.factorText)"
        case .count(let question): "\(question.opponent.fast.name) to \(question.charged.name): \(question.charge.moves)"
        case .nextThrow(let question): "\(question.opponent.fast.name) to the next \(question.charged.name): \(question.charge.moves)"
        case .canThrow(let question): "\(question.countText): \(question.text(question.answer).lowercasedFirst(if: question.answer == .nothing))"
        case .timing(let question): question.receipt
        case .call: nil
        }
    }

    /// The same for the list of what was missed.
    public var fact: String {
        guard case .call(let question) = self else { return receipt! }
        return "\(question.opponent.fast.name) to \(question.isAgain ? "the next " : "")\(question.charged.name): \(question.charge.moves)"
    }
}

extension DrillQuestion {
    /// An answer, as on its tile.
    public func text(_ answer: DrillAnswer) -> String {
        switch answer {
        case .read(let answer): answer.text
        case .count(let count), .call(let count), .timing(let count?): "\(count)"
        case .timing(nil): TimingDrillQuestion.sameText
        case .canThrow(let choice): if case .canThrow(let question) = self { question.text(choice) } else { "" }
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

extension DrillQuestion {
    /// The energies of the fast move and of these charged moves, for reading aloud: "Bubble +11", "Play Rough 60".
    public func facts(of charged: [ChargedMove]) -> [String] {
        guard let fast = opponent?.fast, !charged.isEmpty else { return [] }
        return ["\(fast.name) +\(fast.energyGain)"] + charged.map { "\($0.name) \($0.energy)" }
    }
}

extension FastMove {
    /// Under its name: "+11 energy"
    public var gainText: String { "+\(energyGain) energy" }
    /// "1 turn", "3 turns"
    public var turnsText: String { BattleCore.turnsText(turns) }
}

extension ChargedMove {
    /// Under its name: "60 energy"
    public var costText: String { "\(energy) energy" }
}

extension EnergyCharge {
    /// - Parameter count: The player's. Nil if the player asked to be shown.
    fileprivate func verdict(on count: Int?, _ move: ChargedMove) -> DrillVerdict {
        guard let count, count != moves else { return DrillVerdict(headline: "It takes \(moves).", details: [energyText(move)]) }
        if count > moves { return DrillVerdict(headline: "Ready before \(count). It takes \(moves).", details: [energyText(move)]) }
        return DrillVerdict(headline: "Not ready after \(count): \(energy(after: count)) of \(cost).",
                            details: ["It takes \(moves): \(energy(after: moves)) energy."])
    }
}

extension CanThrowQuestion {
    /// "5 Mud Shots"
    fileprivate var countText: String { "\(count) " + (count == 1 ? opponent.fast.name : opponent.fast.pluralName) }
    fileprivate var setting: String { "\(opponent.name): \(countText) finished, from 0 energy, nothing thrown yet." }

    /// On its tile.
    func text(_ choice: ThrowChoice) -> String {
        switch choice {
        case .nothing: "Nothing yet"
        case .cheaper: cheaper.name
        case .either: "\(cheaper.name) or \(dearer.name)"
        }
    }

    fileprivate var verdict: DrillVerdict {
        let headline = switch answer {
        case .nothing: "Nothing yet: \(energy) energy."
        case .cheaper: "Only \(cheaper.name): \(energy) energy."
        case .either: "Either one: \(energy) energy."
        }
        let counts = [cheaper, dearer].map { opponent.charge($0).moves }
        return DrillVerdict(headline: headline, details: ["\(cheaper.name): \(cheaper.energy) energy, after \(counts[0]).",
                                                          "\(dearer.name): \(dearer.energy) energy, after \(counts[1])."])
    }
}

extension FastMove {
    /// "Mud Shots", "Volt Switches", "Geomancies"
    var pluralName: String {
        if ["x", "ch", "sh", "s"].contains(where: name.hasSuffix) { return name + "es" }
        if name.hasSuffix("y"), let before = name.dropLast().last, !"aeiou".contains(before) { return name.dropLast() + "ies" }
        return name + "s"
    }
}

extension TimingDrillQuestion {
    /// Over every question.
    public static let premise = "You already have the energy. Both fast moves start together, with no pauses."
    static let sameText = "No difference"

    /// "1 or 3"
    private var goodText: String { goodCounts.map(String.init).joined(separator: " or ") }

    /// "3 turns against 2: after 1 or 3"
    fileprivate var receipt: String {
        "\(turnsText(yours.turns)) against \(theirs.turns): " + (goodCounts.isEmpty ? "no difference" : "after \(goodText)")
    }

    /// - Parameter count: The player's; nil for "No difference".
    fileprivate func verdict(on count: Int?, isRight: Bool) -> DrillVerdict {
        guard case .pattern(let pattern) = timing else {
            return DrillVerdict(headline: "It makes no difference.", details: ["Each of yours ends together with one of theirs."])
        }
        let fewest = turnsText(turnsLeft(after: pattern.start))
        guard !isRight, let count else {
            return DrillVerdict(headline: "Throw after \(goodText).", details: ["\(fewest) left in their move, the fewest.", "Every \(pattern.step) of yours it is the same again."])
        }
        let left = turnsLeft(after: count)
        let headline = left == theirs.turns ? "After \(count), their next move begins." : "After \(count): \(turnsText(left)) left in their move."
        return DrillVerdict(headline: headline, details: ["After \(goodText): only \(fewest) left in their move."])
    }
}

func turnsText(_ turns: Int) -> String { turns == 1 ? "1 turn" : "\(turns) turns" }

extension String {
    /// "nothing yet", inside a sentence.
    fileprivate func lowercasedFirst(if isInside: Bool) -> String { isInside ? prefix(1).lowercased() + dropFirst() : self }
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
        case .call: question.verdict(on: answer).headline
        case .canThrow(.cheaper), .canThrow(.either): "You said \(question.text(answer!))."
        case .timing(let count?): "You said after \(count)."
        case .some(let answer): "You said \(question.text(answer).lowercased())."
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

extension Round.Drill {
    public var title: String {
        switch self {
        case .counts: "Counts"
        case .timing: "Timing"
        case .types: "Types"
        }
    }
}

extension Round {
    /// Once, over the first question of a round: where the questions come from.
    public func sourceText(_ league: League) -> String {
        switch kind {
        case .team: "Three from PvPoke's \(league.label) League top \(Rankings.topCount), with PvPoke's moves."
        case .drill(.counts): "From PvPoke's \(league.label) League top \(Rankings.topCount), with PvPoke's moves."
        case .drill(.types): "Pokemon from PvPoke's \(league.label) League top \(Rankings.topCount)."
        case .drill(.timing): "Fast moves of the top \(Rankings.topCount) in PvPoke's three leagues."
        }
    }
}

extension NextThrowQuestion {
    /// Under the rail while asking: "6 left over"
    public var startText: String { "\(charge.start) left over" }
}

extension CallQuestion {
    /// Under the rail once the move was thrown.
    public var leftOverText: String { charge.leftOver == 0 ? "Nothing left over" : "\(charge.leftOver) left over" }
}
