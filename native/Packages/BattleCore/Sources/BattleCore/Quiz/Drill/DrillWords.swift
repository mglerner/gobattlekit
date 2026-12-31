import Foundation

// The words of a round. Every number comes from the question itself, and none is energy above the cap.

/// What is said once a question is answered.
public struct DrillVerdict: Hashable, Sendable {
    /// "Not ready after 4: 44 of 60."
    public let headline: String
    /// At most two short lines. A right answer has none, or one: it is read in a second.
    public let details: [String]

    init(_ headline: String, _ details: String...) { (self.headline, self.details) = (headline, details) }

    /// For reading aloud, with whether it was right.
    public func spoken(isRight: Bool) -> String { ([isRight ? "Right." : "Missed.", headline] + details).joined(separator: " ").plainSpaces }
}

extension String {
    /// A name that no line break divides: "Shadow Sneak".
    var unbroken: String { replacing(" ", with: "\u{A0}") }
    /// For reading aloud, and for whoever compares it.
    public var plainSpaces: String { replacing("\u{A0}", with: " ") }
}

/// A line of a question. One of its lines is the main one, in larger letters.
public struct PromptLine: Hashable, Sendable {
    public let text: String
    public let isMain: Bool

    fileprivate init(_ text: String, isMain: Bool = false) { (self.text, self.isMain) = (text, isMain) }
}

extension DrillQuestion {
    /// Where things stand, over the question: "4 Thunder Shocks so far. No energy spent." Nil if the picture shows it.
    public var setting: String? {
        switch self {
        case .read, .count, .timing: nil
        case .nextThrow(let question): "It threw \(question.charged.name.unbroken). \(question.leftText)"
        case .canThrow(let question): question.setting
        case .call(let question): question.setting
        }
    }

    /// The same with what the picture shows, for reading aloud and for text too large for a picture.
    public var fullSetting: String {
        switch self {
        case .read(let question): "\(question.opponent.name) is \(question.typing)."
        case .count(let question): "\(question.opponent.name) uses \(question.opponent.fast.name.unbroken), \(CountQuestion.startText)."
        case .nextThrow(let question):
            "\(question.opponent.name) threw \(question.charged.name.unbroken) after \(question.first) \(question.opponent.fast.pluralName.unbroken). \(question.leftText)"
        case .canThrow(let question): "\(question.opponent.name): \(question.setting)"
        case .call(let question): setting ?? "\(question.opponent.name) uses \(question.opponent.fast.name.unbroken)."
        case .timing(let question):
            "You: \(question.yours.name.unbroken), \(turnsText(question.yours.turns)). They: \(question.theirs.name.unbroken), \(turnsText(question.theirs.turns))."
        }
    }

    /// The question, on one line or two.
    public var promptLines: [PromptLine] {
        switch self {
        case .read(let question): [.init("\(question.attack.name) into \(question.opponent.name.unbroken)", isMain: true), .init("How well does it hit?")]
        case .count(let question): [.init("How many \(question.opponent.fast.pluralName.unbroken) to"), .init("\(question.charged.name.unbroken)?", isMain: true)]
        case .nextThrow(let question): [.init("\(question.opponent.fast.pluralName.unbroken) to the next one?", isMain: true)]
        case .canThrow: [.init("What can it throw?", isMain: true)]
        // The second line is the rule of `ChargeTiming`: without it, a moment that ends both moves would seem to leave nothing.
        case .timing: [.init("Leave the fewest turns of their move.", isMain: true), .init("If one just ended, the whole next one is left."), .init("Throw after which of yours?")]
        case .call(let question): [.init("Tap when it can throw"), .init(question.charged.name.unbroken, isMain: true)]
        }
    }

    /// In one line: "How many Bubbles to Play Rough?"
    public var prompt: String {
        let lines = promptLines.map(\.text)
        return switch self {
        case .read: lines.joined(separator: ". ")
        case .call: lines.joined(separator: " ") + "."
        default: lines.joined(separator: " ")
        }
    }

