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

    @Environment(\.dynamicTypeSize) private var type

    private var isBest: Bool { run.reviewCount == nil && (run.score.percent ?? 0) > (before?.best?.percent ?? 0) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                result
                if type.isAccessibilitySize { actions }
                facts
                if !run.missed.isEmpty { missed }
            }
            .padding(Spacing.l)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !type.isAccessibilitySize { actions.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s).background(.bar) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz.summary")
    }

    private var result: some View {
        VStack(spacing: Spacing.m) {
            Ring(Double(run.score.percent ?? 0) / 100, tint: .gold, line: 16) {
                VStack(spacing: 0) {
                    CountUp(run.score.percent ?? 0) { "\($0)%" }.font(.system(size: 46, weight: .heavy, design: .rounded))
                    Text("\(run.score.points) of \(run.score.maxPoints) points").font(.system(size: 14, weight: .semibold, design: .rounded))
                }
            }
            .frame(width: 184, height: 184)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(run.score.percent ?? 0)%, \(run.score.points) of \(run.score.maxPoints) points")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("quiz.summary.score")
            VStack(spacing: Spacing.xs) {
                if isBest, before?.best != nil {
                    Label("New best", systemImage: "trophy.fill").typeRole(.chip).foregroundStyle(.onGold)
                        .padding(.horizontal, Spacing.m).padding(.vertical, 6)
                        .background(.gold, in: .capsule)
                        .accessibilityIdentifier("quiz.summary.best")
                }
                if let cheer = run.score.cheer { Text(cheer).typeRole(.hero) }
                if let comparison { Text(comparison).typeRole(.body) }
                if !isSaved { Text("This round could not be saved, so it will not be in your history.").typeRole(.body) }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        // Behind the ring and the words, and only on the card.
        .background(alignment: .top) {
            if isBest {
                Celebration().frame(width: 184, height: 184)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(heroPadding)
                    .clipShape(.rect(cornerRadius: Radius.card + 6, style: .continuous))
                    .padding(-heroPadding)
            }
        }
        .heroCard(quiz.gradient, symbol: quiz.symbol)
    }

    private var facts: some View {
        VStack(spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Best streak").typeRole(.body).foregroundStyle(.ink)
                Spacer(minLength: Spacing.s)
                StreakBadge(run.score.bestStreak, label: "\(run.score.bestStreak)")
            }
            .accessibilityElement(children: .combine)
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
        .card()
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
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(name).typeRole(.body).foregroundStyle(.ink)
            Spacer(minLength: 0)
            Text(value).typeRole(.figure).foregroundStyle(.ink)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var missed: some View {
        GroupHeader("Missed", count: run.missed.count)
        ForEach(run.missed) { row($0) }
    }

    private func row(_ item: QuizRun<Question>.Finished) -> some View {
        let isOpen = open.contains(item.id)
        return VStack(alignment: .leading, spacing: Spacing.s) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.open) { open.formSymmetricDifference([item.id]) }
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
        .card(padding: Spacing.m)
    }

    private var actions: some View {
        VStack(spacing: Spacing.s) {
            if !run.missed.isEmpty {
                Button(missedItems.count == 1 ? "Practice the one I missed" : "Practice the \(missedItems.count) I missed") { play(missedItems) }
                    .buttonStyle(.solid)
                    .accessibilityIdentifier("quiz.review")
                Button { play([]) } label: { Text(again).frame(maxWidth: .infinity) }
                    .buttonStyle(.outlined).accessibilityIdentifier("quiz.again")
            } else {
                Button(again) { play([]) }.buttonStyle(.solid).accessibilityIdentifier("quiz.again")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var again: String { run.reviewCount == nil ? "Play again" : "Play the full quiz" }

    /// Each once, though a long round may have missed one twice.
    private var missedItems: [PracticeItem] {
        run.missed.map(\.question.item).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// Sparks once, when the ring is full.
private struct Celebration: View {
    @State private var isOn = false

    var body: some View {
        Burst(isOn, isOnHero: true).scaleEffect(1.8).task {
            try? await Task.sleep(for: .milliseconds(550))
            isOn = true
        }
    }
}
