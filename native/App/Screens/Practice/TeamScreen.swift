import BattleCore
import BattleUI
import SwiftUI

/// Loads the questions and plays rounds against teams of three, over the whole screen.
struct TeamCover: View {
    @Environment(AppModel.self) private var model
    @State private var roster: Roster?
    @State private var run: TeamRun?
    @State private var failure: String?
    /// Told to the summary, because the next team depends on what was played.
    @State private var isPlayed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if let run, let roster {
                if run.round.isOver {
                    TeamSummary(round: run.round, league: roster.league, next: { play(roster, model.practice.team(roster)) },
                                rematch: { play(roster, run.round.team, avoiding: Set(run.round.slots.map(\.question.item))) })
                        .transition(.opacity)
                } else {
                    TeamScreen(run: run, roster: roster, end: { end(run) })
                }
            } else if let failure {
                QuizFailure(reason: failure)
            } else {
                Color.canvas.ignoresSafeArea().accessibilityLabel("Opening")
            }
        }
        .animation(hasMotion ? .easeInOut(duration: 0.3) : nil, value: run?.round.isOver)
        .holdsReadiness(while: run == nil && failure == nil)
        .onAppear { if let quizzes = model.practice.quizzes { open(quizzes) } }
        .task {
            guard run == nil else { return }  // a running round keeps its questions
            do { open(try await model.quizzes()) } catch { failure = "The game data could not be read. (\(error))" }
        }
        .onChange(of: run?.round.isOver) {
            guard let run, let roster, run.round.isOver, run.round.answered > 0 else { return }
            model.practice.didPlay(run.round, in: roster.league)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { run?.resume() } else { run?.pause() }
        }
        #if DEBUG
        .task { await steps() }
        #endif
    }

    private func open(_ quizzes: Quizzes) {
        guard run == nil else { return }
        guard let roster = quizzes.teams[model.league] else { return failure = "The rankings of this league have no team to ask about." }
        self.roster = roster
        play(roster, model.practice.team(roster))
    }

    private func play(_ roster: Roster, _ team: [Opponent], avoiding: Set<DrillItem> = []) {
        var seed = UInt64.random(in: 0 ... .max), frozenTurns: Double?
        #if DEBUG
        seed = Harness.quizSeed ?? seed
        frozenTurns = Harness.laneTurn
        #endif
        var random = QuizRandom(SeededGenerator(state: seed))
        guard let round = Round(team, streak: model.practice.streak, avoiding: avoiding, using: &random) else {
            return failure = "This team has no questions."
        }
        run = TeamRun(round, memory: model.practice, frozenTurns: frozenTurns)
    }

    private func end(_ run: TeamRun) {
        if run.round.answered == 0 { dismiss() } else { run.end() }
    }

    #if DEBUG
    /// Plays the `-play` argument, for pictures.
    private func steps() async {
        while run == nil, failure == nil { try? await Task.sleep(for: .milliseconds(30)) }
        for step in Harness.quizSteps {
            try? await Task.sleep(for: .milliseconds(450))  // longer than taps are ignored
            guard let run else { break }
            switch (step, run.question) {
            case ("next", _): run.next()
            case ("end", _): end(run)
            case ("show", _): run.answer(nil)
            case ("move", _): run.addMove()
            case ("ready", _): run.callStill()
            case ("right", .read(let read)): run.answer(.read(read.answer))
            case ("right", .count(let count)): run.answer(.count(count.charge.moves))
            case ("right", .call(let call)), ("flood", .call(let call)): run.answer(.call(after: call.charge.moves))
            case ("early", .call(let call)), ("wrong", .call(let call)): run.answer(.call(after: call.charge.moves - 1))
            case ("late", .call(let call)): run.answer(.call(after: call.charge.moves + 1))
            case ("few", let question): run.answer(question.options.first)
            case ("many", let question): run.answer(question.options.last)
            case ("wrong", let question): run.answer(question.options.last { !question.isRight($0) })
            default: Harness.complain("step \(step) does not fit the question")
            }
        }
        if Harness.quizSteps.last.map({ ["right", "flood"].contains($0) }) == true { try? await Task.sleep(for: .seconds(2)) }  // the flood
        Harness.quizDidPlay()
    }
    #endif
}

/// A question. Everything has its place for the whole round; only what stands there changes. The places are measured on an
/// iPhone 17 Pro, 402 by 874 points.
private struct TeamScreen: View {
    let run: TeamRun
    let roster: Roster
    let end: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var type
    @AccessibilityFocusState private var focus: Part?

    private enum Part { case prompt, verdict }

