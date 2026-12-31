import BattleCore
import BattleUI
import SwiftUI

/// Loads the questions and plays rounds, over the whole screen, and saves what was answered.
struct RoundCover: View {
    let kind: Round.Kind
    @Environment(AppModel.self) private var model
    @State private var quizzes: Quizzes?
    @State private var league = League.great
    @State private var run: RoundRun?
    @State private var failure: String?
    /// What the user knows, with every round so far, saved or not.
    @State private var known = UserData()
    /// Of the round that is over.
    @State private var report: RoundReport?
    @State private var saving: Task<Void, Never>?
    /// Rounds that are over and could not be saved.
    @State private var unsaved: [RoundRun] = []
    /// Why the last save did not work.
    @State private var saveProblem: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if let run {
                if run.round.isOver, let report {
                    RoundSummary(round: run.round, league: league, report: report, saveProblem: saveProblem, next: { play() }, rematch: { play(rematch: run.round) })
                        .transition(.opacity)
                } else {
                    RoundScreen(run: run, league: league, end: { end(run) })
                }
            } else if let failure {
                QuizFailure(reason: failure)
            } else {
                Color.canvas.ignoresSafeArea().accessibilityLabel("Opening")
            }
        }
        .animation(hasMotion ? .easeInOut(duration: 0.3) : nil, value: run?.round.isOver)
        .holdsReadiness(while: run == nil && failure == nil)
        .onAppear { if let quizzes = model.quizzesRead { open(quizzes) } }
        .task {
            guard run == nil else { return }  // a running round keeps its questions
            do { open(try await model.quizzes()) } catch { failure = "The game data could not be read. (\(error))" }
        }
        .onChange(of: run?.round.isOver) { if let run, run.round.isOver { finish(run) } }
        .onChange(of: scenePhase) {
            if scenePhase == .active { run?.resume() } else { run?.pause() }
            if scenePhase == .background, let run { saveInBackground(run) }
        }
        #if DEBUG
        .task { await steps() }
        #endif
    }

    private func open(_ quizzes: Quizzes) {
        guard run == nil else { return }
        (self.quizzes, league, known) = (quizzes, model.league, model.data)
        // In case it could not be done when the data was opened.
        quizzes.takeOverHistory(in: &known, on: model.environment.today())
        play()
    }

    private func play(rematch: Round? = nil) {
        guard let quizzes else { return }
        var seed = UInt64.random(in: 0 ... .max), frozenTurns: Double?
        #if DEBUG
        seed = Harness.quizSeed ?? seed
        frozenTurns = Harness.laneTurn
        #endif
        var random = QuizRandom(SeededGenerator(state: seed))
        guard let round = quizzes.round(kind, in: league, rematch: rematch, known, on: model.environment.today(), using: &random) else {
            return failure = "The rankings of this league have too little to ask about."
        }
        report = nil
        run = RoundRun(round, mastery: known.mastery ?? Mastery(), moves: quizzes.moves, frozenTurns: frozenTurns)
    }

    private func end(_ run: RoundRun) {
        if run.round.answered == 0 { dismiss() } else { run.end() }
    }

    // MARK: Saving

    private func finish(_ run: RoundRun) {
        guard let quizzes, let rankings = quizzes.rankings[league] else { return }
        let before = known
        known.record(run.round, in: league, moves: quizzes.moves, on: model.environment.today())
        report = RoundReport(run.round, in: league, before: before, after: known, rankings: rankings, moves: quizzes.moves)
        save(run)
    }

    /// Adds the answers that are not saved yet, one save after the other, so that none is counted twice. What could not be saved is
    /// tried again with the next round.
    private func save(_ run: RoundRun) {
        guard let quizzes else { return }
        let round = run.round, league = league, today = model.environment.today(), earlier = saving
        saving = Task {
            await earlier?.value
            let late = unsaved.filter { $0 !== run }.map { (round: $0.round, first: $0.saved) }, first = run.saved
            guard round.given.count > first else { return }
            saveProblem = await model.reasonNotToSave { data in
                quizzes.takeOverHistory(in: &data, on: today)  // or what is new would take its place
                for (round, first) in late + [(round, first)] { data.record(round, from: first, in: league, moves: quizzes.moves, on: today) }
            }
            if saveProblem == nil {
                run.saved = round.given.count
                unsaved = []
            } else if round.isOver, !unsaved.contains(where: { $0 === run }) {
                unsaved.append(run)
            }
        }
    }

    /// iOS may close the app any time from now on.
    private func saveInBackground(_ run: RoundRun) {
        save(run)
        let id = UIApplication.shared.beginBackgroundTask()
        Task {
            await saving?.value
            UIApplication.shared.endBackgroundTask(id)
        }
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
            case ("right", .call(let call)), ("flood", .call(let call)): run.answer(.call(after: call.charge.moves))
            case ("early", .call(let call)), ("wrong", .call(let call)): run.answer(.call(after: call.charge.moves - 1))
            case ("late", .call(let call)): run.answer(.call(after: call.charge.moves + 1))
            case ("right", let question): run.answer(question.options.first(where: question.isRight))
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
private struct RoundScreen: View {
    let run: RoundRun
    let league: League
    let end: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var type
    @AccessibilityFocusState private var focus: Part?

    private enum Part { case prompt, verdict }

    private var isLarge: Bool { type.isAccessibilitySize }
    /// Nil in the timing drill.
    private var opponent: Opponent? { run.question.opponent }
    private var title: String { opponent?.name ?? Round.Drill.timing.title }
    private var live: CallQuestion? { if case .call(let call) = run.question { call } else { nil } }
    private var isStill: Bool {
        #if DEBUG
        if Harness.isSet("-stillCalls") { return true }
        #endif
        return reduceMotion || voiceOver || switchControl || isLarge  // the live pad leaves no room for large words
    }
    private var waitsForTap: Bool {
        #if DEBUG
        if !Harness.quizSteps.isEmpty { return true }
        #endif
        return voiceOver || switchControl || isLarge || model.data.preferences.waitsAfterAnswer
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
                Stage(look: StageLook(opponent), height: live != nil || isLarge ? geometry.size.height + 2 * Radius.stage : 536 * unit)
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
            if live == nil, run.isAsking, !isRead {
                // Before the verdict, so that they cross in one place.
                place(isTiming ? 246 : 406, isTiming ? 78 : 106) { MoveRow(question: run.question, withEnergy: run.movesWithEnergy) }.id(run.number).transition(.opacity)
            }
            if live == nil, !run.isAsking, isTiming { place(246, 78) { MoveRow(question: run.question, withEnergy: []) } }
            picturePlace(place).foregroundStyle(.white)
            place(live == nil ? isTiming ? 424 : 408 : 436, live == nil ? isTiming ? 92 : 104 : 322) { verdictTile }.accessibilitySortPriority(4)
            if live == nil { place(543, 34, .center) { receipt } }
            place(live == nil ? 584 : isStill ? 500 : 432, live == nil ? 190 : isStill ? 260 : 330) { answers }.accessibilitySortPriority(3)
            place(782, 54, .center) { bottom }.accessibilitySortPriority(2)
        }
    }

    private var isRead: Bool { if case .read = run.question { true } else { false } }
    private var isCanThrow: Bool { if case .canThrow = run.question { true } else { false } }
    private var isTiming: Bool { if case .timing = run.question { true } else { false } }

    /// While asking, the types and the lanes have the place of the verdict too.
    private func picturePlace(_ place: Place) -> some View {
        let (top, height): (CGFloat, CGFloat) = isRead ? (300, run.isAsking ? 212 : 100) : isTiming ? (330, run.isAsking ? 182 : 82) : (live == nil ? 302 : 326, 98)
        return place(top, height, isTiming ? .center : .top) { picture }
            .animation(hasMotion && !reduceMotion ? .spring(duration: 0.28, bounce: 0.2) : nil, value: run.isAsking)
    }

    private var topBar: some View {
        HStack(spacing: Spacing.m) {
            Button("End", action: end).lineLimit(1).fixedSize()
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
            .typeRole(.number).foregroundStyle(.white).opacity(run.round.streak > 0 ? 1 : 0)  // a 0 would only scold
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
                HStack {
                    Text(title).typeRole(.stage).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                    if isTiming, run.round.isReturn { Spacer(); AgainChip() }
                }
            }
            if !hasNotice, isTiming {
                place(160, 40) { Text(TimingDrillQuestion.premise).typeRole(.detail).opacity(0.9).lineLimit(2).minimumScaleFactor(0.8) }
            } else if !hasNotice {
                place(160, 28) {
                    HStack(spacing: Spacing.s) {
                        ForEach(opponent?.types ?? [], id: \.self) { TypeChip($0, isOnHero: true) }
                        Spacer(minLength: 0)
                        if run.round.isReturn { AgainChip() } else { Text("\(league.label) League").typeRole(.number).opacity(0.85) }
                    }
                }
            }
            place(hasNotice ? 204 : 200, isTiming ? 40 : 94, isTiming ? .leading : .topLeading) { words }
        }
        .id(run.number)
        .transition(.opacity)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            // In the timing drill the cards of the two moves say it.
            if !isTiming { Text(run.question.setting).typeRole(.detail).opacity(0.9) }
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
        if isTiming { parts.insert(TimingDrillQuestion.premise, at: 0) }
        if run.round.isReturn { parts.insert("Again.", at: 0) }
        parts += facts.map { $0 + "." }
        return parts.joined(separator: " ")
    }

    /// The energies of moves that are new. Not in a live question, where they would give the answer away.
    private var facts: [String] { live == nil ? run.question.facts(of: run.movesWithEnergy) : [] }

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
        case .timing(let timing):
            let height: CGFloat = run.isAsking && !isLarge ? 58 : 34
            // Another one after the answer, whose moves come in.
            Lanes(timing, isRevealed: !run.isAsking, height: height, hasLabels: !isLarge, isAnimated: !run.isAsking && isAnimated).id("\(run.number) \(run.isAsking)")
        case .nextThrow(let next):
            let name = isLarge ? nil : next.opponent.fast.name
            if run.isAsking {
                Rail(.leftOver(start: next.charge.start, gain: next.charge.gain), name: name, note: isLarge ? nil : next.startText)
            } else {
                let said = if case .count(let count) = run.answer { count } else { next.charge.moves }
                Rail(.called(next.charge, said), name: name, costName: next.charged.name, isAnimated: isAnimated)
            }
        case .canThrow(let can):
            let name = isLarge ? nil : can.opponent.fast.name
            Rail(.finished(can.charge, can.count, costs: run.isAsking ? [] : [can.cheaper.energy, can.dearer.energy]), name: name, dropsLine: !run.isAsking && isAnimated)
                .id(run.isAsking)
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
        // The count before would answer half of "What can it throw".
        if let receipt = run.receipt, !isCanThrow {
            HStack(spacing: 6) {
                Image(systemName: "arrow.turn.down.right").imageScale(.small)
                Text(receipt).lineLimit(1).minimumScaleFactor(0.7)
            }
            .typeRole(.number).foregroundStyle(.inkSoft)
            .id(receipt).transition(.opacity)
            .accessibilityHidden(true)  // it was read out with the answer
        } else if run.round.current == 0 {
            Text(run.round.sourceText(league)).typeRole(.note).foregroundStyle(.inkSoft).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                .accessibilityIdentifier("quiz.source")
        }
    }

    @ViewBuilder private var answers: some View {
        switch run.question {
        case .read: HStack(spacing: Spacing.s) { tiles { answer in readLabel(answer) } }
        case .count:
            Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
                GridRow { tiles(0..<3) { number($0) } }
                GridRow { tiles(3..<6) { number($0) } }
            }
        case .nextThrow: HStack(spacing: Spacing.s) { tiles { Text(run.question.text($0)).typeRole(isLarge ? .answer : .display) } }
        case .canThrow:
            VStack(spacing: Spacing.s) {
                tiles { answer in Text(run.question.text(answer)).typeRole(isLarge ? .rowName : .section).lineLimit(isLarge ? 2 : 1).minimumScaleFactor(isLarge ? 0.4 : 0.6)
                    .multilineTextAlignment(.center).padding(.horizontal, isLarge ? Spacing.m : 36) }
            }
        case .timing:
            Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
                GridRow { tiles(0..<4) { number($0) } }
                GridRow { tiles(4..<5) { Text(run.question.text($0)).typeRole(isLarge ? .rowName : .section).minimumScaleFactor(0.6).lineLimit(1) }.gridCellColumns(4) }
            }
        case .call:
            if isStill { stillPad } else { LivePad(isOpen: run.isAsking) { run.call(at: $0) } .foregroundStyle(.white).padding(.top, 4) }
        }
    }

    private func number(_ answer: DrillAnswer) -> some View {
        Text(run.question.text(answer)).typeRole(.answer).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
    }

    private func readLabel(_ answer: DrillAnswer) -> some View {
        let symbol = switch answer {
        case .read(.resisted): "chevron.down.2"
        case .read(.superEffective): "chevron.up.2"
        default: "equal"
        }
        return VStack(spacing: Spacing.m) {
            Image(systemName: symbol).font(.system(size: 40, weight: .heavy)).frame(height: 50)
            Text(run.question.text(answer)).typeRole(.rowName).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).frame(height: 46, alignment: .top)
        }
        .padding(.horizontal, 6).padding(.top, Spacing.s)
    }

    private func tiles(_ places: Range<Int>? = nil, @ViewBuilder label: @escaping (DrillAnswer) -> some View) -> some View {
        let options = run.question.options
        return ForEach(places ?? options.indices, id: \.self) { index in
            DrillTile(kind: kind(options[index]), isLow: isCanThrow || options[index] == .timing(after: nil)) { run.answer(options[index]) } label: { label(options[index]) }
                .accessibilityLabel(run.question.text(options[index]))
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
                            Text(title).typeRole(.stage)
                            Text(([run.round.isReturn ? "Again." : nil, run.question.setting, run.question.prompt] as [String?]).compactMap(\.self).joined(separator: " ")).typeRole(.rowName)
                            if isTiming { Text(TimingDrillQuestion.premise).typeRole(.detail) }
                            ForEach(facts, id: \.self) { Text($0).typeRole(.number) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(title). \(spokenQuestion)")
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
        case .read: VStack(spacing: Spacing.s) { tiles { Text(run.question.text($0)).typeRole(.rowName).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, Spacing.s) }.frame(height: 72) }
        case .count: answers.frame(height: 136)
        case .nextThrow: answers.frame(height: 84)
        case .canThrow: answers.frame(height: 252)
        case .timing: answers.frame(height: 140)
        case .call: answers.frame(height: 176)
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

struct QuizFailure: View {
    let reason: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView {
            Text("No quiz")
        } description: {
            Text(reason)
        } actions: {
            Button("Close") { dismiss() }.accessibilityIdentifier("close")
        }
        .accessibilityIdentifier("quiz.failure")
    }
}