    /// - Parameter answer: Nil if the player asked to be shown.
    public func verdict(on answer: DrillAnswer?) -> DrillVerdict {
        switch (self, answer) {
        case (.read(let question), .read(let answer)): question.verdict(on: answer)
        case (.read(let question), _): question.verdict(on: nil)
        case (.count(let question), .count(let count)): question.verdict(on: count)
        case (.count(let question), _): question.verdict(on: nil)
        case (.nextThrow(let question), .count(let count)): question.verdict(on: count)
        case (.nextThrow(let question), _): question.verdict(on: nil)
        case (.canThrow(let question), .canThrow(let choice)): question.verdict(on: choice)
        case (.canThrow(let question), _): question.verdict(on: nil)
        case (.timing(let question), .timing(let count)): question.isRight(after: count) ? question.verdict : question.verdict(onMiss: count)
        case (.timing(let question), _): question.shown
        case (.call(let question), .call(let count)): question.verdict(on: count)
        case (.call(let question), _): question.verdict(on: nil)
        }
    }

    /// The fact in one line: "Azumarill: 6 Bubbles to Play Rough". With the Pokemon, because the same moves can count differently for another one:
    /// Psycho Cut gives Aegislash less.
    public var fact: String {
        switch self {
        case .read(let question): "\(question.attack.name) into \(question.typing): \(question.factorText)"
        case .count(let question): "\(question.opponent.name): \(question.opponent.fast.text(question.charge.moves)) to \(question.charged.name.unbroken)"
        case .nextThrow(let question): "\(question.opponent.name): \(question.opponent.fast.text(question.charge.moves)) to the next \(question.charged.name.unbroken)"
        case .canThrow(let question): "\(question.opponent.name), \(question.countText): \(question.insideText(question.answer))"
        case .timing(let question): question.fact
        case .call(let question): "\(question.opponent.name): \(question.opponent.fast.text(question.charge.moves)) to \(question.isAgain ? "the next " : "")\(question.charged.name.unbroken)"
        }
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

    /// What all types together make of it: "0.39x".
    public var factorText: String { factorTextOf(steps) }
    /// At the end of the picture: "= 0.625x", and with the sign for "about" if it is rounded, such as 0.390625.
    public var resultText: String { (abs(Double(factorText.dropLast())! - pow(1.6, Double(steps))) < 1e-9 ? "= " : "\u{2248} ") + factorText }
    /// "1.6x"
    public func factorText(for type: PokemonType) -> String { factorTextOf(attack.effectiveness(against: type).step) }

    /// "Resisted, 0.39x"; after a miss "No, resisted: 0.39x" and why.
    fileprivate func verdict(on given: ReadAnswer?) -> DrillVerdict {
        if given == answer { return DrillVerdict("\(answer.text), \(factorText)") }
        return DrillVerdict(given == nil ? "\(answer.text), \(factorText)" : "No, \(answer.text.lowercased()): \(factorText)", reason)
    }

    /// "Water is weak to Electric, but Ground resists it twice over." Only the types that change something.
    var reason: String {
        let parts = opponent.types.map { (type: $0, step: attack.effectiveness(against: $0).step) }.filter { $0.step != 0 }
        guard let first = parts.first else { return "\(typing) \(opponent.types.count == 1 ? "takes" : "take") 1x from \(attack.name)." }
        func clause(_ part: (type: PokemonType, step: Int), _ attack: String) -> String {
            part.step > 0 ? "\(part.type.name) is weak to \(attack)" : "\(part.type.name) resists \(attack)" + (part.step < -1 ? " twice over" : "")
        }
        guard parts.count > 1 else { return clause(first, attack.name) + "." }
        return clause(first, attack.name) + (first.step.signum() == parts[1].step.signum() ? ", and " : ", but ") + clause(parts[1], "it") + "."
    }
}

/// 1.6 to the power of `steps`: exact if three decimals are enough, else rounded to two. "0.625x", "0.39x", "1x".
func factorTextOf(_ steps: Int) -> String {
    let factor = pow(1.6, Double(steps)), isShort = abs(factor * 1000 - (factor * 1000).rounded()) < 1e-6
    return factor.formatted(.number.precision(.fractionLength(0...(isShort ? 3 : 2))).locale(Locale(identifier: "en_US_POSIX"))) + "x"
}

extension DrillQuestion {
    /// The energies of the fast move and of these charged moves, for reading aloud: "Bubble: +11 energy", "Play Rough needs 60".
    public func facts(of charged: [ChargedMove]) -> [String] {
        guard let fast = opponent?.fast, !charged.isEmpty else { return [] }
        return ["\(fast.name): +\(fast.energyGain) energy"] + charged.map { "\($0.name) needs \($0.energy)" }
    }

