import BattleCore
import Foundation
import FoundationModels

/// Picks the facts that answer a question. It writes no text and decides nothing: `AskAnswer` goes over every pick.
protocol AskModel: Sendable {
    var isAvailable: Bool { get }
    func pick(from facts: AskFacts) async throws -> AskSelection
}

/// Apple's language model on this iPhone. Never the one in Private Cloud Compute, which has a type of its own.
struct SystemAskModel: AskModel {
    private static let instructions = """
        You help a Pokemon GO player with a question about their copies of one Pokemon. Copies are named by three numbers, such as 0/14/6. \
        You get a numbered list of facts. Pick the facts that answer the question by their names, such as f1, the most important first, and at most \(AskAnswer.maxFacts). \
        Do not calculate, and do not judge which copy is better: the facts say it.
        Framing: "recommend" with one copy if the question asks which to choose, "compare" with two copies if it is about two, \
        "explain" for any other question, "cannotAnswer" if no fact is about what is asked.
        """

    var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    func pick(from facts: AskFacts) async throws -> AskSelection {
        // Short names cost the model less than the ids do.
        let named = facts.pickable.enumerated().map { (name: "f\($0.offset + 1)", fact: $0.element) }
        let list = named.map { "\($0.name). \($0.fact.subject.map { "\($0): " } ?? "")\($0.fact.sentence)" }.joined(separator: "\n")

        // It can only write what is in the lists: guided generation.
        let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "Pick", properties: [
            .init(name: "framing", schema: .init(name: "Framing", anyOf: ["recommend", "compare", "explain", "cannotAnswer"])),
            .init(name: "copies", description: "None, one or two", schema: .init(arrayOf: .init(referenceTo: "Copy"), minimumElements: 0, maximumElements: 2)),
            .init(name: "facts", schema: .init(arrayOf: .init(referenceTo: "Fact"), minimumElements: 0, maximumElements: AskAnswer.maxFacts)),
        ]), dependencies: [
            DynamicGenerationSchema(name: "Copy", anyOf: facts.copies),
            DynamicGenerationSchema(name: "Fact", anyOf: named.map(\.name)),
        ])
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.instructions)
        // The instructions say what the schema does, and there is little room: 4096 tokens for all of it.
        let content = try await session.respond(to: "Facts:\n\(list)\n\nQuestion: \(facts.question)", schema: schema,
                                                options: GenerationOptions(samplingMode: .greedy),
                                                contextOptions: ContextOptions(includeSchemaInPrompt: false)).content

        let copies = try content.value([String].self, forProperty: "copies")
        let ids = try content.value([String].self, forProperty: "facts").compactMap { name in named.first { $0.name == name }?.fact.id }
        let framing: AskSelection.Framing = switch try content.value(String.self, forProperty: "framing") {
        case "recommend" where !copies.isEmpty: .recommend(copies[0])
        case "compare" where copies.count == 2: .compare(copies[0], copies[1])
        case "cannotAnswer": .cannotAnswer
        default: .explain
        }
        return AskSelection(framing, ids)
    }
}

enum AskModels {
    static var current: any AskModel {
        #if DEBUG
        if let name = Harness.value("-askModel") { return StubAskModel(rawValue: name) ?? SystemAskModel() }
        // Pictures must not depend on the Mac that makes them.
        if Harness.value("-fixture") != nil { return StubAskModel.unavailable }
        #endif
        return SystemAskModel()
    }

    static let timeLimit = Duration.seconds(5)

    /// The model's answer, or the one by keywords if it is off, not there, too slow or of no use.
    static func answer(from facts: AskFacts, isModelOn: Bool) async -> AskAnswer {
        let model = current
        if isModelOn, model.isAvailable, let pick = await pick(of: model, from: facts), let answer = AskAnswer(pick, from: facts, by: .model) { return answer }
        return AskAnswer(byKeywordsFrom: facts)
    }

    /// Nil after the time limit, also if the model does not react to being cancelled.
    private static func pick(of model: any AskModel, from facts: AskFacts) async -> AskSelection? {
        let (results, continuation) = AsyncStream.makeStream(of: AskSelection?.self)
        let work = Task { continuation.yield(try? await model.pick(from: facts)) }
        let limit = Task {
            try await Task.sleep(for: timeLimit)
            continuation.yield(nil)
        }
        defer {
            work.cancel()
            limit.cancel()
        }
        for await result in results { return result }
        return nil
    }
}

#if DEBUG
/// `-askModel NAME`: a model that always does the same. `system` is the real one, which a fixture does not use by itself.
enum StubAskModel: String, AskModel {
    /// Recommends the first copy of the app's own order, with its cost.
    case good
    /// Recommends the last one.
    case contradicts
    /// Picks what does not exist.
    case garbage
    /// Never answers within the time limit.
    case slow
    case unavailable

    var isAvailable: Bool { self != .unavailable }

    func pick(from facts: AskFacts) async throws -> AskSelection {
        guard let first = facts.copies.first, let last = facts.copies.last else { return AskSelection(.cannotAnswer, []) }
        switch self {
        case .good: return AskSelection(.recommend(first), ["\(first).cost", "\(first).build", "\(first).standing"])
        case .contradicts: return AskSelection(.recommend(last), ["\(last).cost", "\(last).build"])
        case .garbage, .unavailable: return AskSelection(.recommend("16/16/16"), ["42", "\(first).perfect"])
        case .slow:
            try await Task.sleep(for: .seconds(60))
            return AskSelection(.cannotAnswer, [])
        }
    }
}
#endif
