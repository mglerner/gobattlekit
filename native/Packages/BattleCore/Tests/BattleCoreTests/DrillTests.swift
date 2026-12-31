@testable import BattleCore
import Foundation
import Testing

/// The files that ship in the app, because the golden ones have no types of moves and no form changes.
enum Shipped {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/Resources").standardized

    static func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name + ".json")) }

    static let gamemaster = Result { try data("gamemaster") }
    static let moves = Result { try #require(Moves(gamemaster: gamemaster.get())) }
    static let species = Result { try #require(SpeciesTable(gamemaster: gamemaster.get())) }

    static func rankings(_ league: League) throws -> Rankings { try #require(Rankings(data("rankings_\(league.rawValue)"), species: species.get())) }

    static func roster(_ league: League) throws -> Roster {
        try #require(Roster(rankings(league), moves: moves.get(), species: species.get(), league: league))
    }

    static func timingMoves() throws -> TimingMoves { try #require(TimingMoves(rankings: League.allCases.map(rankings), moves: moves.get())) }

    static let today = PracticeDay("2026-12-30")!

    /// The gamemaster as plain JSON, for recomputing answers without the app's own reading of it.
    static func rawMoves() throws -> [String: [String: Any]] {
        let raw = try #require(JSONSerialization.jsonObject(with: gamemaster.get()) as? [String: Any])
        let moves = try #require(raw["moves"] as? [[String: Any]])
        return Dictionary(uniqueKeysWithValues: moves.map { ($0["moveId"] as! String, $0) })
    }
}

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func seeded(_ seed: UInt64) -> QuizRandom<Seeded> { QuizRandom(Seeded(state: seed)) }

/// Adds up fast moves one at a time, as a battle does.
private func countByHand(gain: Int, cost: Int, start: Int = 0) -> (count: Int, energy: Int) {
    var energy = start, count = 0
    while energy < cost { (energy, count) = (min(energy + gain, 100), count + 1) }
    return (count, energy)
}

/// As it is printed: no line break goes through a name.
private func unbroken(_ name: String) -> String { name.replacing(" ", with: "\u{A0}") }

/// Every number in a text, such as 1, 6 and 60.
private func numbers(_ text: String) -> [Int] { text.split { !$0.isNumber }.compactMap { Int($0) } }

@Suite struct DrillQuestionTests {
    /// Every type into every ranked typing of the three leagues. The factors of the type chart are multiplied here, not stepped.
    @Test(arguments: League.allCases) func everyRead(_ league: League) throws {
        var typings = 0
        for one in try Shipped.roster(league).opponents {
            typings += 1
            #expect(1...2 ~= one.types.count)
            for attack in PokemonType.allCases {
                let question = ReadQuestion(opponent: one, attack: attack)
                let factors = one.types.map { attack.effectiveness(against: $0).multiplier }, product = factors.reduce(1, *)
                let right: ReadAnswer = product > 1.01 ? .superEffective : product < 0.99 ? .resisted : .neutral
                for answer in ReadAnswer.allCases { #expect(DrillQuestion.read(question).isRight(.read(answer)) == (answer == right)) }
                #expect(abs(pow(1.6, Double(question.steps)) - product) < 1e-9)
                // What is printed is that product, to three decimals if they are exact, else to two.
                let shown = try #require(Double(question.factorText.dropLast()))
                #expect(abs(shown - product) < 0.005)
                let drill = DrillQuestion.read(question), wrong = drill.verdict(on: .read(ReadAnswer.allCases.first { $0 != right }!))
                #expect(drill.verdict(on: .read(right)) == DrillVerdict("\(right.text), \(question.factorText)"))
                #expect(wrong.headline == "No, \(right.text.lowercased()): \(question.factorText)" && wrong.details == drill.verdict(on: nil).details)
                // Why: each type that changes something, by its own factor, and no other.
                for (type, factor) in zip(one.types, factors) {
                    let why = wrong.details[0]
                    if factors.allSatisfy({ $0 == 1 }) {
                        #expect(why.contains(type.name) && why.hasSuffix(" 1x from \(attack.name)."))
                    } else {
                        #expect(why.contains("\(type.name) is weak to") == (factor > 1) && why.contains("\(type.name) resists") == (factor < 1))
                        #expect(factors.contains { $0 < 0.5 } == why.contains("twice over"))
                    }
                }
            }
        }
        #expect(typings > 60)
    }

    /// Every count that can be asked, against energies read from the file and added up one by one; and every number on offer.
    @Test(arguments: League.allCases) func everyCount(_ league: League) throws {
        let raw = try Shipped.rawMoves()
        var random = seeded(1), asked = 0
        for one in try Shipped.roster(league).opponents {
            for move in one.charged {
                let gain = try #require(raw[one.fast.id]?["energyGain"] as? Int), cost = try #require(raw[move.id]?["energy"] as? Int)
                let (need, energy) = countByHand(gain: gain, cost: cost)
                let question = CountQuestion.draw(one, move, using: &random), drill = DrillQuestion.count(question)
                asked += 1
                #expect(question.options.count == 6 && question.options[0] >= 1 && question.options == Array(question.options[0]...question.options[0] + 5))
                #expect(question.options.filter { drill.isRight(.count($0)) } == [need])
                #expect(drill.facts(of: drill.charged) == ["\(one.fast.name): +\(gain) energy", "\(move.name) needs \(cost)"] && drill.factsLine(of: drill.charged) == "+\(gain) energy, needs \(cost)")
                #expect(drill.fact.plainSpaces == "\(one.name): \(need) \(need == 1 ? one.fast.name : one.fast.pluralName) to \(move.name)")
                let left = (energy == cost ? "nothing" : "\(energy - cost)") + " left over"
                let enough = "\(energy) energy. \(unbroken(move.name)) needs \(cost), \(left)."
                for count in question.options {
                    let verdict = drill.verdict(on: .count(count))
                    if count < need {
                        #expect(verdict == DrillVerdict("Not ready after \(count): \(min(count * gain, 100)) of \(cost).", "It takes \(need): \(energy) energy, \(left)."))
                    } else if count > need {
                        #expect(verdict == DrillVerdict("Sooner: after \(need), not \(count).", "After \(need) it has \(enough)"))
                    } else {
                        #expect(verdict == DrillVerdict("\(need), with \(left)."))
                    }
                    for text in [verdict.headline] + verdict.details { #expect(numbers(text).allSatisfy { $0 <= 100 }) }
                }
                #expect(drill.verdict(on: nil) == DrillVerdict("It takes \(need).", enough))
            }
        }
        #expect(asked > 100)
    }

    /// Every live question, both calls, at every moment that matters.
    @Test(arguments: League.allCases) func everyCall(_ league: League) throws {
        let raw = try Shipped.rawMoves()
        var asked = 0
        for one in try Shipped.roster(league).opponents where one.supports(.call) {
            for move in one.charged {
                let gain = try #require(raw[one.fast.id]?["energyGain"] as? Int), cost = try #require(raw[move.id]?["energy"] as? Int)
                let turns = try #require(raw[one.fast.id]?["turns"] as? Int)
                #expect(turns >= 2)
                let first = countByHand(gain: gain, cost: cost)
                for (isAgain, start) in [(false, 0), (true, first.energy - cost)] where !isAgain || one.supports(.callAgain) {
                    let (need, energy) = countByHand(gain: gain, cost: cost, start: start), more = isAgain ? " more" : ""
                    let question = CallQuestion(opponent: one, charged: move, charge: one.charge(move, from: start), isAgain: isAgain)
                    let drill = DrillQuestion.call(question)
                    asked += 1
                    func isRight(at seconds: Double) -> Bool { drill.isRight(question.answer(at: seconds)) }
                    let ready = Double(need * turns) * 0.5, late = Double((need + 1) * turns) * 0.5
                    #expect(!isRight(at: -1) && !isRight(at: 0) && !isRight(at: ready - 0.001))
                    #expect(isRight(at: ready) && isRight(at: ready + 0.001) && isRight(at: late - 0.001))
                    #expect(!isRight(at: late) && !isRight(at: late + 60))
                    #expect(question.secondsUntilLate == late)
                    #expect(question.answer(at: late + 60) == .call(after: need + 1))
                    let moves = "\(need)\(more) move\(need == 1 ? "" : "s")", left = energy == cost ? "nothing left over" : "\(energy - cost) left over"
                    #expect(question.floodText == "Right on time: \(moves)")
                    #expect(drill.verdict(on: .call(after: need)) == DrillVerdict("Right on time.", "\(moves): \(energy) energy, \(left)."))
                    #expect(question.keyText == moves && question.energyText == "\(energy) energy, needs \(cost)" && question.needsText.plainSpaces == "\(move.name) needs \(cost).")
                    #expect(drill.verdict(on: .call(after: need + 1)) == DrillVerdict("No call in time.", "It was ready after \(need)\(more): \(energy) energy."))
                    #expect(drill.fact.plainSpaces == "\(one.name): \(need) \(need == 1 ? one.fast.name : one.fast.pluralName) to \(isAgain ? "the next " : "")\(move.name)")
                    #expect(drill.verdict(on: nil) == DrillVerdict("Ready after \(need)\(more).", "\(energy) energy, \(left)."))
                    let before = start + (need - 1) * gain
                    #expect(before < cost)
                    #expect(drill.verdict(on: .call(after: need - 1)) == DrillVerdict("One early: \(before) of \(cost).", "Ready after \(need)\(more): \(energy) energy."))
                    // Nothing before the answer but what was left over.
                    #expect(!drill.prompt.contains { $0.isNumber } && numbers(drill.setting ?? "") == (isAgain && start > 0 ? [start] : []))
                    for given in [nil] + Array(0...need + 1) {
                        let moments = question.moments(given: given)
                        #expect(moments.count == 3 && moments.map(\.moves) == moments.map(\.moves).sorted() && moments.filter(\.isGiven).map(\.moves) == [given].compactMap(\.self))
                        #expect(moments.filter(\.isOnTime).map(\.moves) == [need])
                        // Past the right moment nobody tapped: the question ended by itself.
                        #expect(moments.compactMap(\.givenText) == (given.map { [$0 > need ? "no call yet" : "your tap"] } ?? []))
                        for moment in moments { #expect(moment.energy == min(start + moment.moves * gain, 100) && moment.isReady == (moment.energy >= cost) && moment.stateText == (moment.moves < need ? "not ready" : moment.moves == need ? "ready" : "late")) }
                    }
                }
            }
        }
        #expect(asked > 100)
    }

    @Test func energyStopsAtTheCap() {
        let charge = EnergyCharge(gain: 30, cost: 95)
        #expect(charge.moves == 4 && charge.energy(after: 4) == 100 && charge.leftOver == 5)
        #expect(EnergyCharge(start: 60, gain: 7, cost: 50).moves == 0)
    }

    @Test func words() throws {
        let great = try Shipped.roster(.great)
        let azumarill = try #require(great.opponents.first { $0.id.rawValue == "azumarill" })
        let playRough = try #require(azumarill.charged.first { $0.id == "PLAY_ROUGH" })
        #expect(playRough.type == .fairy && azumarill.fast.type == .water)
        var random = seeded(3)
        let count = DrillQuestion.count(.draw(azumarill, playRough, using: &random))
        #expect(count.setting == nil && count.fullSetting == "Azumarill uses Bubble, from 0 energy.")
        #expect(count.promptLines.map(\.text) == ["How many Bubbles to", "Play\u{A0}Rough?"] && count.promptLines.map(\.isMain) == [false, true])
        #expect(count.prompt.plainSpaces == "How many Bubbles to Play Rough?")
        #expect(count.verdict(on: .count(4)).headline == "Not ready after 4: 44 of 60.")
        #expect(count.verdict(on: .count(6)).headline == "6, with 6 left over.")
        #expect(count.verdict(on: .count(8)).spoken(isRight: false) == "Missed. Sooner: after 6, not 8. After 6 it has 66 energy. Play Rough needs 60, 6 left over.")
        #expect(count.verdict(on: .count(4)).spoken(isRight: false) == "Missed. Not ready after 4: 44 of 60. It takes 6: 66 energy, 6 left over.")

        func read(_ attack: PokemonType, _ id: String) throws -> DrillQuestion {
            .read(ReadQuestion(opponent: try #require(great.opponents.first { $0.id.rawValue == id }), attack: attack))
        }
        let quagsire = try read(.electric, "quagsire_shadow")
        #expect(quagsire.fullSetting == "Quagsire is Water and Ground." && quagsire.prompt == "Electric into Quagsire. How well does it hit?")
        #expect(quagsire.verdict(on: .read(.resisted)) == DrillVerdict("Resisted, 0.625x"))
        #expect(quagsire.verdict(on: .read(.superEffective)) == DrillVerdict("No, resisted: 0.625x", "Water is weak to Electric, but Ground resists it twice over."))
        #expect(quagsire.verdict(on: nil).headline == "Resisted, 0.625x" && quagsire.fact == "Electric into Water and Ground: 0.625x")
        // An equals sign only before an exact number.
        func result(_ attack: PokemonType, _ types: [PokemonType]) -> String { ReadQuestion(opponent: Opponent(id: SpeciesID(rawValue: "x"), name: "X", types: types, fast: azumarill.fast, charged: []), attack: attack).resultText }
        #expect(result(.electric, [.water, .ground]) == "= 0.625x" && result(.grass, [.water, .ground]) == "= 2.56x" && result(.normal, [.water]) == "= 1x")
        #expect(result(.fighting, [.ghost]) == "\u{2248} 0.39x" && result(.fighting, [.ghost, .fairy]) == "\u{2248} 0.24x")
        #expect(try read(.dragon, "clefable").verdict(on: nil).details == ["Fairy resists Dragon twice over."])
        #expect(try read(.normal, "clefable").verdict(on: nil).details == ["Fairy takes 1x from Normal."])
        #expect(try read(.normal, "quagsire_shadow").verdict(on: nil).details == ["Water and Ground take 1x from Normal."])
        #expect(try read(.grass, "quagsire_shadow").verdict(on: nil).details == ["Water is weak to Grass, and Ground is weak to it."])

        // Hex gives 13 and Surf costs 45: ready after 4 with 7 over, then after 3 more.
        let hex = FastMove(id: "HEX", name: "Hex", energyGain: 13, turns: 3, type: .ghost), surf = ChargedMove(id: "SURF", name: "Surf", energy: 45)
        let jellicent = Opponent(id: SpeciesID(rawValue: "jellicent"), name: "Jellicent", types: [.water, .ghost], fast: hex, charged: [surf])
        let first = DrillQuestion.call(CallQuestion(opponent: jellicent, charged: surf, charge: jellicent.charge(surf), isAgain: false))
        #expect(first.prompt == "Tap when it can throw Surf." && first.setting == nil && first.fullSetting == "Jellicent uses Hex.")
        #expect(first.verdict(on: .call(after: 3)).headline == "One early: 39 of 45.")
        #expect(first.verdict(on: .call(after: 0)).headline == "Four early: 0 of 45.")
        #expect(first.verdict(on: .call(after: 5)) == DrillVerdict("No call in time.", "It was ready after 4: 52 energy."))
        var again = CallQuestion(opponent: jellicent, charged: surf, charge: jellicent.charge(surf, from: 7), isAgain: true)
        #expect(DrillQuestion.call(again).setting == "It threw. 7 energy left.")
        #expect(again.charge.moves == 3 && again.floodText == "Right on time: 3 more moves")
        again.isAfterMiss = true
        #expect(DrillQuestion.call(again).setting == "Suppose it threw on time: 7 energy left.")
        #expect(again.moments(given: 2).map(\.spoken) == ["after 2: 33 energy, not ready, your tap", "after 3: 46 energy, ready", "after 4: 59 energy, late"])
        #expect(again.moments(given: 4).map(\.spoken).last == "after 4: 59 energy, late, no call yet")

        #expect(Round.teamText(.great, due: 0) == "10 questions. From PvPoke's Great League top 100.")
        #expect(Round.teamText(.great, due: 1) == "10 questions. 1 of their counts is due again today." && Round.teamText(.great, due: 3) == "10 questions. 3 of their counts are due again today.")
    }

    @Test func typeOfAMoveIsOptional() throws {
        let moves = try #require(Moves(gamemaster: Data("""
            {"moves": [{"moveId": "A", "name": "A", "energyGain": 3, "turns": 1, "type": "fire"},
                       {"moveId": "B", "name": "B", "energyGain": 0, "energy": 35},
                       {"moveId": "C", "name": "C", "energyGain": 0, "energy": 35, "type": "none"}]}
            """.utf8)))
        #expect(moves.fast["A"]?.type == .fire && moves.charged.count == 2 && moves.charged.values.allSatisfy { $0.type == nil })
    }

    /// Every question about what comes after the first throw, against energies read from the file and added up one by one.
    @Test(arguments: League.allCases) func everyNextThrow(_ league: League) throws {
        let raw = try Shipped.rawMoves()
        var same = 0, fewer = 0
        for one in try Shipped.roster(league).opponents {
            let questions = NextThrowQuestion.all(one), gain = try #require(raw[one.fast.id]?["energyGain"] as? Int)
            #expect(one.supports(.nextThrow) == !questions.isEmpty)
            if one.name.hasPrefix("Aegislash") { #expect(questions.isEmpty) }
            // Left out are exactly those with nothing left over.
            let exact = try one.charged.filter { move in
                let cost = try #require(raw[move.id]?["energy"] as? Int)
                return countByHand(gain: gain, cost: cost).energy == cost
            }
            if !one.name.hasPrefix("Aegislash") { #expect(questions.map(\.charged) == one.charged.filter { !exact.contains($0) }) }
            for question in questions {
                let cost = try #require(raw[question.charged.id]?["energy"] as? Int), drill = DrillQuestion.nextThrow(question)
                let first = countByHand(gain: gain, cost: cost), left = first.energy - cost
                let (need, energy) = countByHand(gain: gain, cost: cost, start: left)
                #expect(1..<gain ~= left && question.options == [first.count - 1, first.count] && first.count > 1)
                #expect(question.options.filter { drill.isRight(.count($0)) } == [need])
                if need == first.count { same += 1 } else { fewer += 1 }
                #expect(drill.setting == "It threw \(unbroken(question.charged.name)). \(left) energy left.")
                #expect(drill.fullSetting.plainSpaces == "\(one.name) threw \(question.charged.name) after \(first.count) \(one.fast.pluralName). \(left) energy left.")
                #expect(question.firstText == "The first \(question.charged.name) took \(first.count)")
                #expect(drill.prompt.plainSpaces == "\(one.fast.pluralName) to the next one?")
                #expect(drill.fact.plainSpaces == "\(one.name): \(need) \(need == 1 ? one.fast.name : one.fast.pluralName) to the next \(question.charged.name)")
                let isSame = need == first.count, saved = "The \(left) left over saved one."
                #expect(drill.verdict(on: .count(need)) == DrillVerdict(isSame ? "\(need) again: \(energy) energy, needs \(cost)." : "Only \(need). \(saved)"))
                #expect(drill.verdict(on: nil).headline == (isSame ? "\(need) again." : "Only \(need)."))
                let other = question.options.first { $0 != need }!, wrong = drill.verdict(on: .count(other))
                if other < need {
                    let before = left + other * gain
                    #expect(before < cost && wrong == DrillVerdict("Not ready after \(other): \(before) of \(cost).", "It takes \(need) again: \(energy) energy."))
                } else {
                    #expect(!isSame && wrong == DrillVerdict("Sooner: after \(need), not \(other).", saved))
                }
                #expect(drill.misjudged(by: .count(other)) == [.count(fast: one.fast.id, charged: question.charged.id)])
            }
        }
        #expect(same > 20 && fewer > 20)
    }

    /// Every count that What can it throw asks about, for every Pokemon it is asked of.
    @Test(arguments: League.allCases) func everyCanThrow(_ league: League) throws {
        let raw = try Shipped.rawMoves()
        var asked = 0
        for one in try Shipped.roster(league).opponents {
            let questions = CanThrowQuestion.all(one), gain = try #require(raw[one.fast.id]?["energyGain"] as? Int)
            let costs = try one.charged.map { try #require(raw[$0.id]?["energy"] as? Int) }, counts = costs.map { countByHand(gain: gain, cost: $0).count }
            #expect(one.supports(.canThrow) == !questions.isEmpty)
            #expect(questions.isEmpty == (costs.count != 2 || costs[0] == costs[1] || counts[0] == counts[1] || counts.min()! < 2 || !one.knowsAllMoves), "\(one.name)")
            for question in questions {
                asked += 1
                let drill = DrillQuestion.canThrow(question)
                var energy = 0
                for _ in 0..<question.count { energy = min(energy + gain, 100) }
                let ready = zip(one.charged, costs).filter { $0.1 <= energy }.sorted { $0.1 < $1.1 }.map(\.0.name)
                let right = ready.isEmpty ? "Nothing yet" : ready.count == 1 ? "Only \(ready[0])" : ready.joined(separator: " or ")
                #expect(drill.options.count == 3 && Set(drill.options.map(drill.text)).count == 3)
                #expect(drill.options.filter(drill.isRight).map { drill.text($0).plainSpaces } == [right])
                let shots = question.count == 1 ? one.fast.name : one.fast.pluralName
                #expect(drill.setting?.plainSpaces == "\(question.count) \(shots) so far. No energy spent.")
                let sum = question.count * gain
                #expect(question.sumText == "\(question.count) x \(gain)" + (sum <= 100 ? " = \(sum)" : ": full, 100"))
                #expect(drill.fact.plainSpaces == "\(one.name), \(question.count) \(shots): \(ready.isEmpty ? "nothing yet" : ready.count == 1 ? "only \(ready[0])" : right)")
                let sorted = zip(one.charged, costs).sorted { $0.1 < $1.1 }
                let headline = (ready.count == 0 ? "Nothing yet" : ready.count == 1 ? "Only \(unbroken(ready[0]))" : "Either one") + "."
                #expect(drill.verdict(on: nil) == DrillVerdict(headline, "It has \(energy) energy. \(unbroken(sorted[0].0.name)) needs \(sorted[0].1), \(unbroken(sorted[1].0.name)) \(sorted[1].1)."))
                for option in drill.options {
                    let verdict = drill.verdict(on: option)
                    for text in [verdict.headline] + verdict.details { #expect(numbers(text).allSatisfy { $0 <= 100 }) }
                    if drill.isRight(option) { #expect(verdict == DrillVerdict(headline)); continue }
                    // It names a move about which the answer was wrong, with its own cost.
                    let said = drill.text(option).plainSpaces
                    let (move, cost) = try #require(sorted.first { said.contains($0.0.name) != ready.contains($0.0.name) })
                    #expect(verdict.headline == (ready.contains(move.name) ? "\(unbroken(move.name)) is ready." : "Not \(unbroken(move.name)): it has \(energy) of \(cost)."))
                    let other = sorted.first { $0.0.name != move.name }!
                    #expect(verdict.details == [ready.contains(move.name) ? drill.verdict(on: nil).details[0] : ready.isEmpty ? "Nothing yet. \(unbroken(other.0.name)) needs \(other.1)." : "Only \(unbroken(other.0.name)), which needs \(other.1)."])
                }
                // A miss is a miss of the moves about which the answer was wrong.
                for option in drill.options {
                    let said = drill.text(option).plainSpaces
                    let wrong = one.charged.filter { move in said.contains(move.name) != ready.contains(move.name) }
                    #expect(Set(drill.misjudged(by: option)) == Set(wrong.map { .count(fast: one.fast.id, charged: $0.id) }), "\(one.name) \(said)")
                }
                #expect(drill.misjudged(by: nil).count == 2)
            }
            #expect(questions.isEmpty || Set(questions.map(\.answer)) == Set(ThrowChoice.allCases))
        }
        #expect(asked > 200)
    }

    @Test func manyOfAMove() throws {
        let names = try Set(League.allCases.flatMap { try Shipped.roster($0).opponents.map(\.fast) })
        let plurals = Dictionary(names.map { ($0.name, $0.pluralName) }) { one, _ in one }
        for (name, plural) in ["Mud Shot": "Mud Shots", "Volt Switch": "Volt Switches", "Hex": "Hexes", "Scratch": "Scratches", "Astonish": "Astonishes",
                               "Geomancy": "Geomancies", "Bubble": "Bubbles"] { #expect(plurals[name] == plural) }
        #expect(FastMove(id: "", name: "X Play", energyGain: 1, turns: 1).pluralName == "X Plays")
    }

    /// All 25 pairs of turns, by playing both sides turn by turn.
    @Test func everyTiming() {
        func move(_ name: String, _ turns: Int) -> FastMove { FastMove(id: name, name: name, energyGain: 5, turns: turns) }
        for yours in 1...5 {
            for theirs in 1...5 {
                let question = TimingDrillQuestion(yours: move("Dragon Tail", yours), theirs: move("Thunder Fang", theirs)), drill = DrillQuestion.timing(question)
                #expect(drill.setting == nil && drill.fullSetting.plainSpaces == "You: Dragon Tail, \(yours) turn\(yours == 1 ? "" : "s"). They: Thunder Fang, \(theirs) turn\(theirs == 1 ? "" : "s").")
                #expect(drill.options.map(drill.text) == ["1", "2", "3", "4", "No difference"])
                #expect(drill.items == [.timing(yours: yours, theirs: theirs)])
                // Turn by turn: what is left of the move that they are in.
                func left(after count: Int) -> Int {
                    var left = theirs
                    for _ in 0..<count * yours { left = left == 1 ? theirs : left - 1 }
                    return left
                }
                let all = (1...40).map(left), fewest = all.min()!, isSame = Set(all).count == 1
                #expect((1...40).allSatisfy { question.turnsLeft(after: $0) == all[$0 - 1] })
                let good = isSame ? [] : (1...4).filter { all[$0 - 1] == fewest }
                #expect(isSame || !good.isEmpty)
                // The rule is in every question, not only in the answer: a moment that ends both moves leaves all of the next one.
                #expect(drill.prompt == "Leave the fewest turns of their move. If one just ended, the whole next one is left. Throw after which of yours?")
                for count in 1...4 where count * yours % theirs == 0 { #expect(all[count - 1] == theirs && !good.contains(count)) }
                #expect(question.goodCounts == good)
                #expect(drill.options.filter(drill.isRight) == (isSame ? [.timing(after: nil)] : good.map { .timing(after: $0) }))
                let list = good.map(String.init).joined(separator: " or ")
                #expect(drill.fact == "\(yours) turn\(yours == 1 ? "" : "s") v \(theirs): " + (isSame ? "no difference" : "after \(list)"))
                for option in drill.options {
                    let verdict = drill.verdict(on: option)
                    for word in ["free", "best", "mistake"] { #expect(!(verdict.headline + verdict.details.joined()).contains(word)) }
                    if isSame {
                        #expect(all[0] == theirs)  // every one of yours ends together with one of theirs
                        #expect(verdict == DrillVerdict("No difference.", "Yours always end when one of theirs does."))
                        continue
                    }
                    let left = "only \(fewest) turn\(fewest == 1 ? " is" : "s are") left in their move."
                    if case .timing(let count?) = option, !good.contains(count) {
                        let turns = all[count - 1]
                        #expect(verdict == DrillVerdict(turns == theirs ? "After \(count), their next move begins." : "After \(count): \(turns) turn\(turns == 1 ? "" : "s") left in their move.",
                                                        "After \(list), \(left)"))
                    } else if option == .timing(after: nil) {
                        let most = all[..<4].max()!, others = (1...4).filter { all[$0 - 1] == most }.map(String.init).joined(separator: " or ")
                        #expect(most > fewest)
                        #expect(verdict == DrillVerdict("It does matter.", "After \(list), \(left)", "After \(others), \(most == theirs ? "all " : "")\(most) turns are left."))
                        if yours == 2, theirs == 5 { #expect(verdict.details[1] == "After 3, 4 turns are left.") }  // not "After 3, 4."
                    } else {
                        #expect(verdict == DrillVerdict("After \(list).", "Then \(left)"))
                    }
                }
                let shown = drill.verdict(on: nil)
                #expect(shown.details.count == (isSame ? 1 : 2))
                if !isSame {
                    let step = numbers(shown.details[1])[0]
                    #expect(shown.details[1] == "It repeats every \(step) of yours.")
                    for index in good[0]...40 { #expect((all[index - 1] == fewest) == ((index - good[0]) % step == 0)) }
                }
            }
        }
    }

    /// By playing both sides turn by turn: the best throws leave the opponent the fewest turns of the move under way.
    @Test func bestTiming() {
        for yours in 1...5 {
            for theirs in 1...5 {
                let timing = ChargeTiming.best(yourTurns: yours, theirTurns: theirs)
                let left = (1...40).map { (($0 * yours + theirs - 1) / theirs) * theirs - $0 * yours }  // 0 if both end together
                let some = left.filter { $0 > 0 }
                for (index, turns) in left.enumerated() {
                    #expect(timing.isBest(after: index + 1) == (turns > 0 && turns == some.min()), "\(yours) \(theirs) \(index + 1)")
                }
            }
        }
    }
}

@Suite struct RosterTests {
    @Test func shadowAndNormalWithTheSameMovesAreOne() throws {
        for league in League.allCases {
            let roster = try Shipped.roster(league), names = roster.opponents.map(\.name)
            #expect(Set(names).count == names.count)
            #expect(!names.contains { $0.contains("(Shadow)") })
            #expect(roster.opponents.allSatisfy { $0.charged.allSatisfy { $0.type != nil } && $0.fast.type != nil })
        }
        let great = try Shipped.roster(.great)
        #expect(great.opponents.filter { $0.name.contains("Quagsire") }.map(\.name) == ["Quagsire"])
        #expect(great.opponents.contains { $0.name == "Aegislash (Shield)" && $0.changesForm && !$0.supports(.callAgain) })
        #expect(great.opponents.contains { $0.name.hasPrefix("Shadow ") })
    }

    /// Whoever is the most due, the three can be asked everything that a round asks.
    @Test(arguments: League.allCases) func teams(_ league: League) throws {
        let roster = try Shipped.roster(league), moves = try Shipped.moves.get()
        var mastery = Mastery(), random = seeded(1), met: Set<SpeciesID> = []
        for index in 0..<300 {
            let today = Shipped.today.adding(index / 5), team = roster.nextTeam(mastery, on: today)
            let round = try #require(Round(team, byDue: { mastery.byDue($0, moves: moves, on: today) }, using: &random))
            for question in round.slots.map(\.question) { for item in question.items { mastery.record(item, isRight: index % 7 > 0, as: .firstAsk, moves: moves, on: today) } }
            #expect(team[1].supports(.nextThrow) && team[2].supports(.canThrow) && team[2].supports(.callAgain))
            met.formUnion(team.map(\.id))
        }
        #expect(Double(met.count) > 0.9 * Double(roster.opponents.count), "\(met.count) of \(roster.opponents.count)")
    }

    @Test func firstTeam() throws {
        #expect(try Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today).map(\.name) == ["Mimikyu", "Cramorant", "Melmetal"])
    }

    @Test func noTeam() throws {
        let rankings = try #require(Rankings(Data(#"[{"speciesId": "ditto", "rating": 1, "moveset": ["TRANSFORM"]}]"#.utf8), species: Shipped.species.get()))
        #expect(try Roster(rankings, moves: Shipped.moves.get(), species: Shipped.species.get(), league: .great) == nil)
    }
}

@Suite struct RoundTests {
    /// Many teams: each round moves its three to the back.
    private func rounds(_ league: League, _ count: Int) throws -> [Round] {
        let roster = try Shipped.roster(league), moves = try Shipped.moves.get()
        var random = seeded(7), mastery = Mastery(), today = Shipped.today
        return try (0..<count).map { index in
            if index % 20 == 0 { today = today.adding(1) }
            let team = roster.nextTeam(mastery, on: today)
            for one in team { for move in one.charged { mastery.record(one.item(move), isRight: index % 3 > 0, as: .firstAsk, moves: moves, on: today) } }
            return try #require(Round(team, using: &random))
        }
    }

    private func right(_ question: DrillQuestion) -> DrillAnswer {
        if case .call(let call) = question { .call(after: call.charge.moves) } else { question.options.first(where: question.isRight)! }
    }

    private func wrong(_ question: DrillQuestion) -> DrillAnswer { question.options.first { !question.isRight($0) } ?? .call(after: 0) }

    /// Over many rounds no answer is a safe guess: each reading comes up a third of the time, and no place among the six stands out.
    @Test(arguments: League.allCases) func answerMix(_ league: League) throws {
        let rounds = try rounds(league, 2000), questions = rounds.flatMap { $0.slots.map(\.question) }
        let reads = questions.compactMap { if case .read(let read) = $0 { read.answer } else { nil } }
        for answer in ReadAnswer.allCases {
            #expect(abs(Double(reads.count { $0 == answer }) / Double(reads.count) - 1.0 / 3) < 0.03, "\(answer)")
        }
        let counts = questions.compactMap { if case .count(let count) = $0 { count } else { nil } }
        // Of the answers from 6 up, which can stand in every place.
        let places = counts.filter { $0.charge.moves >= 6 }.map { $0.options.firstIndex(of: $0.charge.moves)! }
        for place in 0..<6 { #expect(abs(Double(places.count { $0 == place }) / Double(places.count) - 1.0 / 6) < 0.03, "\(place)") }
        for need in 1..<6 {
            let places = counts.filter { $0.charge.moves == need }.map { $0.options.firstIndex(of: need)! }
            #expect(places.allSatisfy { $0 < need })
            if places.count > 300 { for place in 0..<need { #expect(abs(Double(places.count { $0 == place }) / Double(places.count) - 1 / Double(need)) < 0.1) } }
        }
        for round in rounds {
            let asked = round.slots.compactMap { if case .count(let count) = $0.question { count } else { nil } }
            #expect(asked.count { $0.charge.moves == 5 } <= 1)
            #expect(Set([0, 1, 2, 3, 5, 6].map { round.slots[$0].question.items }).count == 6)
        }
        // One fewer or as many, about half the time each.
        let next = questions.compactMap { if case .nextThrow(let next) = $0 { next } else { nil } }
        let share = Double(next.count { $0.charge.moves == $0.options[0] }) / Double(next.count)
        #expect(next.count == rounds.count && abs(share - 0.5) < 0.1, "\(share)")
        let throwing = questions.compactMap { if case .canThrow(let question) = $0 { question.answer } else { nil } }
        for answer in ThrowChoice.allCases { #expect(abs(Double(throwing.count { $0 == answer }) / Double(throwing.count) - 1.0 / 3) < 0.05, "\(answer)") }
    }

    @Test func theLiveMoveWasNotJustCounted() throws {
        for round in try rounds(.great, 200) {
            #expect(round.slots.map(\.opponent) == [0, 0, 1, 1, 1, 2, 2, 2, 2, 2])
            #expect(round.slots[8].question.items != round.slots[6].question.items)
            guard case .call(let first) = round.slots[8].question, case .call(let second) = round.slots[9].question else { Issue.record("not live"); return }
            #expect(first.charge.start == 0 && second.charge.start == first.charge.leftOver && second.isAgain && !first.isAgain)
        }
    }

    @Test func flawless() throws {
        var random = seeded(1)
        var round = try #require(Round(Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today), streak: 6, using: &random))
        for number in 1...10 {
            #expect(!round.isReturn && round.answered == number - 1)
            round.advance()  // not before it is answered
            #expect(round.current == number - 1)
            round.answer(right(round.question))
            round.answer(wrong(round.question))  // a second tap changes nothing
            #expect(round.isRight == true && round.streak == 6 + number)
            round.advance()
        }
        #expect((0...2).map { round.score(against: $0)?.right } == [2, 3, 5])
        #expect(round.isOver && round.isFlawless && round.scoreText == "10 of 10 right the first time" && round.stoppedText == nil)
        #expect(round.missed.isEmpty && round.streak == 16 && round.longestStreak == 16 && round.given.count == 10)
    }

    /// Plays every pattern of right and wrong first answers and checks the rules for what comes back.
    @Test func comebacks() throws {
        var random = seeded(2)
        let start = try #require(Round(Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today), streak: 3, using: &random))
        for pattern in 0..<1024 {
            var round = start, asked: [(slot: Int, isReturn: Bool)] = []
            while !round.isOver {
                asked.append((round.current, round.isReturn))
                let isRight = round.isReturn ? pattern % 3 > 0 : pattern >> round.current & 1 == 0
                let before = (round.right, round.streak)
                if isRight { round.answer(self.right(round.question)) } else { round.answer(pattern % 2 == 0 ? nil : wrong(round.question)) }
                // In variables, because #expect writes out a whole round.
                let result = round.isRight, right = round.right, streak = round.streak
                #expect(result == isRight)
                #expect(streak == (round.isReturn ? before.1 : isRight ? before.1 + 1 : 0) && (!round.isReturn || right == before.0))
                round.advance()
            }
            #expect(asked.filter { !$0.isReturn }.map(\.slot) == Array(0..<10))
            let returns = asked.indices.filter { asked[$0].isReturn }
            let missed = (0..<10).filter { pattern >> $0 & 1 == 1 }
            // The first two that are missed come back, but none after the 7th question, so nothing that is missed later than in the 5th.
            #expect(returns.map { asked[$0].slot } == Array(missed.filter { $0 < 5 }.prefix(2)), "\(missed) \(asked)")
            #expect(Set(returns.map { asked[$0].slot }).count == returns.count)
            for index in returns {
                let first = try #require(asked.firstIndex { $0.slot == asked[index].slot })
                #expect(first < index && 2...3 ~= index - first && missed.contains(asked[index].slot))
                #expect(!asked[..<index].contains { $0.slot >= 6 })
            }
            #expect(round.right == 10 - missed.count && round.missed.count == missed.count && round.answered == 10)
            #expect(round.slots.count { $0.outcome == .recovered } == (pattern % 3 > 0 ? returns.count : 0))
            #expect(round.isFlawless == (pattern == 0))
            for slot in round.missed where pattern % 2 == 1 {
                switch slot.question {
                case .read, .count, .nextThrow, .canThrow, .timing:
                    if slot.answer == .canThrow(.cheaper) { #expect(slot.missDetail!.hasPrefix("You said only ")) }
                    #expect(slot.missDetail?.lowercased() == "you said \(slot.question.text(slot.answer!).lowercased()).")
                case .call(let call): #expect(slot.missDetail!.contains("early: \(call.charge.start) of \(call.charge.cost)."))
                }
            }
        }
    }

    @Test func aMissedCallSaysThatTheNextGoesOnAsIfOnTime() throws {
        var random = seeded(4)
        let start = try #require(Round(Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today), using: &random))
        for isMiss in [false, true] {
            var round = start
            while round.current < 9 {
                round.answer(isMiss && round.current == 8 ? .call(after: 0) : right(round.question))
                round.advance()
            }
            guard case .call(let second) = round.question else { Issue.record("not live"); return }
            #expect(second.isAfterMiss == isMiss)
        }
    }

    @Test func endingEarly() throws {
        var random = seeded(5)
        var round = try #require(Round(Shipped.roster(.ultra).nextTeam(Mastery(), on: Shipped.today), using: &random))
        for number in 0..<6 {
            round.answer(number == 5 ? nil : right(round.question))
            round.advance()
        }
        round.end()
        let last = round.score(against: 2)
        #expect(last?.right == 0 && last?.answered == 1)
        #expect(round.missed.map(\.missDetail) == ["You asked to be shown."])
        #expect(round.isOver && round.scoreText == "5 of 6" && round.stoppedText == "You stopped early." && !round.isFlawless)
    }

    @Test func aRematchAsksOtherThings() throws {
        var random = seeded(6)
        let team = try Shipped.roster(.master).nextTeam(Mastery(), on: Shipped.today)
        let first = try #require(Round(team, using: &random)), items = Set(first.slots.flatMap(\.question.items))
        let second = try #require(Round(team, avoiding: items, using: &random))
        for slot in [0, 2, 5] { #expect(items.isDisjoint(with: second.slots[slot].question.items)) }
        #expect([1, 3, 6].contains { second.slots[$0].question.items != first.slots[$0].question.items })
    }

    /// What is due is asked first, also among the attacks.
    @Test func theMostDueIsAsked() throws {
        let team = try Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today)
        for choice in Round.moveChoices(team) {
            let wanted = zip(team, choice).map { $0.item($1) }, reads = team.map { $0.item(.fire) }
            for seed in 0..<10 {
                var random = seeded(UInt64(seed))
                let round = try #require(Round(team, byDue: { items in items.filter { (wanted + reads).contains($0) } + items.filter { !(wanted + reads).contains($0) } }, using: &random))
                #expect(Set([1, 3, 6].flatMap { round.slots[$0].question.items }) == Set(wanted))
                for (slot, one) in zip([0, 2, 5], round.team) {
                    guard case .read(let read) = round.slots[slot].question else { Issue.record("no read"); return }
                    if read.answer == ReadAnswer(steps: PokemonType.fire.steps(against: one.types)) { #expect(read.attack == .fire) }
                }
            }
        }
    }

    // MARK: Drills

    @Test(arguments: League.allCases) func countsDrill(_ league: League) throws {
        let roster = try Shipped.roster(league)
        var random = seeded(8)
        for _ in 0..<100 {
            let round = try #require(Round.counts(roster, streak: 2, using: &random))
            let counts = round.slots.compactMap { if case .count(let count) = $0.question { count } else { nil } }
            #expect(round.kind == .drill(.counts) && round.team.isEmpty && round.streak == 2 && counts.count == 10)
            #expect(Set(counts.map(\.opponent.id)).count == 10 && Set(round.slots.flatMap(\.question.items)).count == 10)
            #expect(counts.count { $0.charge.moves == 5 } <= 1)
        }
        let due = roster.opponents.suffix(9).map { one in one.item(one.charged.first { one.charge($0).moves != 5 } ?? one.charged[0]) }
        let round = try #require(Round.counts(roster, byDue: { items in items.filter(due.contains) + items.filter { !due.contains($0) } }, using: &random))
        #expect(round.slots.flatMap(\.question.items).count(where: due.contains) >= 6)
    }

    @Test(arguments: League.allCases) func typesDrill(_ league: League) throws {
        let roster = try Shipped.roster(league)
        var random = seeded(9), answers: [ReadAnswer: Int] = [:]
        for _ in 0..<150 {
            let round = try #require(Round.types(roster, using: &random))
            let reads = round.slots.compactMap { if case .read(let read) = $0.question { read } else { nil } }
            #expect(round.kind == .drill(.types) && reads.count == 10 && Set(reads.map { SortedTyping($0.opponent.types) }).count == 10)
            for read in reads { answers[read.answer, default: 0] += 1 }
        }
        for answer in ReadAnswer.allCases { #expect(abs(Double(answers[answer] ?? 0) / 1500 - 1.0 / 3) < 0.05) }
        let one = roster.opponents[40], item = one.item(.ice)
        let hits = (0..<50).count { _ in
            Round.types(roster, byDue: { items in items.filter { $0 == item } + items.filter { $0 != item } }, using: &random)!.slots.contains { $0.question.items == [item] }
        }
        #expect(hits > 40)  // unless none of the ten drawn answers was that of the item
    }

    @Test func timingDrill() throws {
        let moves = try Shipped.timingMoves()
        var random = seeded(10), seen: Set<[MasteryItem]> = []
        for _ in 0..<200 {
            let round = Round.timing(moves, using: &random), items = round.slots.map(\.question.items)
            #expect(round.kind == .drill(.timing) && items.count == 10 && Set(items).count == 10)
            #expect(round.slots.count { $0.question.isRight(.timing(after: nil)) } == 3)
            for slot in round.slots {
                guard case .timing(let question) = slot.question else { Issue.record("not timing"); return }
                #expect(question.yours != question.theirs || question.yours.turns == 5)  // there is only one such move
            }
            seen.formUnion(items)
        }
        #expect(seen.count == 25)  // every pair of turns
        #expect(try TimingMoves(rankings: [], moves: Shipped.moves.get()) == nil)
    }

    /// The words of a drill's end and beginning.
    @Test func drillWords() throws {
        let slow = FastMove(id: "S", name: "Incinerate", energyGain: 20, turns: 5), quick = FastMove(id: "Q", name: "Mud Shot", energyGain: 9, turns: 1)
        #expect([slow, quick].map(\.turnsText) == ["5 turns", "1 turn"])
        #expect(TimingDrillQuestion.premise == "You have the energy to throw. Both fast moves start together, then repeat without a pause.")
        let play = ChargedMove(id: "P", name: "Play Rough", energy: 60), bubble = FastMove(id: "B", name: "Bubble", energyGain: 11, turns: 3)
        let azumarill = Opponent(id: SpeciesID(rawValue: "azumarill"), name: "Azumarill", types: [.water, .fairy], fast: bubble, charged: [play])
        #expect(NextThrowQuestion.all(azumarill).map(\.startText) == ["6 left over"])
        var random = seeded(11)
        let moves = try Shipped.timingMoves()
        var round = Round.timing(moves, using: &random)
        #expect(Round.Drill.allCases.map(\.title) == ["Counts", "Timing", "Types"] && Round.Drill.allCases.map(\.hint) == ["How many moves", "When to throw", "What hits hard"])
        while !round.isOver {
            round.answer(right(round.question))
            round.advance()
        }
        #expect(round.isFlawless && round.scoreText == "10 of 10 right the first time")
        // The chips: turns, and when to throw.
        for slot in round.slots { #expect(slot.chipText.contains(" v ") && slot.question.fact.hasSuffix(slot.chipDetail == "no diff." ? "no difference" : slot.chipDetail.replacing("\n", with: " "))) }
        let types = try #require(Round.types(Shipped.roster(.great), using: &random)), counts = try #require(Round.counts(Shipped.roster(.great), using: &random))
        for slot in types.slots { #expect(slot.chipDetail == slot.question.opponent!.types.map(\.name).joined(separator: "\n")) }
        for slot in counts.slots { 
            // The form too: Ninetales is not the one of Alola.
            let lines = slot.chipDetail.split(separator: "\n").joined(separator: " ").split(separator: " ")
            #expect(Set(lines) == Set(slot.question.opponent!.name.split { " ()".contains($0) }))
        }
    }

    /// The same two moves, and another answer: the row of a missed count says whose it is.
    @Test func aFactNamesThePokemon() throws {
        let shadowBall = ChargedMove(id: "SHADOW_BALL", name: "Shadow Ball", energy: 50)
        func fact(_ name: String, gain: Int) -> String {
            let one = Opponent(id: SpeciesID(rawValue: name), name: name, types: [.ghost], fast: FastMove(id: "PSYCHO_CUT", name: "Psycho Cut", energyGain: gain, turns: 2), charged: [shadowBall])
            var random = seeded(1)
            return DrillQuestion.count(.draw(one, shadowBall, using: &random)).fact.plainSpaces
        }
        #expect(fact("Aegislash (Shield)", gain: 6) == "Aegislash (Shield): 9 Psycho Cuts to Shadow Ball")
        #expect(fact("Gallade", gain: 9) == "Gallade: 6 Psycho Cuts to Shadow Ball")
        #expect(Round.unsavedText == "Not all of this round is saved. It is tried again after the next round. What is not saved is lost if you tap Done.")
    }

    @Test func theSameSeedGivesTheSameRound() throws {
        func texts(_ seed: UInt64) throws -> [String] {
            var random = seeded(seed)
            return try #require(Round(Shipped.roster(.great).nextTeam(Mastery(), on: Shipped.today), using: &random)).slots.map { "\($0.question.fullSetting) \($0.question.prompt) \($0.question.options)" }
        }
        #expect(try texts(5) == texts(5) && texts(5) != texts(6))
    }
}
