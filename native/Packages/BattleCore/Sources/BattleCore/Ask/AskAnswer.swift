/// The answer to a question: the app's own sentences, in the order in which they were picked.
///
/// Whoever picked them, this decides what is shown. It drops what does not exist, never lets a pick go against the
/// order of `BuildRecommendation`, and adds every caveat that a fact needs.
public struct AskAnswer: Hashable, Sendable {
    public enum Picker: Hashable, Sendable {
        case model, keywords

        public var text: String { self == .model ? "Picked by the on-device model" : "Picked by keyword match" }
    }

    public static let maxFacts = 5
    static let cannotAnswer = "The app has worked out nothing that answers this."

    public let question: String
    public let picker: Picker
    /// The answer in one sentence, if there is one.
    public let title: String?
    public let facts: [AskFact]
    /// What the facts take for granted. Always shown with them.
    public let caveats: [AskFact]
    /// The pick went against the app's own order, which is shown instead.
    public let isOverruled: Bool

    /// Who chose what is shown.
    public var pickerText: String {
        isOverruled ? "The on-device model picked another copy. This is the app's own order." : picker.text
    }

    /// Nil if nothing in the selection can be used.
    public init?(_ selection: AskSelection, from known: AskFacts, by picker: Picker) {
        var ids: [String] = []
        for id in selection.facts where !ids.contains(id) && known[id].map({ $0.category != .caveat }) == true && ids.count < Self.maxFacts { ids.append(id) }

        var isOverruled = false, title: String?
        /// Puts facts before the others.
        func lead(_ first: [String]) { ids = first.filter { known[$0] != nil } + ids.filter { !first.contains($0) } }

        switch selection.framing {
        case .cannotAnswer:
            ids = []
            title = Self.cannotAnswer
        case .recommend(let copy) where !known.copies.contains(copy) || ids.isEmpty:
            // About a copy that there is not, or without a reason.
            if ids.isEmpty { return nil }
        case .recommend(let copy):
            isOverruled = !known.best.contains(copy)
            // One headline: the one with the cost says all that the other says.
            let headline = !isOverruled && ids.contains("headline.cost") ? "headline.cost" : "headline"
            ids.removeAll { $0.hasPrefix("headline") }
            // Being first by build says nothing about targets, so that is never left out, whoever picked.
            lead([headline] + (isOverruled ? ["order"] : []) + (isOverruled ? Array(known.best.prefix(2)) : [copy]).map { "\($0).targets" })
        case .compare(let a, let b):
            if ids.isEmpty { return nil }
            if let pair = ["pair.\(a)>\(b)", "pair.\(b)>\(a)"].first(where: { known[$0] != nil }) { lead([pair]) }
        case .explain:
            if ids.isEmpty { return nil }
        }
        // What a copy does better is never told without what it does worse, nor the other way around.
        let sides = ["matchups.better", "matchups.worse"]
        if let index = ids.firstIndex(where: sides.contains), let other = sides.first(where: { !ids.contains($0) && known[$0] != nil }) {
            ids.insert(other, at: index + 1)
        }
        // A question for a choice is never left with facts about just any copy.
        if !ids.isEmpty, AskWords.asksForChoice(known.question), !ids.contains(where: { $0.hasPrefix("headline") }), !ids.contains("order") {
            ids.append(known["order"] != nil ? "order" : "headline")
        }
        // The headline is the answer in one sentence.
        if let first = ids.first, first.hasPrefix("headline") { title = known[first]?.sentence }

        let picked = ids.compactMap { known[$0] }
        facts = title == nil || picked.isEmpty ? picked : Array(picked.dropFirst())
        caveats = (known.always + picked.flatMap(\.caveats)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.compactMap { known[$0] }
        (question, self.picker, self.title, self.isOverruled) = (known.question, picker, title, isOverruled)
    }

    /// By the words of the question.
    public init(byKeywordsFrom known: AskFacts) {
        self = AskAnswer(known.selectionByKeywords, from: known, by: .keywords) ?? AskAnswer(AskSelection(.cannotAnswer, []), from: known, by: .keywords)!
    }

    /// Everything it says, as one text.
    public var text: String {
        ([title] + facts.map { ($0.subject.map { "\($0): " } ?? "") + $0.sentence } + caveats.map(\.sentence)).compactMap(\.self).joined(separator: "\n")
    }
}