    private var isLarge: Bool { type.isAccessibilitySize }
    private var opponent: Opponent { run.question.opponent }
    private var live: CallQuestion? { if case .call(let call) = run.question { call } else { nil } }
    private var isStill: Bool {
        #if DEBUG
        if Harness.isSet("-stillCalls") { return true }
        #endif
        return reduceMotion || voiceOver || switchControl
    }
    private var waitsForTap: Bool {
        #if DEBUG
        if !Harness.quizSteps.isEmpty { return true }
        #endif
        return voiceOver || switchControl || isLarge
    }
    private var hasNotice: Bool { model.router.top == .quiz && model.intake.notice != nil }

    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.height / 874
            ZStack(alignment: .top) {
                if isLarge { largeText } else { places(unit) }
                if let live {
                    FloodLayer(question: live, flood: run.flood,
                               origin: CGPoint(x: Spacing.l + (geometry.size.width - 2 * Spacing.l) * RailContent.place(ofCost: live.charge.cost), y: 370 * unit),
                               isStill: isStill)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .background(alignment: .top) {
                // A live question has the whole screen, with the round corners below its edge.
                Stage(opponent: opponent, height: live != nil || isLarge ? geometry.size.height + 2 * Radius.stage : 536 * unit)
            }
            .background(.arena)
        }
        .ignoresSafeArea()
        .onAppear(perform: follow)
        .onChange(of: isStill, follow)
        .onChange(of: waitsForTap, follow)
        .onChange(of: run.isAsking) { focus = run.isAsking ? .prompt : .verdict }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz")
    }

    private func follow() {
        let wasStill = run.isStill
        (run.isStill, run.waitsForTap) = (isStill, waitsForTap)
        if wasStill != isStill {
            run.pause()
            run.resume()
        }
    }

    // MARK: Places

    private func places(_ unit: CGFloat) -> some View {
        let place = Place(unit: unit)
        return ZStack(alignment: .top) {
            place(62, 44) { topBar }.accessibilitySortPriority(1)
            if hasNotice { place(110, 48) { NoticeStrip(layer: .quiz) }.foregroundStyle(.ink).zIndex(2) }
            Group {
                if let live { liveQuestion(live, place) } else { stillQuestion(place) }
            }
            .foregroundStyle(.white)
            .accessibilitySortPriority(5)
            place(live == nil && isRead ? 292 : 326, live == nil && isRead ? 104 : 90, .top) { picture }.foregroundStyle(.white)
            place(live == nil ? 420 : 436, live == nil ? 88 : 322) { verdictTile }.accessibilitySortPriority(4)
            if live == nil { place(543, 40, .center) { receipt } }
            place(live == nil ? 588 : isStill ? 500 : 432, live == nil ? 172 : isStill ? 260 : 330) { answers }.accessibilitySortPriority(3)
            place(772, 56, .center) { bottom }.accessibilitySortPriority(2)
        }
    }

    private var isRead: Bool { if case .read = run.question { true } else { false } }

    private var topBar: some View {
        HStack(spacing: Spacing.m) {
            Button("End", action: end)
                .typeRole(.rowName).foregroundStyle(.white)
                .padding(.horizontal, Spacing.l).frame(minHeight: 36)
                .background(.black.opacity(0.24), in: .capsule)
                .frame(minHeight: minimumTouchSize).contentShape(.rect)
                .buttonStyle(.plain)
                .accessibilityIdentifier("quiz.end")
            Spacer(minLength: 0)
            Ticks(round: run.round)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: run.round.streak > 0 ? "flame.fill" : "flame")
                    .symbolEffect(.bounce, options: .speed(1.4), value: reduceMotion || !hasMotion ? 0 : run.round.streak)
                Text("\(run.round.streak)").contentTransition(.numericText(value: Double(run.round.streak)))
            }
            .typeRole(.number).foregroundStyle(.white).opacity(run.round.streak > 0 ? 1 : 0.6)
            .frame(minWidth: 44, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(run.round.streak) in a row")
            .accessibilityIdentifier("quiz.streak")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // the three stay on one line
        .animation(hasMotion && !reduceMotion ? .snappy(duration: 0.25) : nil, value: run.isAsking)
    }

