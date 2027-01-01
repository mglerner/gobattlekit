import Foundation

/// Reads a question by its words. It answers when there is no on-device model, and it checks the model's answer.
enum AskWords {
    /// What a question can be about, in the order in which they win a draw.
    enum Topic: CaseIterable {
        case cost, buddy, matchups, targets, why, wins, build, level, order

        /// Words, or the starts of words if they end in "*".
        fileprivate var words: [String] {
            switch self {
            case .cost: ["stardust", "dust", "candy", "candies", "cost*", "cheap*", "expensive", "afford*", "short", "resources", "price*", "least", "save"]
            case .buddy: ["buddy", "buddies", "51"]
            case .matchups: ["change*", "differ*", "instead", "matchup*", "opponent*", "against", "beat*"]
            case .targets: ["target*", "floor*", "miss*", "meet*", "bulk", "threshold*", "gap*", "close*"]
            case .why: ["why", "ahead", "better", "worse", "versus", "vs", "compare*", "between", "than", "reason*"]
            case .wins: ["win*", "lose*", "loss*", "shield*", "battle*", "beat*", "rank*", "stat", "stats", "product", "strong*"]
            case .build: ["build*", "group*", "family"]
            case .level: ["level*", "cp", "high*", "power", "powered", "max", "maxed", "cap", "fit*"]
            case .order: ["which", "first", "best", "should", "keep", "choose", "pick", "priority", "order", "next", "worth", "one"]
            }
        }
    }

    /// "0/14/6", "0-14-6" or "0 14 6", each once.
    static func ivs(in text: String) -> [IVs] {
        text.matches(of: /\d+(?:\s?[\/\-]\s?\d+|\s\d+)*/)
            .compactMap { found in
                let numbers = found.output.split { !$0.isNumber }.compactMap { Int($0) }
                return numbers.count == 3 ? IVs(numbers[0], numbers[1], numbers[2]) : nil
            }
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Those with a word in the question, the most words first.
    static func topics(of question: String) -> [Topic] {
        let said = Set(question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let counts = Topic.allCases.map { topic in
            (topic: topic, count: said.count { word in topic.words.contains { $0.hasSuffix("*") ? word.hasPrefix($0.dropLast()) : word == $0 } })
        }
        return counts.enumerated().filter { $0.element.count > 0 }
            .sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element.topic)
    }

    /// What it is about. That it asks for a choice counts only if there is nothing else.
    static func topic(of question: String) -> Topic? {
        let topics = topics(of: question)
        return topics.first { $0 != .order } ?? topics.first
    }

    /// Whether the answer is a choice between copies, so that the app's order must not go unsaid.
    static func asksForChoice(_ question: String) -> Bool {
        let said = Set(question.lowercased().replacing(/best bud\w*/, with: "").split { !$0.isLetter }.map(String.init))
        return !said.isDisjoint(with: ["should", "first", "best"]) || said.contains("which") && !said.isDisjoint(with: ["one", "copy", "of"])
    }
}

/// What was picked to answer a question: by the on-device model, or by the words of the question. Nothing in it is to be
/// trusted before `AskAnswer` has gone over it.
public struct AskSelection: Hashable, Sendable {
    public enum Framing: Hashable, Sendable {
        /// This copy is the one to build.
        case recommend(String)
        case compare(String, String)
        /// Only the facts.
        case explain
        case cannotAnswer
    }

    public var framing: Framing
    /// Ids of facts, the most important first.
    public var facts: [String]