    /// The same without the names, in the order of the question: "+11 energy, needs 60".
    public func factsLine(of charged: [ChargedMove]) -> String? {
        guard let fast = opponent?.fast, !charged.isEmpty else { return nil }
        return "+\(fast.energyGain) energy, needs \(charged.map { String($0.energy) }.joined(separator: " and "))"
    }
}

extension FastMove {
    /// "1 turn", "3 turns"
    public var turnsText: String { BattleCore.turnsText(turns) }
}

extension CountQuestion {
    /// Under the left end of the rail.
    public static let startText = "from 0 energy"

    /// - Parameter count: The player's. Nil if the player asked to be shown.
    fileprivate func verdict(on count: Int?) -> DrillVerdict {
        let need = charge.moves, energy = charge.energy(after: need)
        if count == need { return DrillVerdict("\(need), with \(charge.leftOverText).") }
        let enough = "\(energy) energy. \(charged.name.unbroken) needs \(charge.cost), \(charge.leftOverText)."
        guard let count else { return DrillVerdict("It takes \(need).", enough) }
        if count > need { return DrillVerdict("Sooner: after \(need), not \(count).", "After \(need) it has \(enough)") }
        return DrillVerdict("Not ready after \(count): \(charge.energy(after: count)) of \(charge.cost).", "It takes \(need): \(energy) energy, \(charge.leftOverText).")
    }
}

extension NextThrowQuestion {
    /// Under the rail while asking: "6 left over"
    public var startText: String { "\(charge.start) left over" }
    /// Over the rail while asking: from 0 energy, for the throw before.
    public var firstText: String { "The first \(charged.name) took \(first)" }
    fileprivate var leftText: String { "\(charge.start) energy left." }

    /// "6 again.", or "Only 5." with the reason: what was left over saved one.
    fileprivate func verdict(on count: Int?) -> DrillVerdict {
        let need = charge.moves, energy = charge.energy(after: need), saved = "The \(charge.start) left over saved one."
        if count == need { return DrillVerdict(isSame ? "\(need) again: \(energy) energy, needs \(charge.cost)." : "Only \(need). \(saved)") }
        let why = isSame ? "\(energy) energy. \(charged.name.unbroken) needs \(charge.cost), \(charge.leftOverText)." : saved
        guard let count else { return DrillVerdict(isSame ? "\(need) again." : "Only \(need).", why) }
        if count > need { return DrillVerdict("Sooner: after \(need), not \(count).", why) }
        return DrillVerdict("Not ready after \(count): \(charge.energy(after: count)) of \(charge.cost).", "It takes \(need) again: \(energy) energy.")
    }
}

extension EnergyCharge {
    /// "4 left over", "nothing left over"
    fileprivate var leftOverText: String { leftOver == 0 ? "nothing left over" : "\(leftOver) left over" }
}

extension CanThrowQuestion {
    /// "5 Mud Shots"
    fileprivate var countText: String { opponent.fast.text(count) }
    fileprivate var setting: String { "\(countText) so far. No energy spent." }

