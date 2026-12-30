import BattleCore
import BattleUI
import SwiftUI

/// How the round went, and what to do about it.
struct QuizSummary<Question: QuizFace>: View {
    let run: QuizRun<Question>
    let quiz: PracticeQuiz
    /// The history before this round.
    let before: PracticeHistory.Record?
    let isSaved: Bool
    /// Starts another round, of these items or, if there are none, of the full quiz.
    let play: ([PracticeItem]) -> Void
    @State private var open: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("\(run.score.percent ?? 0)%, \(run.score.points) of \(run.score.maxPoints) points")
                        .typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("quiz.summary.score")
                    if let comparison { Text(comparison).typeRole(.body).foregroundStyle(.inkSoft) }
                    if !isSaved {
                        Text("This round could not be saved, so it will not be in your history.").typeRole(.body).foregroundStyle(.ink)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    fact("Best streak", "\(run.score.bestStreak)")
                    ForEach(kinds, id: \.self) { kind in
                        let asked = run.finished.filter { $0.question.kind == kind }
                        fact(kinds.count > 1 ? "\(Question.name(kind)), first try" : "Right on the first try",
                             "\(asked.count(where: \.isFirstTry)) of \(asked.count)")
                    }
                    if Question.points.count > 1 {
                        fact("Right on a later try", "\(run.missed.count { $0.points != nil })")
                        fact("Not found", "\(run.missed.count { $0.points == nil })")
                    }
                }
                if !run.missed.isEmpty { missed }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz.summary")
    }

    private var kinds: [QuizKind] {
        [.firstCharge, .chargeSequence, .timing, .typeEffectiveness].filter { kind in run.finished.contains { $0.question.kind == kind } }
    }

    private var comparison: String? {
        if run.reviewCount != nil { return "A round of missed questions does not count for your best score." }
        guard let best = before?.best, let percent = run.score.percent else { return nil }
        return percent > best.percent ? "Your best so far. It was \(best.percent)%." : "Your best is \(best.percent)%."
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(name).typeRole(.body).foregroundStyle(.ink)
                Spacer(minLength: 0)
                Text(value).typeRole(.figure).foregroundStyle(.ink)
            }
            .padding(.vertical, Spacing.s)
            .accessibilityElement(children: .combine)
            Divider()
        }
    }

    private var missed: some View {
        PageSection("Missed") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(run.missed) { item in
                    Divider()
                    row(item)
                }
                Divider()
            }
        }
    }

    private func row(_ item: QuizRun<Question>.Finished) -> some View {
        let isOpen = open.contains(item.id)
        return VStack(alignment: .leading, spacing: Spacing.s) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { open.formSymmetricDifference([item.id]) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.question.subject).typeRole(.rowName).foregroundStyle(.ink)
                        Text("Answer: \(Question.label(item.question.correctAnswer).text)").typeRole(.detail).foregroundStyle(.ink)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.quietMark)
                        .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: minimumTouchSize, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .accessibilityIdentifier("quiz.missed.\(item.id)")
            if isOpen {
                Text("You said: " + item.wrongAnswers.map { Question.label($0).text }.joined(separator: "; "))
                    .typeRole(.detail).foregroundStyle(.inkSoft)
                Text(item.question.explanation).typeRole(.body).foregroundStyle(.ink)
                item.question.picture
            }
        }
        .padding(.vertical, Spacing.m)
    }

    private var actions: some View {
        VStack(spacing: Spacing.s) {
            if !run.missed.isEmpty {
                Button(missedItems.count == 1 ? "Practice the one I missed" : "Practice the \(missedItems.count) I missed") { play(missedItems) }
                    .buttonStyle(SolidButtonStyle())
                    .accessibilityIdentifier("quiz.review")
                Button(again) { play([]) }
                    .typeRole(.rowName).frame(minHeight: minimumTouchSize).accessibilityIdentifier("quiz.again")
            } else {
                Button(again) { play([]) }.buttonStyle(SolidButtonStyle()).accessibilityIdentifier("quiz.again")
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity)
        .background(.surface)
        .overlay(alignment: .top) { Divider() }
    }

    private var again: String { run.reviewCount == nil ? "Play again" : "Play the full quiz" }

    /// Each once, though a long round may have missed one twice.
    private var missedItems: [PracticeItem] {
        run.missed.map(\.question.item).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
