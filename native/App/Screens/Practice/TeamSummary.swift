import BattleCore
import BattleUI
import SwiftUI

/// How the round went, what was missed, and the next one.
struct TeamSummary: View {
    let round: Round
    let league: League
    let next: () -> Void
    let rematch: () -> Void
    @State private var open: Int?
    /// The colors have run in.
    @State private var isShown = !hasMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLarge: Bool { type.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            if isLarge {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        result.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.xl).background { colors.padding(.top, -400) }  // also when it is pulled down
                        missed.padding(.horizontal, Spacing.l)
                        note
                    }
                }
            } else {
                result.padding(.horizontal, Spacing.l).padding(.bottom, Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: round.missed.isEmpty ? .infinity : nil)
                    .background { colors.ignoresSafeArea() }
                if !round.missed.isEmpty {
                    ScrollView { missed.padding(Spacing.l) }.scrollBounceBehavior(.basedOnSize)
                }
                note.padding(.top, round.missed.isEmpty ? Spacing.l : Spacing.s)
            }
            buttons.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        }
        .background { Color.arena.ignoresSafeArea() }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) { isShown = true } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz.summary")
    }

    /// The league's, or after a flawless round those of all three opponents.
    private var colors: some View {
        ZStack {
            Rectangle().fill(LinearGradient.hero(league))
            if round.isFlawless {
                GeometryReader { geometry in
                    ForEach(round.team.indices, id: \.self) { index in
                        Band(index: index, count: round.team.count, slope: 0.18).fill(round.team[index].types[0].fill)
                            .offset(y: isShown ? 0 : (index.isMultiple(of: 2) ? 1 : -1) * geometry.size.height * 1.3)
                    }
                    LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.16)], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .clipShape(.rect(bottomLeadingRadius: Radius.stage, bottomTrailingRadius: Radius.stage, style: .continuous))
        .accessibilityHidden(true)
    }

    private var result: some View {
        VStack(spacing: Spacing.l) {
            HStack {
                Button("Done") { dismiss() }
                    .typeRole(.rowName)
                    .padding(.horizontal, Spacing.l).frame(minHeight: 36)
                    .background(.black.opacity(0.24), in: .capsule)
                    .frame(minHeight: minimumTouchSize).contentShape(.rect)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("close")
                Spacer()
                Text("\(league.label) League").typeRole(.number).opacity(0.85)
            }
            if round.missed.isEmpty && !isLarge { Spacer(minLength: 0) }
            VStack(spacing: Spacing.xs) {
                if round.isFlawless { Text("Flawless").font(.system(size: isLarge ? 44 : 60, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6) }
                if isLarge {
                    Text(round.scoreText).typeRole(.section)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        CountUp(round.right) { "\($0)" }.font(.system(size: round.isFlawless ? 44 : 92, weight: .black, design: .rounded))
                        Text("of \(round.answered)").font(.system(size: round.isFlawless ? 28 : 36, weight: .heavy, design: .rounded)).opacity(0.9)
                    }
                    .monospacedDigit()
                    if round.isComplete { Text("right the first time").typeRole(.rowName) }
                }
                if let stopped = round.stoppedText { Text(stopped).typeRole(.rowName) }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([round.isFlawless ? "Flawless." : nil, round.scoreText + ".", round.stoppedText].compactMap(\.self).joined(separator: " "))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("quiz.summary.score")
            if !isLarge { Ticks(round: round, isOver: true, size: 20).padding(.bottom, Spacing.s) }
            if round.missed.isEmpty && !isLarge { Spacer(minLength: 0) }
            TeamTiles(team: round.team, size: round.missed.isEmpty ? 64 : 52)
            if round.missed.isEmpty && !isLarge { Spacer(minLength: 0) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var missed: some View {
        if !round.missed.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Missed").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                ForEach(Array(round.missed.enumerated()), id: \.offset) { index, slot in row(index, slot) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ index: Int, _ slot: Round.Slot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.open) { open = open == index ? nil : index }
            } label: {
                HStack(spacing: Spacing.m) {
                    if !isLarge { TypeTile(slot.question.opponent.types, size: 36) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(slot.question.fact).typeRole(.rowName).foregroundStyle(.ink)
                        Text(slot.answerText + (slot.outcome == .recovered ? " Right when it came back." : "")).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.quietMark)
                        .rotationEffect(.degrees(open == index ? 180 : 0)).accessibilityHidden(true)
                }
                .frame(minHeight: minimumTouchSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(open == index ? "Open" : "Closed")
            .accessibilityIdentifier("quiz.missed.\(index)")
            if open == index {
                picture(slot).foregroundStyle(.white).padding(Spacing.m)
                    .background(LinearGradient.hero(slot.question.opponent.types), in: .rect(cornerRadius: Radius.tile, style: .continuous))
                ForEach(slot.question.verdict(on: slot.answer).details, id: \.self) { Text($0).typeRole(.detail).foregroundStyle(.ink) }
            }
        }
        .card(padding: Spacing.m)
    }

    @ViewBuilder private func picture(_ slot: Round.Slot) -> some View {
        switch slot.question {
        case .read(let read): ReadPicture(question: read, isRevealed: true).frame(height: 96)
        case .count(let count):
            let said = if case .count(let count) = slot.answer { count } else { count.charge.moves }
            Rail(.counted(count.charge, said), name: isLarge ? nil : count.opponent.fast.name, costName: count.charged.name)
        case .call(let call):
            let said = if case .call(let count) = slot.answer { count } else { call.charge.moves }
            Rail(.called(call.charge, said), name: isLarge ? nil : call.opponent.fast.name, costName: call.charged.name)
        }
    }

    private var note: some View {
        Text("Rounds against a team are not saved yet.").typeRole(.note).foregroundStyle(.inkSoft).frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    private var buttons: some View {
        VStack(spacing: Spacing.s) {
            Button("Next team", action: next).buttonStyle(.solid).accessibilityIdentifier("quiz.again")
            Button(action: rematch) { Text("Rematch").frame(maxWidth: .infinity) }.buttonStyle(.outlined)
                .accessibilityHint("The same three, new questions")
                .accessibilityIdentifier("quiz.rematch")
        }
    }
}