    /// Where the moves are: "4 x 9 = 36". Energy stops at 100: "7 x 16: full, 100".
    public var sumText: String {
        let sum = count * opponent.fast.energyGain
        return "\(count) x \(opponent.fast.energyGain)" + (sum > EnergyCharge.cap ? ": full, \(EnergyCharge.cap)" : " = \(sum)")
    }

    /// On its tile.
    func text(_ choice: ThrowChoice) -> String {
        switch choice {
        case .nothing: "Nothing yet"
        case .cheaper: "Only \(cheaper.name.unbroken)"
        case .either: "\(cheaper.name.unbroken) or \(dearer.name.unbroken)"
        }
    }

    /// The same inside a sentence: "only Aqua Tail"
    func insideText(_ choice: ThrowChoice) -> String {
        let text = text(choice)
        return choice == .either ? text : text.prefix(1).lowercased() + text.dropFirst()
    }

    /// After a miss it answers the player's choice: "Not Dynamic Punch: it has 36 of 45."
    fileprivate func verdict(on choice: ThrowChoice?) -> DrillVerdict {
        let right = switch answer {
        case .nothing: "Nothing yet."
        case .cheaper: "Only \(cheaper.name.unbroken)."
        case .either: "Either one."
        }
        if choice == answer { return DrillVerdict(right) }
        let needs = "It has \(energy) energy. \(cheaper.name.unbroken) needs \(cheaper.energy), \(dearer.name.unbroken) \(dearer.energy)."
        guard let choice else { return DrillVerdict(right, needs) }
        // The first move that the player misjudged, and the other.
        let move = misjudged(by: choice)[0], other = move == cheaper ? dearer : cheaper
        return if choice.rawValue > answer.rawValue {
            DrillVerdict("Not \(move.name.unbroken): it has \(energy) of \(move.energy).",
                         answer == .cheaper ? "Only \(other.name.unbroken), which needs \(other.energy)." : "\(right) \(other.name.unbroken) needs \(other.energy).")
        } else {
            DrillVerdict("\(move.name.unbroken) is ready.", needs)
        }
    }
}

extension FastMove {
    /// "5 Mud Shots"
    func text(_ count: Int) -> String { "\(count) \((count == 1 ? name : pluralName).unbroken)" }

    /// "Mud Shots", "Volt Switches", "Geomancies"
    var pluralName: String {
        if ["x", "ch", "sh", "s"].contains(where: name.hasSuffix) { return name + "es" }
        if name.hasSuffix("y"), let before = name.dropLast().last, !"aeiou".contains(before) { return name.dropLast() + "ies" }
        return name + "s"
    }
}

extension TimingDrillQuestion {
    /// Once, over the first question.
    public static let premise = "You have the energy. Both start together and never pause."
    static let sameText = "No difference"

    /// "1 or 3"
    fileprivate func list(_ counts: [Int]) -> String { counts.map(String.init).joined(separator: " or ") }

    /// "3 turns v 2: after 1 or 3"
    fileprivate var fact: String {
        "\(turnsText(yours.turns)) v \(theirs.turns): \(whenText)"
    }
    fileprivate var whenText: String { goodCounts.isEmpty ? "no difference" : "after \(list(goodCounts))" }

    /// "only 2 turns are left"
    private func leftText(after count: Int) -> String {
        let left = turnsLeft(after: count)
        return "only \(turnsText(left)) \(left == 1 ? "is" : "are") left in their move"
    }

    /// After a right answer.
    fileprivate var verdict: DrillVerdict {
        guard let good = goodCounts.first else { return DrillVerdict("\(Self.sameText).", "Yours always end when one of theirs does.") }
        return DrillVerdict("After \(list(goodCounts)).", "Then \(leftText(after: good)).")
    }

    /// After "Show me".
    fileprivate var shown: DrillVerdict {
        guard case .pattern(let pattern) = timing else { return verdict }
        return DrillVerdict(verdict.headline, verdict.details[0], "It repeats every \(pattern.step) of yours.")
    }

