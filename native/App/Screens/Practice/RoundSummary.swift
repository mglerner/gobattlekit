import BattleCore
import BattleUI
import SwiftUI

/// How the round went, what it adds to the wall, what was missed, and the next one.
///
/// The score stands on a calm ground. Under it the three bands of the hub come back, each with the marks of its questions. After a flawless
/// round they fill all of it, with the largest moment of the app: the three colors run in one after the other, light passes over them once, and then it is still.
struct RoundSummary: View {
    let round: Round
    let league: League
    let report: RoundReport
    /// If the round was not saved.
    let saveProblem: String?
    let next: () -> Void
    let rematch: () -> Void
    /// Which missed question is open, or in a drill which of all.
    @State private var open: Int?
    /// The marks and the word are there.
    @State private var isShown = !hasMotion
    /// How far the colors of a flawless round have run in, all of them together.
    @State private var flood = 0.0
    @State private var isCalm = !hasMotion
    @State private var isSwept = false
    /// The tiles show what they are after the round.
    @State private var hasLanded = !hasMotion
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLarge: Bool { type.isAccessibilitySize }
    private var isDrill: Bool { round.team.isEmpty }
    private var slope: Double { round.isFlawless ? 0.1 : 0.2 }
    /// Of the bands under the score.
    private static let bandHeight: CGFloat = 168

