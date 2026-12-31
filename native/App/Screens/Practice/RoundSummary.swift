import BattleCore
import BattleUI
import SwiftUI

/// How the round went, what it adds to the wall, what was missed, and the next one.
struct RoundSummary: View {
    let round: Round
    let league: League
    let report: RoundReport
    /// Why the round was not saved.
    let saveProblem: String?
    let next: () -> Void
    let rematch: () -> Void
    @State private var open: Int?
    /// The colors have run in.
    @State private var isShown = !hasMotion
    /// How far the three are on their way to their tiles of the wall, 0 to 1.
    @State private var flight = 0.0
    /// The wall shows what it is after the round.
    @State private var hasLanded = !hasMotion
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLarge: Bool { type.isAccessibilitySize }
    private var isRoomy: Bool { round.missed.isEmpty && !isLarge }

    var body: some View {
        VStack(spacing: 0) {
            if isLarge {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        result.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.xl).background { colors.padding(.top, -400) }  // also when it is pulled down
                        notice
                        wall.padding(.horizontal, Spacing.l)
                        missed.padding(.horizontal, Spacing.l)
                        if !round.team.isEmpty { rematchNote.padding(.horizontal, Spacing.l) }
                    }
                }
            } else {
                result.padding(.horizontal, Spacing.l).padding(.bottom, Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: round.missed.isEmpty ? .infinity : nil)
                    .background { colors.ignoresSafeArea() }
                notice.padding(.top, hasNotice ? Spacing.m : 0)
                wall.padding(.horizontal, Spacing.l).padding(.top, Spacing.m)
                if !round.missed.isEmpty {
                    ScrollView { missed.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m) }.scrollBounceBehavior(.basedOnSize)
                }
            }
            if let saveProblem {
                Label(saveProblem, systemImage: "exclamationmark.triangle.fill").typeRole(.note).foregroundStyle(.ink).padding(.horizontal, Spacing.l).padding(.top, Spacing.s)
                    .accessibilityIdentifier("quiz.summary.unsaved")
            }
            buttons.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        }
        .background { Color.arena.ignoresSafeArea() }
        .overlayPreferenceValue(TileAnchors.self) { anchors in GeometryReader { flyers(anchors, $0) } }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) { isShown = true } }
        .task { await land() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz.summary")
    }

    /// A file that waits until this screen is closed.
    private var hasNotice: Bool { model.router.top == .quiz && model.intake.notice != nil }
    @ViewBuilder private var notice: some View { if hasNotice { NoticeStrip(layer: .quiz).padding(.horizontal, Spacing.l) } }

    // MARK: The wall

    /// The three tiles fly into the wall; in large text, and in a drill, their places there only fill.
    private func land() async {
        guard !hasLanded else { return }
        try? await Task.sleep(for: .milliseconds(600))
        if !reduceMotion, !isLarge, !round.team.isEmpty, report.wallText != nil {
            withAnimation(.easeInOut(duration: 0.5)) { flight = 1 }
            try? await Task.sleep(for: .milliseconds(480))
        }
        withAnimation(.easeOut(duration: 0.25)) { hasLanded = true }
    }

    private func flyers(_ anchors: [String: Anchor<CGRect>], _ geometry: GeometryProxy) -> some View {
        ForEach(round.team) { one in
            if flight > 0, !hasLanded, let from = anchors["team.\(one.id)"], let to = anchors["wall.\(one.id)"] {
                let (from, to) = (geometry[from], geometry[to])
                TypeTile(one.types, size: from.width).shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                    .modifier(Flight(progress: flight, from: from, to: to))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// In an arc, first up and then down into its place.
    private struct Flight: GeometryEffect {
        var progress: Double
        let from, to: CGRect
        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            let scale = 1 + (to.width / from.width - 1) * progress
            let x = from.midX + (to.midX - from.midX) * progress, y = from.midY + (to.midY - from.midY) * progress - 60 * sin(.pi * progress)
            return ProjectionTransform(CGAffineTransform(translationX: x - size.width * scale / 2, y: y - size.height * scale / 2).scaledBy(x: scale, y: scale))
        }
    }

    @ViewBuilder private var wall: some View {
        if report.wallText != nil || !report.records.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if !report.records.isEmpty {
                    let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(FlowRow(spacing: Spacing.s))
                    layout {
                        ForEach(report.records, id: \.self) { record in
                            Label(record, systemImage: "trophy.fill").typeRole(.chip).foregroundStyle(.onGold)
                                .padding(.horizontal, 11).padding(.vertical, 6).background(.gold, in: .rect(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("quiz.summary.records")
                }
                if let text = report.wallText {
                    Text(text).typeRole(.rowName).foregroundStyle(.ink)
                        .lineLimit(isLarge ? nil : 1).minimumScaleFactor(0.8).accessibilityIdentifier("quiz.summary.wall")
                    let team = Set(round.team.map(\.id)), wall = hasLanded ? report.after : report.before
                    WallGrid(columns: 20, spacing: 3) {
                        ForEach(wall.tiles) { tile in
                            WallTile(tile.species.types, tile.standing, size: 14).id("\(tile.id) \(tile.standing)")
                                .overlay { if hasLanded, team.contains(tile.id) { RoundedRectangle(cornerRadius: 6.5, style: .continuous).stroke(.ink, lineWidth: 1.5).padding(-1.75) } }
                                .anchorPreference(key: TileAnchors.self, value: .bounds) { team.contains(tile.id) ? ["wall.\(tile.id)": $0] : [:] }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(CardIf(isCard: report.wallText != nil))
        }
    }

    /// The league's, or after a flawless round those of all three opponents.
    private var colors: some View {
        ZStack {
            Rectangle().fill(round.kind.gradient(league))
            if round.isFlawless, !round.team.isEmpty {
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
        VStack(spacing: isRoomy ? Spacing.l : Spacing.m) {
            HStack {
                Button("Done") { dismiss() }
                    .typeRole(.rowName)
                    .padding(.horizontal, Spacing.l).frame(minHeight: 36)
                    .background(.black.opacity(0.24), in: .capsule)
                    .frame(minHeight: minimumTouchSize).contentShape(.rect)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("close")
                Spacer()
                Text(round.kind.name(league)).typeRole(.number).opacity(0.85)
            }
            if isRoomy { Spacer(minLength: 0) }
            VStack(spacing: Spacing.xs) {
                if round.isFlawless { Text("Flawless").font(.system(size: isLarge ? 44 : 60, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6) }
                if isLarge {
                    Text(round.scoreText).typeRole(.section)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        CountUp(round.right) { "\($0)" }.font(.system(size: round.isFlawless ? 40 : isRoomy ? 92 : 68, weight: .black, design: .rounded))
                        Text("of \(round.answered)").font(.system(size: round.isFlawless ? 26 : isRoomy ? 36 : 28, weight: .heavy, design: .rounded)).opacity(0.9)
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
            if isRoomy { Spacer(minLength: 0) }
            if !round.team.isEmpty { TeamTiles(team: round.team, size: isRoomy ? 64 : 46) }
            if isRoomy { Spacer(minLength: 0) }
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
                    if !isLarge {
                        if let types = slot.question.opponent?.types { TypeTile(types, size: 36) } else { Image(systemName: "timer").font(.system(size: 24, weight: .bold)).foregroundStyle(.brand).frame(width: 36) }
                    }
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
                    .background(StageLook(slot.question.opponent).gradient, in: .rect(cornerRadius: Radius.tile, style: .continuous))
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
        case .nextThrow(let next):
            let said = if case .count(let count) = slot.answer { count } else { next.charge.moves }
            Rail(.called(next.charge, said), name: isLarge ? nil : next.opponent.fast.name, costName: next.charged.name)
        case .canThrow(let can):
            Rail(.finished(can.charge, can.count, costs: [can.cheaper.energy, can.dearer.energy]), name: isLarge ? nil : can.opponent.fast.name)
        case .timing(let timing): Lanes(timing, isRevealed: true, hasLabels: !isLarge)
        case .call(let call):
            let said = if case .call(let count) = slot.answer { count } else { call.charge.moves }
            Rail(.called(call.charge, said), name: isLarge ? nil : call.opponent.fast.name, costName: call.charged.name)
        }
    }

    private var rematchNote: some View {
        Text(WallState.rematchNote).typeRole(.note).foregroundStyle(.inkSoft).accessibilityHidden(true)  // the button's hint says it
    }

    private var buttons: some View {
        VStack(spacing: Spacing.s) {
            Button(round.team.isEmpty ? "Next ten" : "Next team", action: next).buttonStyle(.solid).accessibilityIdentifier("quiz.again")
            if !round.team.isEmpty {
                Button(action: rematch) { Text("Rematch").frame(maxWidth: .infinity) }.buttonStyle(.outlined)
                    .accessibilityHint("The same three, new questions. \(WallState.rematchNote)")
                    .accessibilityIdentifier("quiz.rematch")
                if !isLarge { rematchNote }
            }
        }
    }
}

/// The records of a drill stand alone, without a card around them.
private struct CardIf: ViewModifier {
    let isCard: Bool
    func body(content: Content) -> some View { if isCard { content.card(padding: Spacing.m) } else { content } }
}

/// Where the tiles of the team are, over the wall and in it.
struct TileAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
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

    /// At the end of a round.
    func name(_ league: League) -> String {
        switch self {
        case .team: "\(league.label) League"
        case .drill(.timing): Round.Drill.timing.title
        case .drill(let drill): "\(drill.title), \(league.label) League"
        }
    }
}

extension Round.Drill {
    var symbol: String {
        switch self {
        case .counts: "bolt.fill"
        case .timing: "timer"
        case .types: "shield.lefthalf.filled"
        }
    }
}