    /// - Parameter count: The player's; nil for "No difference".
    fileprivate func verdict(onMiss count: Int?) -> DrillVerdict {
        guard let good = goodCounts.first else { return verdict }
        let why = "After \(list(goodCounts)), \(leftText(after: good))."
        guard let count else {
            // Against those that leave the most.
            let most = Self.counts.map(turnsLeft).max()!, others = Self.counts.filter { turnsLeft(after: $0) == most }
            return DrillVerdict("It does matter.", why, "After \(list(others)), \(most == theirs.turns ? "all " : "")\(turnsText(most)) are left.")
        }
        let left = turnsLeft(after: count)
        return DrillVerdict(left == theirs.turns ? "After \(count), their next move begins." : "After \(count): \(turnsText(left)) left in their move.", why)
    }
}

func turnsText(_ turns: Int) -> String { turns == 1 ? "1 turn" : "\(turns) turns" }

extension CallQuestion {
    /// Before the second call: what the first throw left over.
    fileprivate var setting: String? {
        guard isAgain else { return nil }
        let left = charge.start == 0 ? "No energy left." : "\(charge.start) energy left."
        return isAfterMiss ? "Suppose it threw on time: \(left.prefix(1).lowercased() + left.dropFirst())" : "It threw. \(left)"
    }

    private var movesText: String { "\(charge.moves)\(isAgain ? " more" : "") \(charge.moves == 1 ? "move" : "moves")" }
    private var afterText: String { "after \(charge.moves)\(isAgain ? " more" : "")" }

    /// On the color that fills the screen: "Right on time: 4 moves"
    public var floodText: String { "Right on time: \(movesText)" }
    /// "4 moves", "3 more moves"
    public var keyText: String { movesText }
    /// Under it, after a right call: "36 energy, needs 35"
    public var energyText: String { "\(charge.energy(after: charge.moves)) energy, needs \(charge.cost)" }
    /// Under the moments, after a miss: "Double Iron Bash needs 35."
    public var needsText: String { "\(charged.name.unbroken) needs \(charge.cost)." }

    fileprivate func verdict(on count: Int?) -> DrillVerdict {
        let need = charge.moves, energy = charge.energy(after: need)
        guard let count else { return DrillVerdict("Ready \(afterText).", "\(energy) energy, \(charge.leftOverText).") }
        if count == need { return DrillVerdict("Right on time.", "\(movesText): \(energy) energy, \(charge.leftOverText).") }
        guard count < need else { return DrillVerdict("No call in time.", "It was ready \(afterText): \(energy) energy.") }
        return DrillVerdict("\(numberWord(need - count)) early: \(charge.energy(after: count)) of \(charge.cost).", "Ready \(afterText): \(energy) energy.")
    }

    /// A moment around the one to tap at, for the picture after the answer.
    public struct Moment: Hashable, Sendable {
        /// Fast moves that have finished.
        public let moves: Int
        public let energy: Int
        public let isReady: Bool
        /// The player tapped here, or if it is late had not tapped by then.
        public let isGiven: Bool
        /// The right one.
        public let isOnTime: Bool

        /// "after 3"
        public var movesText: String { "after \(moves)" }
        /// "not ready", "ready", and after the moment to tap "late".
        public var stateText: String { isOnTime ? "ready" : isReady ? "late" : "not ready" }
        /// Under it, where the player's answer stands. Nobody taps late: the question ends by itself.
        public var givenText: String? { !isGiven ? nil : isReady && !isOnTime ? "no call yet" : "your tap" }
        /// For reading aloud: "after 3: 27 energy, not ready, your tap"
        public var spoken: String { ["\(movesText): \(energy) energy", stateText, givenText].compactMap(\.self).joined(separator: ", ") }
    }