    var body: some View {
        VStack(spacing: 0) {
            if isLarge { largeText } else { places }
            if let saveProblem {
                Label(saveProblem, systemImage: "exclamationmark.triangle.fill").typeRole(.note).foregroundStyle(.ink).padding(.horizontal, Spacing.l).padding(.top, Spacing.s)
                    .accessibilityIdentifier("quiz.summary.unsaved")
            }
            buttons.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        }
        .background { Color.arena.ignoresSafeArea() }
        .onAppear { if isDrill { open = round.slots.firstIndex(where: \.isMissed) } }
        .task { await play() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz.summary")
    }

    /// The colors, then the tiles.
    private func play() async {
        #if DEBUG
        if let held = Harness.share("-finishAt") { return (flood, isShown, isCalm) = (held, true, false) }
        #endif
        guard !hasLanded else { return }
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: 0.25)) { (isShown, isCalm, hasLanded) = (true, true, true) }
            return
        }
        if round.isFlawless {
            withAnimation(.easeOut(duration: 1.15)) { flood = 1 }
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation(.spring(duration: 0.32, bounce: 0.35)) { isShown = true }
            try? await Task.sleep(for: .seconds(0.5))
            isSwept = true
            withAnimation(.easeInOut(duration: 0.4)) { isCalm = true }
            try? await Task.sleep(for: .seconds(1.25))
            isSwept = false
        } else {
            withAnimation(.spring(duration: 0.35, bounce: 0.4)) { isShown = true }
            try? await Task.sleep(for: .seconds(0.9))
        }
        withAnimation(.spring(duration: 0.45, bounce: 0.25)) { hasLanded = true }
    }

    private var places: some View {
        VStack(spacing: 0) {
            result.frame(maxWidth: .infinity, maxHeight: isDrill ? open == nil ? .infinity : 200 : round.missed.isEmpty ? .infinity : 312)
                .background { colors.ignoresSafeArea() }
            if hasNotice { notice.padding(.top, Spacing.m) }
            VStack(spacing: Spacing.m) {
                records
                gained
                if isDrill { chips }
            }
            .padding(.horizontal, Spacing.l).padding(.top, Spacing.m)
            if isDrill ? open != nil : !round.missed.isEmpty {
                ScrollView {
                    Group { if isDrill { openQuestion } else { missed } }.padding(.horizontal, Spacing.l).padding(.top, Spacing.m).padding(.bottom, FadesOut.height)
                }
                .fadesOut()
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var largeText: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    done
                    score
                    if !isDrill {
                        ForEach(round.team.indices, id: \.self) { index in
                            HStack(alignment: .firstTextBaseline) {
                                Text(round.team[index].name).typeRole(.rowName)
                                Spacer(minLength: Spacing.s)
                                if let score = round.score(against: index) { Text("\(score.right) of \(score.answered)").typeRole(.rowName).fixedSize() }
                            }
                            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(Spacing.l).frame(maxWidth: .infinity, alignment: .leading)
                .background { round.kind.gradient(league).padding(.top, -400) }  // also when it is pulled down
                Group {
                    notice
                    records
                    gained
                    missed
                    if !isDrill {
                        rematchButton
                        rematchNote
                    }
                }
                .padding(.horizontal, Spacing.l)
            }
            .padding(.bottom, FadesOut.height)
        }
        .fadesOut()
    }

    /// A file that waits until this screen is closed.
    private var hasNotice: Bool { model.router.top == .quiz && model.intake.notice != nil }
    @ViewBuilder private var notice: some View { if hasNotice { NoticeStrip(layer: .quiz, next: "Tap Done to open the import.").padding(.horizontal, isLarge ? 0 : Spacing.l) } }

    // MARK: The result

    private var colors: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(round.kind.gradient(league))
            if !isDrill { team.frame(maxHeight: round.isFlawless ? .infinity : Self.bandHeight) }
            if round.isFlawless, !isCalm {
                ZStack {
                    let types = isDrill ? [Round.Drill.floodType(round.kind)] : round.team.map { $0.types[0] }
                    ForEach(types.indices, id: \.self) { index in
                        BandFlood(type: types[index], index: index, count: types.count, slope: isDrill ? 0 : slope, share: flood)
                    }
                    if !isDrill { opponents }
                }
                .transition(.opacity)
            }
        }
        .clipShape(.rect(bottomLeadingRadius: Radius.stage, bottomTrailingRadius: Radius.stage, style: .continuous))
        .sheen(strength: 0.4, isOn: isSwept)
        .accessibilityHidden(true)
    }

    private var done: some View {
        HStack {
            Button("Done") { dismiss() }
                .typeRole(.rowName)
                .padding(.horizontal, Spacing.l).frame(minHeight: 36)
                .background(.black.opacity(0.32), in: .capsule)
                .frame(minHeight: minimumTouchSize).contentShape(.rect)
                .buttonStyle(.plain)
                .accessibilityIdentifier("close")
            Spacer()
            if case .drill(let drill) = round.kind { Label(drill.title, systemImage: drill.symbol).typeRole(.rowName).lineLimit(1).minimumScaleFactor(0.6) }
        }
    }

    private var result: some View {
        VStack(spacing: 0) {
            done.padding(.horizontal, Spacing.l)
            Spacer(minLength: 0)
            score
            Spacer(minLength: 0)
            // The bands are in the background, up to the round corners. In the tall ones, only the names stand at the bottom.
            if !isDrill { Color.clear.frame(height: Self.bandHeight + 10) }
        }
        .foregroundStyle(.white)
    }

    private var team: some View {
        ZStack {
            TeamBands(team: round.team, slope: slope, cornerSize: 22, perfect: round.isFlawless ? nil : round.team.indices.map { index in round.score(against: index).map { $0.right == round.slots.count { $0.opponent == index } } ?? false })
            opponents
        }
    }

    /// In each band its Pokemon, and how the round went against it: a mark for each question, and the numbers.
    private var opponents: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                InBands(slope: slope, y: 1 - 133 / height) {
                    ForEach(round.team) { one in
                        let type = one.types.first ?? .normal
                        Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 40, height: 34).scaleEffect(type.symbolScale)
                    }
                }
                TeamNames(team: round.team, slope: slope, y: 1 - 92 / height)
                InBands(slope: slope, y: 1 - 60 / height) {
                    ForEach(round.team.indices, id: \.self) { index in
                        HStack(spacing: 4) {
                            ForEach(round.slots.indices.filter { round.slots[$0].opponent == index }, id: \.self) { slot in
                                OutcomeMark(outcome: round.slots[slot].outcome, size: 14)
                                    .scaleEffect(isShown || reduceMotion ? 1 : 0.2).opacity(isShown ? 1 : 0)
                                    .animation(hasMotion && !reduceMotion ? .spring(duration: 0.3, bounce: 0.45).delay(0.05 * Double(slot)) : nil, value: isShown)
                            }
                        }
                        .fixedSize()
                    }
                }
                InBands(slope: slope, y: 1 - 32 / height) {
                    ForEach(round.team.indices, id: \.self) { index in
                        Text(round.score(against: index).map { "\($0.right) of \($0.answered)" } ?? " ").typeRole(.figure).lineLimit(1).fixedSize()
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
        .accessibilityHidden(true)
    }

    private var score: some View {
        VStack(alignment: isLarge ? .leading : .center, spacing: Spacing.xs) {
            if round.isFlawless {
                Text("Flawless").font(.system(size: isLarge ? 44 : 78, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    .scaleEffect(isShown ? 1 : 1.14).opacity(isShown ? 1 : 0)
            }
            if isLarge {
                Text(round.scoreText).typeRole(.section)
            } else if !round.isFlawless {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    CountUp(round.right) { "\($0)" }.font(.system(size: 88, weight: .black, design: .rounded))
                    Text("of \(round.answered)").font(.system(size: 36, weight: .heavy, design: .rounded)).opacity(0.92)
                }
                .monospacedDigit().lineLimit(1).fixedSize().frame(height: 74)
                if round.isComplete { Text("right the first time").typeRole(.rowName) }
            }
            if let stopped = round.stoppedText { Text(stopped).typeRole(.rowName) }
        }
        .multilineTextAlignment(isLarge ? .leading : .center)
        .shadow(color: .black.opacity(isLarge ? 0 : 0.3), radius: 8, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([round.isFlawless ? "Flawless." : nil, round.scoreText + ".", round.stoppedText].compactMap(\.self).joined(separator: " "))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("quiz.summary.score")
    }

    // MARK: What it adds

    @ViewBuilder private var records: some View {
        if !report.records.isEmpty {
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(FlowRow(spacing: Spacing.s))
            layout {
                ForEach(report.records, id: \.self) { record in
                    Label(record, systemImage: "trophy.fill").typeRole(.chip).foregroundStyle(.onGold)
                        .padding(.horizontal, 12).padding(.vertical, 7).background(.gold, in: .rect(cornerRadius: 16, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("quiz.summary.records")
        }
    }

    /// The words, and beside them the tiles of the three, which light up.
    @ViewBuilder private var gained: some View {
        if let text = report.wallText {
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(spacing: Spacing.m))
            VStack(alignment: .leading, spacing: Spacing.s) {
                layout {
                    Text(text).typeRole(.rowName).foregroundStyle(.ink).lineLimit(isLarge ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("quiz.summary.wall")
                    if !isDrill {
                        HStack(spacing: Spacing.s) {
                            ForEach(Array(round.team.enumerated()), id: \.offset) { index, one in
                                if let before = report.before.tiles.first(where: { $0.id == one.id }), let after = report.after.tiles.first(where: { $0.id == one.id }) {
                                    let changes = before.standing != after.standing
                                    ZStack {
                                        WallTile(one.types, before.standing, size: 46).opacity(hasLanded ? 0 : 1)
                                        WallTile(one.types, after.standing, size: 46).opacity(hasLanded ? 1 : 0)
                                    }
                                    .rotation3DEffect(.degrees(hasLanded && changes && hasMotion && !reduceMotion ? 360 : 0), axis: (x: 0, y: 1, z: 0))
                                    .animation(hasMotion && !reduceMotion ? .spring(duration: 0.5, bounce: 0.2).delay(0.1 * Double(index)) : nil, value: hasLanded)
                                }
                            }
                        }
                        .accessibilityHidden(true)
                    }
                }
                if let detail = report.wallDetail { Text(detail).typeRole(.note).foregroundStyle(.inkSoft).fixedSize(horizontal: false, vertical: true) }
            }
            .card(padding: Spacing.m)
        }
    }

    // MARK: What was missed

    private var missed: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if !round.missed.isEmpty {
                Text("Missed").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                ForEach(Array(round.missed.enumerated()), id: \.offset) { index, slot in row(index, slot) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ index: Int, _ slot: Round.Slot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.open) { open = open == index ? nil : index }
            } label: {
                HStack(spacing: Spacing.m) {
                    if !isLarge { VerdictMark(.missed, size: 26) }
                    missText(slot)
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
            if open == index { explanation(slot) }
        }
        .card(padding: Spacing.m)
    }

    private func missText(_ slot: Round.Slot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(slot.question.fact).typeRole(.rowName).foregroundStyle(.ink)
            if let detail = slot.missDetail { Text(detail).typeRole(.detail).foregroundStyle(.inkSoft) }
            if slot.outcome == .recovered { Label(Round.Slot.recoveredText, systemImage: "checkmark").typeRole(.detail).labelStyle(.titleAndIcon).foregroundStyle(.gain) }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private func explanation(_ slot: Round.Slot) -> some View {
        let look = StageLook(slot.question)
        picture(slot).foregroundStyle(.white).padding(Spacing.m)
            .background {
                ZStack {
                    Rectangle().fill(look.gradient)
                    // Between the two lanes.
                    TheirHalf(look: look, split: Spacing.m + (isLarge ? 0 : 20) + laneHeight + 3)
                }
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
            }
        // After a right answer there is nothing to correct, but the reason is worth a look.
        VStack(alignment: .leading, spacing: 2) { ForEach(slot.question.verdict(on: slot.outcome == .right ? nil : slot.answer).details, id: \.self) { Text($0).typeRole(.detail).foregroundStyle(.ink) } }
    }

    private var laneHeight: CGFloat { isLarge ? 32 : 52 }

    @ViewBuilder private func picture(_ slot: Round.Slot) -> some View {
        let given: Int? = switch slot.answer { case .count(let count), .call(let count): count; default: nil }
        switch slot.question {
        case .read(let read): ReadPicture(question: read, isRevealed: true, isSmall: true).frame(height: 104)
        case .count(let count): Rail(.counted(count.charge, given ?? count.charge.moves), name: count.opponent.fast.name, costName: count.charged.name, hasWords: !isLarge)
        case .nextThrow(let next): Rail(.counted(next.charge, given ?? next.charge.moves), name: next.opponent.fast.name, costName: next.charged.name, hasWords: !isLarge)
        case .canThrow(let can): Rail(.finished(can.charge, can.count, costs: [can.cheaper, can.dearer]), hasWords: !isLarge)
        case .timing(let timing): Lanes(timing, isRevealed: true, height: laneHeight, hasLabels: !isLarge)
        case .call(let call): Rail(.called(call.charge, given ?? call.charge.moves), name: call.opponent.fast.name, costName: call.charged.name, hasWords: !isLarge)
        }
    }

    // MARK: The end of a drill

    /// Its ten questions, the right ones filled and the missed ones hollow. Each opens under them.
    private var chips: some View {
        // Nearly touching, so that the longest names have room.
        let lines = round.slots.map { $0.chipDetail.count { $0 == "\n" } + 1 }.max() ?? 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
            ForEach(round.slots.indices, id: \.self) { index in
                let slot = round.slots[index]
                Button { withAnimation(reduceMotion ? nil : Motion.open) { open = open == index ? nil : index } } label: { DrillChip(slot: slot, lines: lines, isOpen: open == index) }
                    .buttonStyle(.row)
                    .disabled(slot.outcome == nil)
                    .accessibilityLabel(slot.outcome == nil ? "Not asked" : "\(slot.question.fact.plainSpaces). \(slot.isMissed ? "Missed" : "Right").")
                    .accessibilityAddTraits(open == index ? .isSelected : [])
                    .accessibilityIdentifier("quiz.chip.\(index)")
            }
        }
    }

    @ViewBuilder private var openQuestion: some View {
        if let open, round.slots.indices.contains(open) {
            let slot = round.slots[open]
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    VerdictMark(slot.isMissed ? .missed : .met, size: 26)
                    if slot.isMissed { missText(slot) } else { Text(slot.question.fact).typeRole(.rowName).foregroundStyle(.ink) }
                }
                .accessibilityElement(children: .combine)
                explanation(slot)
            }
            .card(padding: Spacing.m)
            .id(open)
            .transition(.opacity)
        }
    }

    // MARK: Further

    private var rematchNote: some View {
        Text(WallState.rematchNote).typeRole(.note).foregroundStyle(.inkSoft).accessibilityHidden(true)  // the button's hint says it
    }

    private var rematchButton: some View {
        Button(action: rematch) { Text("Rematch").lineLimit(1).frame(maxWidth: isLarge ? .infinity : nil, minHeight: 36) }.buttonStyle(.outlined)
            .accessibilityHint("The same three. Some questions may repeat. \(WallState.rematchNote)")
            .accessibilityIdentifier("quiz.rematch")
    }

    private var buttons: some View {
        VStack(spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                if !isDrill, !isLarge { rematchButton }
                Button(isDrill ? "Next ten" : "Next team", action: next).buttonStyle(.solid).accessibilityIdentifier("quiz.again")
            }
            if !isDrill, !isLarge { rematchNote }
        }
    }
}

/// One of the three colors of a flawless round, running in from the bottom of its band.
private struct BandFlood: View, Animatable {
    let type: PokemonType
    let index, count: Int
    let slope: Double
    /// Of all of them together: one starts after the other.
    var share: Double
    nonisolated var animatableData: Double {
        get { share }
        set { share = newValue }
    }
    @Environment(\.effectForm) private var form

    var body: some View {
        GeometryReader { geometry in
            let own = min(max(share * (1 + 0.22 * Double(count - 1)) - 0.22 * Double(index), 0), 1)
            let origin = CGPoint(x: Band.middle(index, count, slope, geometry.size, y: geometry.size.height).x, y: geometry.size.height - 40)
            Rectangle().fill(.black).flood(type.flood, depth: type.floodDepth, from: origin, progress: own)
                .environment(\.effectForm, isHeld ? .moving : form)
                .mask { Band(index: index, count: count, slope: slope) }
        }
    }

    private var isHeld: Bool {
        #if DEBUG
        Harness.share("-finishAt") != nil
        #else
        false
        #endif
    }
}

/// A question of a drill in little: whose it was, by the colors of its type, and its answer.
private struct DrillChip: View {
    let slot: Round.Slot
    /// Under the answer, at most, in all ten.
    let lines: Int
    let isOpen: Bool

    private var isRead: Bool {
        if case .read = slot.question { true } else { false }
    }

    private var types: PokemonType {
        switch slot.question {
        case .read(let read): read.attack
        case .timing(let timing): timing.yours.type ?? .normal
        default: slot.question.opponent?.types.first ?? .normal
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous), isRight = slot.outcome == .right
        VStack(spacing: 2) {
            if slot.outcome == nil {
                Text("-")
            } else {
                HStack(spacing: 3) {
                    Image(systemName: types.symbol).font(.system(size: (isRead ? 16 : 19) * types.symbolScale, weight: .bold))
                    if isRead { Image(systemName: "arrow.right").font(.system(size: 9, weight: .heavy)) }  // into the types under it
                }
                .frame(height: 22).offset(x: isRead && slot.isMissed ? -5 : 0)  // beside the mark in the corner
                Text(slot.chipText).font(.system(size: isRead ? 17 : 20, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.9)
                Text(slot.chipDetail).font(.system(size: 12, weight: .semibold, design: .rounded)).multilineTextAlignment(.center).lineLimit(lines).allowsTightening(true).minimumScaleFactor(0.9)  // only on the narrowest phones
            }
        }
        .foregroundStyle(isRight ? .white : slot.outcome == nil ? .inkSoft : .ink)
        .padding(.horizontal, 1)
        .frame(maxWidth: .infinity, minHeight: 60 + 15 * CGFloat(lines))
        .background {
            if isRight {
                shape.fill(LinearGradient.band(types))
                if isOpen { shape.strokeBorder(Color.ink, lineWidth: 2.5) }
            } else if slot.outcome != nil {
                shape.fill(.card)
                shape.strokeBorder(isOpen ? Color.ink : .loss, style: StrokeStyle(lineWidth: isOpen ? 2.5 : 2, dash: isOpen ? [] : [5, 4]))
            } else {
                shape.strokeBorder(.hairline, lineWidth: 1)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let outcome = slot.outcome, outcome != .right {
                Image(systemName: outcome == .missed ? "xmark" : "arrow.counterclockwise").font(.system(size: 10, weight: .black))
                    .foregroundStyle(.ink).padding(5)
            }
        }
    }
}

/// Rows of so many tiles, each as wide as it is.
struct WallGrid<Content: View>: View {
    let columns: Int
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) { content }
    }
}

/// One after the other, on as many lines as it takes.
private struct FlowRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? .infinity, height: places(proposal.width ?? .infinity, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (point, view) in zip(places(bounds.width, subviews).points, subviews) { view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified) }
    }

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for size in subviews.map({ $0.sizeThatFits(.unspecified) }) {
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line + spacing, 0) }
            points.append(CGPoint(x: x, y: y))
            (x, line) = (x + size.width + spacing, max(line, size.height))
        }
        return (points, y + line)
    }
}

extension Round.Kind {
    func gradient(_ league: League) -> LinearGradient {
        switch self {
        case .team, .drill(.counts): .hero(league)
        case .drill(.timing): .timing
        case .drill(.types): .typeQuiz
        }
    }
}

extension Round.Drill {
    var symbol: String {
        switch self {
        case .counts: "number"  // not a type's symbol
        case .timing: "metronome.fill"
        case .types: "shield.lefthalf.filled"
        }
    }
    /// The color that a flawless one ends in.
    static func floodType(_ kind: Round.Kind) -> PokemonType {
        switch kind {
        case .team, .drill(.counts): .water
        case .drill(.timing): .poison
        case .drill(.types): .psychic
        }
    }

    /// On a small tile.
    var tint: Color {
        switch self {
        case .counts: PokemonType.water.stageFill
        case .timing: PokemonType.poison.stageFill
        case .types: PokemonType.psychic.stageFill
        }
    }
}