    private func stillQuestion(_ place: Place) -> some View {
        ZStack(alignment: .top) {
            place(hasNotice ? 160 : 116, 40) {
                Text(opponent.name).typeRole(.stage).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            }
            if !hasNotice {
                place(160, 28) {
                    HStack(spacing: Spacing.s) {
                        ForEach(opponent.types, id: \.self) { TypeChip($0, isOnHero: true) }
                        Spacer(minLength: 0)
                        if run.round.isReturn { AgainChip() } else { Text("\(roster.league.label) League").typeRole(.number).opacity(0.85) }
                    }
                }
            }
            place(204, 78, .topLeading) { words }
            if case .count(let count) = run.question, run.showsFacts { place(284, 34) { FactChips(facts: count.facts) } }
        }
        .id(run.number)
        .transition(.opacity)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(run.question.setting).typeRole(.detail).opacity(0.9)
            Text(run.question.prompt).typeRole(.section)
        }
        .lineLimit(2).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenQuestion)
        .accessibilityFocused($focus, equals: .prompt)
        .accessibilityIdentifier("quiz.prompt")
    }

    private var spokenQuestion: String {
        var parts = [run.question.setting, run.question.prompt]
        if run.round.isReturn { parts.insert("Again.", at: 0) }
        if case .count(let count) = run.question, run.showsFacts { parts += count.facts.map { $0 + "." } }
        return parts.joined(separator: " ")
    }

    private func liveQuestion(_ live: CallQuestion, _ place: Place) -> some View {
        place(hasNotice ? 160 : 128, hasNotice ? 140 : 172) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(run.question.setting).typeRole(.figure).opacity(0.9)
                Text(run.question.prompt).typeRole(.stage)
            }
            .lineLimit(3).minimumScaleFactor(0.7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenQuestion)
            .accessibilityFocused($focus, equals: .prompt)
            .accessibilityIdentifier("quiz.prompt")
        }
        .id(run.number)
        .transition(.opacity)
    }

    // MARK: What stands there

    @ViewBuilder private var picture: some View {
        let isAnimated = hasMotion
        switch run.question {
        case .read(let read):
            ReadPicture(question: read, isRevealed: !run.isAsking).id(run.number)
                .animation(isAnimated && !reduceMotion ? .spring(duration: 0.28, bounce: 0.35) : nil, value: run.isAsking)
        case .count(let count):
            let name = isLarge ? nil : count.opponent.fast.name
            if run.isAsking {
                Rail(.empty(count.charge), name: name)
            } else {
                Rail(.counted(count.charge, counted(count)), name: name, costName: count.charged.name, isAnimated: isAnimated)
            }
        case .call(let call):
            let name = isLarge ? nil : call.opponent.fast.name
            if run.isAsking {
                TimelineView(.animation(paused: isStill || run.frozenTurns != nil)) { time in
                    Rail(.live(call.charge, run.moves(at: time.date), isNumbered: isStill), name: name)
                }
            } else if run.flood == .full || run.flood == .drained {
                Rail(.leftOver(call.charge), name: name, note: call.leftOverText)
            } else {
                Rail(.called(call.charge, called(call)), name: name, costName: call.charged.name, dropsLine: isAnimated)
            }
        }
    }

    /// Without an answer, what it takes.
    private func counted(_ question: CountQuestion) -> Int { if case .count(let count) = run.answer { count } else { question.charge.moves } }
    private func called(_ call: CallQuestion) -> Int { if case .call(let count) = run.answer { count } else { call.charge.moves } }

    @ViewBuilder private var verdictTile: some View {
        if let verdict = run.verdict, !(live != nil && run.round.isRight == true && run.flood != .drained) {
            VerdictTile(verdict: verdict, isRight: run.round.isRight == true, isTall: live != nil && !isLarge)
                .accessibilityFocused($focus, equals: .verdict)
                .transition(reduceMotion || !hasMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
        }
    }

    /// The fact of the question before, or on the first screen where the questions come from.
    @ViewBuilder private var receipt: some View {
        if let receipt = run.receipt {
            HStack(spacing: 6) {
                Image(systemName: "arrow.turn.down.right").imageScale(.small)
                Text(receipt).lineLimit(1).minimumScaleFactor(0.7)
            }
            .typeRole(.number).foregroundStyle(.inkSoft)
            .id(receipt).transition(.opacity)
            .accessibilityHidden(true)  // it was read out with the answer
        } else if run.round.current == 0 {
            Text(roster.sourceText).typeRole(.note).foregroundStyle(.inkSoft).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                .accessibilityIdentifier("quiz.source")
        }
    }

    @ViewBuilder private var answers: some View {
        switch run.question {
        case .read: HStack(spacing: Spacing.s) { tiles { answer in readLabel(answer) } }
        case .count:
            Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
                GridRow { tiles(0..<3) { Text($0.text).typeRole(.answer).contentTransition(.numericText()) } }
                GridRow { tiles(3..<6) { Text($0.text).typeRole(.answer).contentTransition(.numericText()) } }
            }
        case .call:
            if isStill { stillPad } else { LivePad(isOpen: run.isAsking) { run.call(at: $0) } .foregroundStyle(.white).padding(.top, 4) }
        }
    }

    private func readLabel(_ answer: DrillAnswer) -> some View {
        let symbol = switch answer {
        case .read(.resisted): "chevron.down.2"
        case .read(.superEffective): "chevron.up.2"
        default: "equal"
        }
        return VStack(spacing: Spacing.m) {
            Image(systemName: symbol).font(.system(size: 34, weight: .heavy)).frame(height: 44)
            Text(answer.text).typeRole(.rowName).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).frame(height: 46, alignment: .top)
        }
        .padding(.horizontal, 6).padding(.top, Spacing.s)
    }

    private func tiles(_ places: Range<Int>? = nil, @ViewBuilder label: @escaping (DrillAnswer) -> some View) -> some View {
        let options = run.question.options
        return ForEach(places ?? options.indices, id: \.self) { index in
            DrillTile(kind: kind(options[index])) { run.answer(options[index]) } label: { label(options[index]) }
                .accessibilityLabel(options[index].text)
                .accessibilityIdentifier("quiz.answer.\(index)")
        }
    }

    private func kind(_ option: DrillAnswer) -> TileKind {
        if run.isAsking { return .open }
        return run.question.isRight(option) ? .right : option == run.answer ? .wrong : .unused
    }

    /// Without motion: the player adds the fast moves.
    private var stillPad: some View {
        VStack(spacing: Spacing.s) {
            DrillTile(kind: .open, isOnStage: true) {
                withAnimation(hasMotion && !reduceMotion ? .spring(duration: 0.2, bounce: 0.3) : nil) { run.addMove() }
                if run.isAsking { AccessibilityNotification.Announcement("\(run.stillMoves)").post() }
            } label: {
                Label("Next move", systemImage: "plus").typeRole(.section)
            }
            .accessibilityIdentifier("quiz.move")
            DrillTile(kind: .open, isOnStage: true) { run.callStill() } label: {
                Label("It's ready", systemImage: "bolt.fill").typeRole(.section)
            }
            .accessibilityIdentifier("quiz.ready")
        }
        .opacity(run.isAsking ? 1 : 0)
        .disabled(!run.isAsking)
        .accessibilityHidden(!run.isAsking)
    }

    /// "Show me" while asking, the one solid button after a miss, and nothing while the next question comes by itself.
    @ViewBuilder private var bottom: some View {
        if run.isAsking {
            Button("Show me") { run.answer(nil) }.typeRole(.rowName).foregroundStyle(live != nil || isLarge ? .white : .brand)
                .frame(minWidth: 120, minHeight: minimumTouchSize).contentShape(.rect)
                .buttonStyle(.row)
                .accessibilityIdentifier("quiz.show")
        } else if !run.isMovingOn {
            Button(run.round.isRight == true ? "Next" : "Got it") { run.next() }
                .buttonStyle(SolidButtonStyle(isOnHero: live != nil || isLarge))
                .accessibilityIdentifier("quiz.next")
        }
    }

    // MARK: Accessibility text sizes

    /// The answers stay at the bottom; the question scrolls above them.
    private var largeText: some View {
        VStack(spacing: Spacing.s) {
            topBar
            if hasNotice { NoticeStrip(layer: .quiz).foregroundStyle(.ink) }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text(opponent.name).typeRole(.stage)
                            Text(([run.round.isReturn ? "Again." : nil, run.question.setting, run.question.prompt] as [String?]).compactMap(\.self).joined(separator: " ")).typeRole(.rowName)
                            if case .count(let count) = run.question, run.showsFacts { ForEach(count.facts, id: \.self) { Text($0).typeRole(.number) } }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(opponent.name). \(spokenQuestion)")
                        .accessibilityFocused($focus, equals: .prompt)
                        .accessibilityIdentifier("quiz.prompt")
                        .id(Part.prompt)
                        if !isRead { picture }
                        verdictTile.id(Part.verdict)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(trigger: run.number)
                .onChange(of: run.isAsking) { scroll.scrollTo(run.isAsking ? Part.prompt : .verdict, anchor: .top) }
            }
            .foregroundStyle(.white)
            if run.isAsking { largeAnswers }
            bottom
        }
        .padding(.horizontal, Spacing.l).padding(.top, 62).padding(.bottom, 34)
    }

    @ViewBuilder private var largeAnswers: some View {
        switch run.question {
        case .read: VStack(spacing: Spacing.s) { tiles { Text($0.text).typeRole(.rowName).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, Spacing.s) }.frame(height: 72) }
        case .count: answers.frame(height: 136)
        case .call: answers.frame(height: isStill ? 176 : 220)
        }
    }
}

/// A question that was missed before.
private struct AgainChip: View {
    var body: some View {
        Label("Again", systemImage: "arrow.counterclockwise").typeRole(.chip).foregroundStyle(.black.opacity(0.8))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.white, in: .capsule)
    }
}

/// Puts something at a height of the screen.
private struct Place {
    /// How long a point is, compared with the phone that the places were measured on.
    let unit: CGFloat

    func callAsFunction(_ y: CGFloat, _ height: CGFloat, _ alignment: Alignment = .leading, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment).frame(height: height * unit)
            .padding(.horizontal, Spacing.l).offset(y: y * unit)
    }
}