    /// The one before it was ready, the one that made it ready and the one after; or the player's, if that was earlier, in place of the last.
    public func moments(given count: Int?) -> [Moment] {
        let need = charge.moves, around = [need - 1, need, need + 1]
        let shown = count.map { $0 < need - 1 ? [$0, need - 1, need] : around } ?? around
        return shown.map { Moment(moves: $0, energy: charge.energy(after: $0), isReady: $0 >= need, isGiven: $0 == count, isOnTime: $0 == need) }
    }
}

/// "One" to "Nine", then digits.
private func numberWord(_ number: Int) -> String {
    let words = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
    return words.indices.contains(number - 1) ? words[number - 1] : "\(number)"
}

extension Round.Slot {
    /// What the player did, for the list of what was missed.
    public var missDetail: String? {
        switch answer {
        case nil: "You asked to be shown."
        case .call: question.verdict(on: answer).headline
        case .canThrow(let choice): if case .canThrow(let can) = question { "You said \(can.insideText(choice))." } else { nil }
        case .timing(let count?): "You said after \(count)."
        case .some(let answer): "You said \(question.text(answer).lowercased())."
        }
    }

    /// Beside a check mark.
    public static let recoveredText = "right the 2nd time"

    /// Under the answer in that chip: whose it is or when, in lines so short that none has to shrink. "Ninetales\nAlolan", "Ghost\nFairy", "after\n1 or 3"
    public var chipDetail: String {
        switch question {
        case .read(let read): read.opponent.types.map(\.name).joined(separator: "\n")
        case .timing(let timing): timing.goodCounts.isEmpty ? "no\ndifference" : "after\n\(timing.list(timing.goodCounts))"
        default: question.opponent.map { [SplitName($0.name).name, SplitName($0.name).form?.replacing(" ", with: "\n")].compactMap(\.self).joined(separator: "\n") } ?? ""
        }
    }

    /// In a chip at the end of a drill: the answer alone. "8", "0.39x", "2 v 4"
    public var chipText: String {
        switch question {
        case .read(let read): read.factorText
        case .timing(let timing): "\(timing.yours.turns) v \(timing.theirs.turns)"
        case .count(let count): "\(count.charge.moves)"
        case .nextThrow(let next): "\(next.charge.moves)"
        case .call(let call): "\(call.charge.moves)"
        case .canThrow(let can): "\(can.count)"
        }
    }
}

extension Round {
    /// "8 of 10 right the first time". Only the questions that were answered count.
    public var scoreText: String { "\(right) of \(answered)" + (isComplete ? " right the first time" : "") }
    /// Nil if the round was played to its end.
    public var stoppedText: String? { isComplete ? nil : "You stopped early." }
    public var isComplete: Bool { answered == slots.count }
    /// If its end could not be saved. Some of it may have been, in the background.
    public static let unsavedText = "Not all of this round is saved. It is tried again after the next round. What is not saved is lost if you tap Done."
    /// All right the first time, up to the end.
    public var isFlawless: Bool { right == slots.count }

    /// How it went against one of the three. Nil if none of its questions was answered.
    public func score(against opponent: Int) -> (right: Int, answered: Int)? {
        let own = slots.filter { $0.opponent == opponent && $0.outcome != nil }
        return own.isEmpty ? nil : (own.count { $0.outcome == .right }, own.count)
    }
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

extension Round.Drill {
    /// Under its name, before it is opened.
    public var hint: String {
        switch self {
        case .counts: "How many moves"
        case .timing: "When to throw"
        case .types: "What hits hard"
        }
    }
}

extension Round {
    /// On the card of the next team: what waits, or where the three come from.
    /// - Parameter due: Counts of the three that were asked before and are due.
    public static func teamText(_ league: League, due: Int) -> String {
        "\(length) questions. " + (due > 0 ? "\(due) of their counts \(due == 1 ? "is" : "are") due again today." : "From PvPoke's \(league.label) League top \(Rankings.topCount).")
    }
    /// While the streak goes on from the round before: "3 in a row"
    public var streakText: String { "\(streak) \(Self.streakUnit)" }
    public static let streakUnit = "in a row"
}
