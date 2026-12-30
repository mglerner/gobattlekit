@testable import BattleCore
import Foundation
import Testing

/// The files that ship in the app, because the golden ones have no types of moves and no form changes.
private enum Shipped {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/Resources").standardized

    static func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name + ".json")) }

    static let gamemaster = Result { try data("gamemaster") }
    static let moves = Result { try #require(Moves(gamemaster: gamemaster.get())) }
    static let species = Result { try #require(SpeciesTable(gamemaster: gamemaster.get())) }

    static func roster(_ league: League) throws -> Roster {
        let rankings = try #require(Rankings(data("rankings_\(league.rawValue)"), species: species.get()))
        return try #require(Roster(rankings, moves: moves.get(), species: species.get(), league: league))
    }

    /// The gamemaster as plain JSON, for recomputing answers without the app's own reading of it.
    static func rawMoves() throws -> [String: [String: Any]] {
        let raw = try #require(JSONSerialization.jsonObject(with: gamemaster.get()) as? [String: Any])
        let moves = try #require(raw["moves"] as? [[String: Any]])
        return Dictionary(uniqueKeysWithValues: moves.map { ($0["moveId"] as! String, $0) })
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func seeded(_ seed: UInt64) -> QuizRandom<Seeded> { QuizRandom(Seeded(state: seed)) }

/// Adds up fast moves one at a time, as a battle does.
private func countByHand(gain: Int, cost: Int, start: Int = 0) -> (count: Int, energy: Int) {
    var energy = start, count = 0
    while energy < cost { (energy, count) = (min(energy + gain, 100), count + 1) }
    return (count, energy)
}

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
                let verdict = DrillQuestion.read(question).verdict(on: nil)
                #expect(verdict.details[0].contains(question.factorText) && verdict.headline == "It is \(right.text.lowercased()).")
                for type in one.types { #expect(verdict.details[0].contains(type.name)) }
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
                #expect(question.facts == ["\(one.fast.name) +\(gain)", "\(move.name) \(cost)"])
                #expect(drill.receipt == "\(one.fast.name) to \(move.name): \(need)")
                let enough = "\(energy) energy, and \(move.name) costs \(cost). " + (energy == cost ? "Nothing" : "\(energy - cost)") + " left over."
                for count in question.options {
                    let verdict = drill.verdict(on: .count(count))
                    if count < need {
                        #expect(verdict == DrillVerdict(headline: "Not ready after \(count): \(min(count * gain, 100)) of \(cost).",
                                                        details: ["It takes \(need): \(energy) energy."]))
                    } else {
                        #expect(verdict == DrillVerdict(headline: count == need ? "It takes \(need)." : "Ready before \(count). It takes \(need).", details: [enough]))
                    }
                    for text in [verdict.headline] + verdict.details { #expect(numbers(text).allSatisfy { $0 <= 100 }) }
                }
                #expect(drill.verdict(on: nil) == DrillVerdict(headline: "It takes \(need).", details: [enough]))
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
                    #expect(question.countText == "after \(need)\(more)")
                    #expect(drill.verdict(on: .call(after: need)).headline == "Ready after \(need)\(more).")
                    #expect(drill.verdict(on: .call(after: need + 1)).headline == "One late. It was ready after \(need)\(more).")
                    let before = start + (need - 1) * gain
                    #expect(before < cost)
                    #expect(drill.verdict(on: .call(after: need - 1)) == DrillVerdict(headline: "One early: \(before) of \(cost).",
                                                                                      details: ["Ready after \(need)\(more): \(energy) energy."]))
                    #expect(!drill.prompt.contains { $0.isNumber } && !drill.setting.contains { $0.isNumber } || one.name.contains { $0.isNumber } || move.name.contains { $0.isNumber })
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
        #expect(count.setting == "Azumarill uses Bubble.")
        #expect(count.prompt == "How many to charge Play Rough, from 0 energy?")
        #expect(count.verdict(on: .count(4)).headline == "Not ready after 4: 44 of 60.")
        #expect(count.verdict(on: .count(8)).headline == "Ready before 8. It takes 6.")
        #expect(count.verdict(on: .count(4)).spoken(isRight: false) == "Missed. Not ready after 4: 44 of 60. It takes 6: 66 energy.")

        func read(_ attack: PokemonType, _ id: String) throws -> DrillQuestion {
            .read(ReadQuestion(opponent: try #require(great.opponents.first { $0.id.rawValue == id }), attack: attack))
        }
        let quagsire = try read(.electric, "quagsire_shadow")
        #expect(quagsire.setting == "Electric attack into Quagsire (Water and Ground).")
        #expect(quagsire.prompt == "How hard does it hit, by type?")
        #expect(quagsire.verdict(on: .read(.resisted)) == DrillVerdict(headline: "Resisted.", details: ["Water 1.6x, Ground 0.39x: 0.625x."]))
        #expect(quagsire.verdict(on: .read(.superEffective)).headline == "It is resisted.")
        #expect(quagsire.receipt == "Electric into Water and Ground: 0.625x")
        #expect(try read(.dragon, "clefable").verdict(on: nil).details == ["Fairy takes 0.39x from Dragon."])

        // Hex gives 13 and Surf costs 45: ready after 4 with 7 over, then after 3 more.
        let hex = FastMove(id: "HEX", name: "Hex", energyGain: 13, turns: 3, type: .ghost), surf = ChargedMove(id: "SURF", name: "Surf", energy: 45)
        let jellicent = Opponent(id: SpeciesID(rawValue: "jellicent"), name: "Jellicent", types: [.water, .ghost], fast: hex, charged: [surf], changesForm: false)
        let first = DrillQuestion.call(CallQuestion(opponent: jellicent, charged: surf, charge: jellicent.charge(surf), isAgain: false))
        #expect("\(first.setting) \(first.prompt)" == "Jellicent is attacking. Tap when Surf is ready.")
        #expect(first.verdict(on: .call(after: 3)).headline == "One early: 39 of 45.")
        #expect(first.verdict(on: .call(after: 0)).headline == "Four early: 0 of 45.")
        #expect(first.verdict(on: .call(after: 5)).headline == "One late. It was ready after 4.")
        var again = CallQuestion(opponent: jellicent, charged: surf, charge: jellicent.charge(surf, from: 7), isAgain: true)
        #expect("\(DrillQuestion.call(again).setting) \(DrillQuestion.call(again).prompt)" == "Again. Tap when the next Surf is ready.")
        #expect(again.charge.moves == 3 && again.countText == "after 3 more")
        again.isAfterMiss = true
        #expect(DrillQuestion.call(again).setting == "As if thrown on time: 7 energy left.")
        #expect(again.leftOverText == "1 left over")
        #expect(great.sourceText == "Three from PvPoke's Great League top 100, with PvPoke's moves.")
    }

    @Test func typeOfAMoveIsOptional() throws {
        let moves = try #require(Moves(gamemaster: Data("""
            {"moves": [{"moveId": "A", "name": "A", "energyGain": 3, "turns": 1, "type": "fire"},
                       {"moveId": "B", "name": "B", "energyGain": 0, "energy": 35},
                       {"moveId": "C", "name": "C", "energyGain": 0, "energy": 35, "type": "none"}]}
            """.utf8)))
        #expect(moves.fast["A"]?.type == .fire && moves.charged.count == 2 && moves.charged.values.allSatisfy { $0.type == nil })
    }

    @Test func itemsForgetTheOrderOfTypes() {
        #expect(DrillItem.read(.ice, into: [.ground, .water]) == .read(.ice, into: [.water, .ground]))
        #expect(DrillItem.read(.ice, into: [.water]) != .read(.ice, into: [.water, .ground]))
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

    /// The three highest ranked, the third one that can be called twice; then the next three, until none are left.
    @Test(arguments: League.allCases) func teams(_ league: League) throws {
        let roster = try Shipped.roster(league)
        var played: Set<SpeciesID> = [], teams = 0
        while true {
            let team = roster.nextTeam(after: played)
            if played.contains(team[0].id) { break }
            teams += 1
            #expect(Set(team.map(\.id)).count == 3 && played.isDisjoint(with: team.map(\.id)))
            #expect(team[2].fast.turns >= 2 && team[2].charged.count > 1 && !team[2].changesForm)
            var random = seeded(UInt64(teams))
            #expect(Round(team, using: &random) != nil)
            played.formUnion(team.map(\.id))
        }
        #expect(teams >= 10)
    }

    @Test func firstTeam() throws {
        #expect(try Shipped.roster(.great).nextTeam(after: []).map(\.name) == ["Mimikyu", "Cramorant", "Melmetal"])
    }

    @Test func noTeam() throws {
        let rankings = try #require(Rankings(Data(#"[{"speciesId": "ditto", "rating": 1, "moveset": ["TRANSFORM"]}]"#.utf8), species: Shipped.species.get()))
        #expect(try Roster(rankings, moves: Shipped.moves.get(), species: Shipped.species.get(), league: .great) == nil)
    }
}

@Suite struct RoundTests {
    private func rounds(_ league: League, _ count: Int) throws -> [Round] {
        let roster = try Shipped.roster(league)
        var random = seeded(7), played: Set<SpeciesID> = []
        return try (0..<count).map { _ in
            let team = roster.nextTeam(after: played)
            if played.contains(team[0].id) { played = [] }
            played.formUnion(team.map(\.id))
            return try #require(Round(team, using: &random))
        }
    }

    private func right(_ question: DrillQuestion) -> DrillAnswer {
        switch question {
        case .read(let read): .read(read.answer)
        case .count(let count): .count(count.charge.moves)
        case .call(let call): .call(after: call.charge.moves)
        }
    }

    private func wrong(_ question: DrillQuestion) -> DrillAnswer { question.options.first { !question.isRight($0) } ?? .call(after: 0) }

    /// Over many rounds no answer is a safe guess: each reading comes up a third of the time, and no place among the six stands out.
    @Test(arguments: League.allCases) func answerMix(_ league: League) throws {
        let rounds = try rounds(league, 3000), questions = rounds.flatMap { $0.slots.map(\.question) }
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
            #expect(Set(round.slots.prefix(6).map(\.question.item)).count == 6)
        }
    }

    @Test func theLiveMoveWasNotJustCounted() throws {
        for round in try rounds(.great, 200) {
            #expect(round.slots.map(\.opponent) == [0, 0, 1, 1, 2, 2, 2, 2])
            #expect(round.slots[6].question.item != round.slots[5].question.item)
            guard case .call(let first) = round.slots[6].question, case .call(let second) = round.slots[7].question else { Issue.record("not live"); return }
            #expect(first.charge.start == 0 && second.charge.start == first.charge.leftOver && second.isAgain && !first.isAgain)
        }
    }

    @Test func flawless() throws {
        var random = seeded(1)
        var round = try #require(Round(Shipped.roster(.great).nextTeam(after: []), streak: 6, using: &random))
        for number in 1...8 {
            #expect(!round.isReturn && round.answered == number - 1)
            round.advance()  // not before it is answered
            #expect(round.current == number - 1)
            round.answer(right(round.question))
            round.answer(wrong(round.question))  // a second tap changes nothing
            #expect(round.isRight == true && round.streak == 6 + number)
            round.advance()
        }
        #expect(round.isOver && round.isFlawless && round.scoreText == "8 of 8 right the first time" && round.stoppedText == nil)
        #expect(round.missed.isEmpty)
    }

    /// Plays every pattern of right and wrong first answers and checks the rules for what comes back.
    @Test func comebacks() throws {
        var random = seeded(2)
        let start = try #require(Round(Shipped.roster(.great).nextTeam(after: []), streak: 3, using: &random))
        for pattern in 0..<256 {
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
            #expect(asked.filter { !$0.isReturn }.map(\.slot) == Array(0..<8))
            let returns = asked.indices.filter { asked[$0].isReturn }
            let missed = (0..<8).filter { pattern >> $0 & 1 == 1 }
            // The last one before the live questions only comes back if another does before it.
            let expected = min(missed.count { $0 < 5 }, 2)
            #expect(expected...max(expected, min(missed.count { $0 < 6 }, 2)) ~= returns.count, "\(missed) \(asked)")
            #expect(Set(returns.map { asked[$0].slot }).count == returns.count)
            for index in returns {
                let first = try #require(asked.firstIndex { $0.slot == asked[index].slot })
                #expect(first < index && 2...3 ~= index - first && missed.contains(asked[index].slot))
                #expect(!asked[..<index].contains { $0.slot >= 6 })
            }
            #expect(round.right == 8 - missed.count && round.missed.count == missed.count && round.answered == 8)
            #expect(round.slots.count { $0.outcome == .recovered } == (pattern % 3 > 0 ? returns.count : 0))
            #expect(round.isFlawless == (pattern == 0))
            for slot in round.missed where pattern % 2 == 1 {
                switch slot.question {
                case .read, .count: #expect(slot.answerText == "You said \(slot.answer!.text.lowercased()).")
                case .call(let call): #expect(slot.answerText.contains("early: \(call.charge.start) of \(call.charge.cost)."))
                }
            }
        }
    }

    @Test func aMissedCallSaysThatTheNextGoesOnAsIfOnTime() throws {
        var random = seeded(4)
        let start = try #require(Round(Shipped.roster(.great).nextTeam(after: []), using: &random))
        for isMiss in [false, true] {
            var round = start
            while round.current < 7 {
                round.answer(isMiss && round.current == 6 ? .call(after: 0) : right(round.question))
                round.advance()
            }
            guard case .call(let second) = round.question else { Issue.record("not live"); return }
            #expect(second.isAfterMiss == isMiss)
        }
    }

    @Test func endingEarly() throws {
        var random = seeded(5)
        var round = try #require(Round(Shipped.roster(.ultra).nextTeam(after: []), using: &random))
        for number in 0..<6 {
            round.answer(number == 5 ? nil : right(round.question))
            round.advance()
        }
        round.end()
        #expect(round.missed.map(\.answerText) == ["You asked to be shown."])
        #expect(round.isOver && round.scoreText == "5 of 6" && round.stoppedText == "You stopped after 6." && !round.isFlawless)
    }

    @Test func aRematchAsksOtherThings() throws {
        var random = seeded(6)
        let team = try Shipped.roster(.master).nextTeam(after: [])
        let first = try #require(Round(team, using: &random)), items = Set(first.slots.map(\.question.item))
        let second = try #require(Round(team, avoiding: items, using: &random))
        for slot in [0, 2, 4] { #expect(!items.contains(second.slots[slot].question.item)) }
        #expect((1...5).filter { $0 % 2 == 1 }.contains { second.slots[$0].question.item != first.slots[$0].question.item })
    }

    @Test func theSameSeedGivesTheSameRound() throws {
        func texts(_ seed: UInt64) throws -> [String] {
            var random = seeded(seed)
            return try #require(Round(Shipped.roster(.great).nextTeam(after: []), using: &random)).slots.map { "\($0.question.setting) \($0.question.prompt) \($0.question.options)" }
        }
        #expect(try texts(5) == texts(5) && texts(5) != texts(6))
    }
}
