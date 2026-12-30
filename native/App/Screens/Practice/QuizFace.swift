import BattleCore
import BattleUI
import SwiftUI

/// How a question looks. The words are BattleCore's.
protocol QuizFace: QuizQuestion {
    associatedtype Setting: View
    associatedtype Picture: View

    var prompt: String { get }
    var explanation: String { get }
    /// One line that tells this question from others.
    var subject: String { get }
    /// What to know for the question, under the prompt, on the card in `gradient`: white on it.
    @MainActor @ViewBuilder var setting: Setting { get }
    var gradient: LinearGradient { get }
    var symbol: String { get }
    /// Shown with the explanation.
    @MainActor @ViewBuilder var picture: Picture { get }
    /// The explanation needs the room of the answers that nobody picked.
    static var hidesUnusedAnswers: Bool { get }
    /// Answers in a row.
    func columns(at type: DynamicTypeSize) -> Int
    static func label(_ answer: Answer) -> AnswerLabel
    static func name(_ kind: QuizKind) -> String
}

extension QuizFace {
    static var hidesUnusedAnswers: Bool { false }
}

struct AnswerLabel {
    let text: String
    /// At the far end of a wide tile.
    var note: String?
    let spoken: String
    /// Needs a row of its own.
    var isWide = false
}

extension MoveCountQuestion: QuizFace {
    var subject: String { "\(species.name): \(fast.name), \(charged.name)" + (kind == .firstCharge ? "" : ", first 4") }
    var setting: some View { Text(hint).typeRole(.body) }
    var gradient: LinearGradient { .hero(species.types.isEmpty ? [.normal] : species.types) }
    var symbol: String { (species.types.first ?? .normal).symbol }
    var picture: some View { EmptyView() }

    func columns(at type: DynamicTypeSize) -> Int {
        switch (kind, type.isAccessibilitySize) {
        case (.firstCharge, false): 5
        case (.firstCharge, true): 3
        case (_, let isLarge): isLarge ? 1 : 2
        }
    }

    static func label(_ answer: MoveCountAnswer) -> AnswerLabel {
        AnswerLabel(text: answer.text, spoken: answer.text, isWide: answer == .more)
    }
    static func name(_ kind: QuizKind) -> String { kind == .firstCharge ? "First charged move" : "First four charged moves" }
}

extension TimingQuestion: QuizFace {
    var subject: String { "\(yours.name) (\(yours.turns)) against \(theirs.name) (\(theirs.turns))" }
    var setting: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            side("You use", yours)
            side("They use", theirs)
        }
        .padding(Spacing.m)
        .background(.black.opacity(0.2), in: .rect(cornerRadius: Radius.tile, style: .continuous))
    }
    var gradient: LinearGradient { .timing }
    var symbol: String { "timer" }
    var picture: some View { TimingDiagram(question: self) }
    static var hidesUnusedAnswers: Bool { true }

    func columns(at type: DynamicTypeSize) -> Int { type.isAccessibilitySize ? 1 : 2 }
    static func label(_ answer: ChargeTiming) -> AnswerLabel { AnswerLabel(text: answer.text, spoken: answer.spokenText) }
    static func name(_ kind: QuizKind) -> String { "Move timing" }

    @MainActor private func side(_ who: String, _ move: FastMove) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(who).typeRole(.detail)
                Text(move.name).typeRole(.rowName)
                Spacer()
                turns(move)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(who).typeRole(.detail)
                Text(move.name).typeRole(.rowName)
                turns(move)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @MainActor private func turns(_ move: FastMove) -> some View {
        Text(move.turns == 1 ? "1 turn" : "\(move.turns) turns").typeRole(.number)
    }
}

extension TypeQuestion: QuizFace {
    var subject: String { "\(attacker.name) against \(defender.name)" }
    var setting: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) { types }
            VStack(alignment: .leading, spacing: Spacing.s) { types }
        }
        .accessibilityHidden(true)  // the prompt names both
    }
    var picture: some View { EmptyView() }

    var gradient: LinearGradient { .hero([attacker, defender]) }
    var symbol: String { attacker.symbol }

    @MainActor @ViewBuilder private var types: some View {
        TypeChip(attacker, isOnHero: true)
        Image(systemName: "arrow.right").fontWeight(.bold)
        TypeChip(defender, isOnHero: true)
    }

    func columns(at type: DynamicTypeSize) -> Int { 1 }
    static func label(_ answer: Effectiveness) -> AnswerLabel {
        AnswerLabel(text: answer.text, note: answer.multiplierText, spoken: "\(answer.text), \(answer.multiplier.formatted()) times")
    }
    static func name(_ kind: QuizKind) -> String { "Type effectiveness" }
}

/// Both players' fast moves on one time line, from a moment when they begin together, with the first best
/// moment marked.
struct TimingDiagram: View {
    let question: TimingQuestion
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var height = 18.0

    private var best: Int? {
        if case .pattern(let pattern) = question.correctAnswer { pattern.start * question.yours.turns } else { nil }
    }

    /// Up to the end of the opponent's move that is under way at the best moment.
    private var turns: Int {
        guard let best else { return max(2 * question.yours.turns, 4) }
        let theirs = question.theirs.turns
        return (best + theirs - 1) / theirs * theirs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            rows
            if best != nil { Text("Solid line: when to throw").typeRole(.note).foregroundStyle(.inkSoft) }
        }
        .accessibilityHidden(true)  // the explanation says the same
    }

    private var rows: some View {
        // The names go above and below where they would leave too little width.
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
        return layout {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                name("You")
                if !type.isAccessibilitySize { name("They") }
            }
            VStack(spacing: Spacing.xs) {
                row(question.yours.turns)
                row(question.theirs.turns)
            }
            .padding(.vertical, Spacing.xs)
            .overlay { mark }
            if type.isAccessibilitySize { name("They") }
        }
    }

    private func name(_ text: String) -> some View {
        Text(text).typeRole(.note).foregroundStyle(.inkSoft).frame(minHeight: height)
    }

    @ViewBuilder private var mark: some View {
        if let best {
            GeometryReader { geometry in
                Capsule().fill(.brand).frame(width: 5)
                    .position(x: min(geometry.size.width * Double(best) / Double(turns), geometry.size.width - 2), y: geometry.size.height / 2)
            }
        }
    }

    private func row(_ length: Int) -> some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / Double(turns)
            ForEach(0..<(turns + length - 1) / length, id: \.self) { index in
                // The last one may go on past the edge.
                let start = index * length, end = min(start + length, turns)
                RoundedRectangle(cornerRadius: 4).fill(.well).stroke(.quietMark, lineWidth: 1)
                    .frame(width: unit * Double(end - start) - 3, height: geometry.size.height)
                    .offset(x: unit * Double(start) + 1.5)
            }
        }
        .frame(height: height)
        .clipped()
    }
}