    public init(_ framing: Framing, _ facts: [String]) { (self.framing, self.facts) = (framing, facts) }
}

extension AskFacts {
    /// The selection by the words of the question: the same question always gives the same one.
    public var selectionByKeywords: AskSelection {
        let topics = AskWords.topics(of: question)
        guard let topic = AskWords.topic(of: question) else {
            // Nothing but a copy: whatever there is about it.
            guard let copy = named.first else { return AskSelection(.cannotAnswer, []) }
            return known(.explain, ["\(copy).build", "\(copy).standing", "\(copy).level", "\(copy).targets", "\(copy).cost"])
        }
        let isChoice = named.isEmpty && AskWords.asksForChoice(question)
        /// The copies to go through one by one.
        let subjects = named.isEmpty ? copies : named
        let first = named.first ?? best.first ?? copies.first ?? ""
        let pairID = pair.map { "pair.\($0)>\($1)" } ?? ""

        func about(_ fact: String) -> [String] { subjects.map { "\($0).\(fact)" } }
        switch topic {
        case .cost:
            if !named.isEmpty { return known(.explain, about("cost") + about("level")) }
            return known(isChoice ? .recommend(first) : .explain, [self["headline.cost"] == nil || !isChoice ? "headline" : "headline.cost", "\(first).cost", "ready", "least"] + (cheapest.map { ["pair.\(first)>\($0)", "\($0).targets"] } ?? []))
        case .buddy:
            // The sentence about all of them names those that it is of use to.
            guard named.isEmpty, let every = self["buddies"] else { return known(.explain, about("buddy")) }
            return known(.explain, ["buddies"] + about("buddy").filter { id in every.caveats.contains("caveat.buddy") && self[id]?.caveats.contains("caveat.buddy") == true })
        case .why, .matchups:
            guard let pair, named.count != 1 || copies.count > 1 else { return known(.explain, about("standing") + about("build")) }
            let battles = ["matchups", "matchups.better", "matchups.worse"]
            return known(.compare(pair.0, pair.1), topic == .matchups ? battles + [pairID] : [pairID] + (self["matchups"] != nil ? battles : ["\(pair.0).standing", "\(pair.1).standing"]))
        case .targets:
            return known(.explain, named.count == 1 ? about("targets") + all.map(\.id).filter { $0.hasPrefix("\(first).target.") } : about("targets"))
        case .wins:
            if named.isEmpty, question.lowercased().contains("shield"), self["shields"] != nil { return known(.explain, ["shields"] + about("standing")) }
            return known(.explain, named.count == 1 || copies.count == 1 ? about("standing") + BuildPreset.allCases.map { "\(first).wins.\($0.rawValue)" } : about("standing"))
        case .build:
            return isChoice && Set(topics).contains(.order) ? choice(first, pairID) : known(.explain, about("build"))
        case .level:
            return isChoice && Set(topics).contains(.order) ? choice(first, pairID) : known(.explain, about("level"))
        case .order:
            if let copy = named.first { return known(.explain, ["\(copy).build", "\(copy).standing", "order", "\(copy).targets", "\(copy).level"]) }
            return choice(first, pairID)
        }
    }

    private func choice(_ first: String, _ pair: String) -> AskSelection {
        known(best.isEmpty ? .explain : .recommend(first), ["headline", "\(first).level", "\(first).build", "\(first).standing", pair])
    }

    private func known(_ framing: AskSelection.Framing, _ ids: [String]) -> AskSelection {
        let ids = ids.filter { self[$0] != nil }.prefix(AskAnswer.maxFacts)
        return ids.isEmpty ? AskSelection(.cannotAnswer, []) : AskSelection(framing, Array(ids))
    }

    /// Questions that these facts answer, four to six where there are as many.
    public var suggestions: [String] {
        let hasMany = self["order"] != nil
        var questions: [String?] = [
            hasMany ? "Which one should I power up first?" : best.isEmpty ? nil : self["\(best[0]).build"] != nil ? "Is my copy in a build?" : "How does my copy rank?",
            self["least"] != nil ? "Which should I power up first if I'm short on stardust?" : best.first.flatMap { self["\($0).cost"] } != nil ? "What does it cost to power up?" : nil,
            pair.flatMap { self["pair.\($0)>\($1)"] != nil ? "Why is \($0) ahead of \($1)?" : nil },
            self["matchups.better"] ?? self["matchups.worse"] != nil ? pair.map { "What changes with \($0) instead of \($1)?" } : nil,
            all.contains { $0.category == .buddy } ? "Is any of these worth a best buddy?" : nil,
            all.contains { $0.category == .targets } ? "Which targets do they meet?" : nil,
        ]
        if questions.count(where: { $0 != nil }) < 4 {
            questions += [all.contains { $0.id.hasSuffix(".standing") } ? "How do they rank?" : nil, "What level do they go to?"]
        }
        if let pair, best.contains(pair.1) { questions[2] = "Is there anything between \(pair.0) and \(pair.1)?" }
        return Array(questions.compactMap(\.self).prefix(6))
    }
}
