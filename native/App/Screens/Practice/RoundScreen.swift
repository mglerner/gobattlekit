import BattleCore
import BattleUI
import SwiftUI

/// Loads the questions and plays rounds, over the whole screen, and saves what was answered.
struct RoundCover: View {
    let kind: Round.Kind
    /// Of the app. Only the clock and what else the system draws is always light, because the colors behind it are dark.
    let scheme: ColorScheme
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
    /// What to say if the last save did not work.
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
        .environment(\.colorScheme, scheme)
        .preferredColorScheme(run == nil ? nil : .dark)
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
        var next = quizzes.round(kind, in: league, rematch: rematch, known, on: model.environment.today(), using: &random)
        #if DEBUG
        if kind == .team, let team = Harness.team(quizzes.teams[league]) { next = Round(team, using: &random) }
        #endif
        guard let round = next else {
            return failure = "PvPoke's rankings have too little to ask about."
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
            let reason = await model.reasonNotToSave { data in
                quizzes.takeOverHistory(in: &data, on: today)  // or what is new would take its place
                for (round, first) in late + [(round, first)] { data.record(round, from: first, in: league, moves: quizzes.moves, on: today) }
            }
            saveProblem = reason == nil ? nil : Round.unsavedText
            if reason == nil {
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
            case ("right", .call(let call)): run.answer(.call(after: call.charge.moves))
            case ("early", .call(let call)), ("wrong", .call(let call)): run.answer(.call(after: call.charge.moves - 1))
            case ("late", .call(let call)): run.answer(.call(after: call.charge.moves + 1))
            case ("right", let question): run.answer(question.options.first(where: question.isRight))
            case ("few", let question): run.answer(question.options.first)
            case ("many", let question): run.answer(question.options.last)
            case ("wrong", let question): run.answer(question.options.last { !question.isRight($0) })
            default: Harness.complain("step \(step) does not fit the question")
            }
        }
        if Harness.quizSteps.last == "right" { try? await Task.sleep(for: .seconds(2)) }  // the flood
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
    private var look: StageLook { StageLook(run.question) }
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
    /// The answer is on screen in place of the question.
    private var isAnswered: Bool { run.showsResult }

    var body: some View {
        GeometryReader { geometry in
            if isLarge {
                largeText.frame(width: geometry.size.width, height: geometry.size.height)
                    .background(alignment: .top) { Stage(look: look, height: geometry.size.height + 2 * Radius.stage) }
            } else {
                let unit = geometry.size.height / 874
                places(unit)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    .background(alignment: .top) {
                        // A live question has the whole screen, with the round corners below its edge.
                        Stage(look: look, height: live != nil ? geometry.size.height + 2 * Radius.stage : 548 * unit, split: isTiming ? 340 * unit + 10 : nil)
                    }
                    .background(.arena)
                    .modifier(CallFlood(run: run, call: live, origin: live.map { floodOrigin($0, geometry.size, unit) } ?? .zero, end: CGPoint(x: geometry.size.width / 2, y: 594 * unit)))
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: follow)
        .onChange(of: isStill, follow)
        .onChange(of: waitsForTap, follow)
        .onChange(of: isLarge, follow)
        .onChange(of: run.isAsking) { if run.isAsking { focus = .prompt } }
        .onChange(of: run.showsResult) { if run.showsResult { focus = .verdict } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz")
    }

    private func follow() {
        let wasStill = run.isStill
        (run.isStill, run.waitsForTap, run.floods) = (isStill, waitsForTap, !isLarge)
        if wasStill != isStill {
            run.pause()
            run.resume()
        }
    }

    // MARK: Places

    /// Of the live rail's words, bar and words.
    private static let liveRail: (top: CGFloat, bar: CGFloat) = (276, 64)

    /// At the line that was reached.
    private func floodOrigin(_ call: CallQuestion, _ size: CGSize, _ unit: CGFloat) -> CGPoint {
        CGPoint(x: Spacing.l + 5 + (size.width - 2 * Spacing.l - 10) * RailContent.place(call.charge.cost), y: Self.liveRail.top * unit + 23 + Self.liveRail.bar / 2)
    }

    private func places(_ unit: CGFloat) -> some View {
        let place = Place(unit: unit)
        return ZStack(alignment: .top) {
            place(62, 44) { topBar }.accessibilitySortPriority(1)
            Group {
                if let live { liveQuestion(live, place) } else { stillQuestion(place) }
            }
            .foregroundStyle(.white)
            .accessibilitySortPriority(5)
            if live == nil {
                place(452, 80) { verdictTile }.accessibilitySortPriority(4)
                place(566, 210) { answers }.accessibilitySortPriority(3)
            }
            // In the place of the verdict, which goes first, or of the name.
            if hasNotice, live != nil || !isAnswered { place(live == nil ? 469 : 108, 46) { NoticeStrip(layer: .quiz) }.foregroundStyle(.ink).zIndex(2) }
            place(784, 52, .center) { bottom }.accessibilitySortPriority(2)
        }
    }

    private var isRead: Bool { if case .read = run.question { true } else { false } }
    private var isTiming: Bool { if case .timing = run.question { true } else { false } }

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
            streak
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // the three stay on one line
        .animation(hasMotion && !reduceMotion ? .snappy(duration: 0.25) : nil, value: run.isAsking)
    }

    /// Gold from three on. The first question says what it counts: it may come from the round before.
    private var streak: some View {
        let count = run.round.streak, isGold = count > 2
        return HStack(spacing: 4) {
            StreakMark()
            Text("\(count)").fixedSize().contentTransition(.numericText(value: Double(count)))
        }
        .typeRole(.number).foregroundStyle(isGold ? .onGold : .white)
        .padding(.horizontal, isGold ? 9 : 0).padding(.vertical, 4)
        .background { if isGold { Capsule().fill(.gold) } }
        .overlay(alignment: .bottom) {
            if run.round.current == 0, run.isAsking { Text(Round.streakUnit).typeRole(.chip).foregroundStyle(.white).fixedSize().offset(y: 15).transition(.opacity) }
        }
        .opacity(count > 0 ? 1 : 0)  // a 0 would only scold
        .frame(minWidth: 50, alignment: .trailing)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // beside ten marks
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(run.round.streakText)
        .accessibilityIdentifier("quiz.streak")
    }

    /// The opponent, and at the end of the line its types and whether the question comes back. The first question has its main line here.
    private func name(_ place: Place) -> some View {
        place(112, 38) {
            HStack(spacing: Spacing.s) {
                Text(isRead ? run.question.promptLines[0].text : title).typeRole(.stage).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader).accessibilityHidden(isRead)  // the question says it
                Spacer(minLength: 0)
                if run.round.isReturn { AgainChip() }
                if !isRead, let types = opponent?.types {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { ForEach(types, id: \.self) { TypeChip($0, isOnHero: true) } }
                        HStack(spacing: 6) {
                            ForEach(types, id: \.self) { Image(systemName: $0.symbol).font(.system(size: 13, weight: .bold)).frame(width: 30, height: 26).background(.black.opacity(0.24), in: .capsule) }
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel(types.map(\.name).joined(separator: ", "))
                    }
                    .layoutPriority(-1)
                }
            }
        }
    }

    private func stillQuestion(_ place: Place) -> some View {
        ZStack(alignment: .top) {
            name(place)
            switch run.question {
            case .read(let read):
                place(158, 30, .topLeading) { words }
                place(214, 176) { ReadPicture(question: read, isRevealed: isAnswered) }
            case .timing(let timing):
                place(158, 100, .topLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        words
                        if run.round.current == 0 { Text(TimingDrillQuestion.premise).typeRole(.detail).opacity(0.9).lineLimit(2).minimumScaleFactor(0.8) }
                    }
                }
                place(267, 146) { lanes(timing, height: 60) }
            default:
                place(158, 78, .topLeading) { words }
                // The rail of "What can it throw?" has marks on top.
                if let cells { place(isCanThrow ? 246 : 252, 76) { cells } }
                place(260, cells == nil ? 147 : 179, .bottom) { rail }
            }
        }
        .id(run.number)
        .transition(questionChange)
        .animation(hasMotion && !reduceMotion ? .spring(duration: 0.28, bounce: 0.2) : nil, value: isAnswered)
    }

    /// The next question comes in from the right while the last one goes out to the left.
    private var questionChange: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: 40).combined(with: .opacity), removal: .offset(x: -40).combined(with: .opacity))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let setting = run.question.setting { Text(setting).typeRole(.rowName).opacity(0.92) }
            ForEach(run.question.promptLines.dropFirst(isRead ? 1 : 0), id: \.self) { line in
                Text(line.text).typeRole(line.isMain ? isTiming ? .section : .question : .rowName).opacity(line.isMain ? 1 : 0.92)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .modifier(Prompt(spoken: spokenQuestion, focus: $focus))
    }

    /// Read out as one, whatever is on screen.
    private struct Prompt: ViewModifier {
        let spoken: String
        let focus: AccessibilityFocusState<Part?>.Binding

        func body(content: Content) -> some View {
            content.accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityFocused(focus, equals: .prompt)
                .accessibilityIdentifier("quiz.prompt")
        }
    }

    private var spokenQuestion: String {
        var parts = [run.question.fullSetting] + facts.map { $0 + "." } + [run.question.prompt]
        if isTiming, run.round.current == 0 { parts.insert(TimingDrillQuestion.premise, at: 0) }
        if run.round.isReturn { parts.insert("Again.", at: 0) }
        return parts.joined(separator: " ").plainSpaces
    }

    /// The energies of moves that are new. Not in a live question, where they would give the answer away.
    private var facts: [String] { live == nil ? run.question.facts(of: run.movesWithEnergy) : [] }

    private func liveQuestion(_ live: CallQuestion, _ place: Place) -> some View {
        ZStack(alignment: .top) {
            if !hasNotice { name(place) }
            place(162, 100, .topLeading) {
                if let verdict = run.verdict { liveVerdict(verdict) } else { words }
            }
            place(Self.liveRail.top, 122, .top) { rail }
            if let result = run.verdict {
                if run.round.isRight == true {
                    place(418, 352) { CallKey(question: live) }.accessibilityHidden(true)  // the verdict says it
                } else {
                    place(440, 132) { CallMoments(question: live, given: given) }
                        .accessibilityElement(children: .contain).accessibilityLabel(result.headline)
                    place(590, 30) { Text(live.needsText).typeRole(.figure).lineLimit(1).minimumScaleFactor(0.7) }
                }
            } else if isStill {
                place(500, 262) { stillPad }.accessibilitySortPriority(3)
            } else {
                place(418, 352) { LivePad(run: run, move: live.type) { run.call(at: $0) } }.accessibilitySortPriority(3)
            }
        }
        .id(run.number)
        .transition(questionChange)
    }

    /// In the place of the question.
    private func liveVerdict(_ verdict: DrillVerdict) -> some View {
        let isRight = run.round.isRight == true
        return HStack(alignment: .top, spacing: Spacing.m) {
            VerdictMark(isRight ? .met : .missed, size: 44, draws: hasMotion, isOnHero: true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verdict.headline).typeRole(.stage)
                if !isRight { ForEach(verdict.details, id: \.self) { Text($0).typeRole(.rowName).opacity(0.92) } }  // or the key says it
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.top, Spacing.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(verdict.spoken(isRight: isRight))
        .accessibilityFocused($focus, equals: .verdict)
        .accessibilityIdentifier("quiz.reveal")
    }

    // MARK: What stands there

    /// The moves with their energies, if those are given. They stay after the answer.
    private var cells: MoveCells? {
        guard let fast = opponent?.fast, !run.movesWithEnergy.isEmpty else { return nil }
        if case .canThrow(let can) = run.question, isAnswered { return MoveCells(fast: fast, charged: [can.cheaper, can.dearer], result: can) }
        return MoveCells(fast: fast, charged: run.movesWithEnergy)
    }

    private func lanes(_ timing: TimingDrillQuestion, height: CGFloat) -> some View {
        // Another one after the answer, whose moves come in.
        Lanes(timing, isRevealed: isAnswered, height: height, hasLabels: !isLarge, isAnimated: isAnswered && hasMotion).id("\(run.number) \(isAnswered)")
    }

    /// The player's number of moves. Without an answer, what it takes.
    private var given: Int? {
        switch run.answer {
        case .count(let count), .call(let count): count
        default: nil
        }
    }

    @ViewBuilder private var rail: some View {
        let isAnimated = hasMotion && isAnswered, hasCells = cells != nil && !isLarge, height: CGFloat = isLarge ? 46 : hasCells ? 60 : 84
        switch run.question {
        case .read, .timing: EmptyView()
        case .count(let count):
            Rail(isAnswered ? .counted(count.charge, given ?? count.charge.moves) : .empty(count.charge, showsCost: hasCells), name: hasCells ? nil : count.opponent.fast.name,
                 costName: hasCells ? nil : count.charged.name, isAnimated: isAnimated, note: isAnswered ? nil : CountQuestion.startText, hasWords: !isLarge, height: height).id(isAnswered)
        case .nextThrow(let next):
            Rail(isAnswered ? .counted(next.charge, given ?? next.charge.moves) : .empty(next.charge, showsCost: hasCells), name: hasCells ? nil : next.opponent.fast.name,
                 costName: hasCells ? nil : next.charged.name, isAnimated: isAnimated, note: isAnswered ? nil : next.startText,
                 topNote: next.firstText, hasWords: !isLarge, height: height).id(isAnswered)
        case .canThrow(let can):
            Rail(.finished(can.charge, can.count, costs: isAnswered ? [can.cheaper, can.dearer] : []), name: hasCells || isAnswered ? nil : can.opponent.fast.name,
                 dropsLine: isAnimated, hasWords: !isLarge, height: height).id(isAnswered)
        case .call(let call):
            let name = call.opponent.fast.name
            if run.isAsking {
                TimelineView(.animation(paused: isStill || run.frozenTurns != nil)) { time in
                    Rail(.live(call.charge, run.moves(at: time.date), isNumbered: isStill), name: name, hasWords: !isLarge, height: Self.liveRail.bar, liquid: isStill ? nil : Self.liquid)
                }
            } else {
                // The line comes down on what was there.
                Rail(.called(call.charge, given ?? call.charge.moves), name: name, costName: call.charged.name, dropsLine: hasMotion, hasWords: !isLarge, height: Self.liveRail.bar)
            }
        }
    }

    private static let liquid: (Double) -> AnyView = { level in AnyView(LiquidFill(level: level)) }

    @ViewBuilder private var verdictTile: some View {
        if let verdict = run.verdict {
            VerdictTile(verdict: verdict, isRight: run.round.isRight == true)
                .accessibilityFocused($focus, equals: .verdict)
                .transition(reduceMotion || !hasMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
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
        case .nextThrow: HStack(spacing: Spacing.s) { tiles { Text(run.question.text($0)).font(.system(size: isLarge ? 50 : 60, weight: .heavy, design: .rounded)) } }
        case .canThrow:
            VStack(spacing: Spacing.s) {
                tiles { answer in Text(run.question.text(answer)).typeRole(isLarge ? .rowName : .figure).lineLimit(type > .xLarge ? 2 : 1).minimumScaleFactor(isLarge ? 0.4 : 0.6)
                    .multilineTextAlignment(.center).padding(.horizontal, isLarge ? Spacing.m : 40) }
            }
        case .timing:
            VStack(spacing: Spacing.s) {
                HStack(spacing: Spacing.s) { tiles(0..<4) { number($0) } }
                HStack(spacing: Spacing.s) { tiles(4..<5) { Text(run.question.text($0)).typeRole(isLarge ? .rowName : .figure).minimumScaleFactor(0.6).lineLimit(1) } }.frame(height: isLarge ? 62 : 60)
            }
        case .call: if isStill { stillPad }
        }
    }

    private func number(_ answer: DrillAnswer) -> some View {
        Text(run.question.text(answer)).typeRole(.answer).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
    }

    private func readLabel(_ answer: DrillAnswer) -> some View {
        let (symbol, factor) = switch answer {
        case .read(.resisted): ("chevron.down.2", "under 1x")
        case .read(.superEffective): ("chevron.up.2", "over 1x")
        default: ("equal", "1x")
        }
        return VStack(spacing: Spacing.s) {
            Image(systemName: symbol).font(.system(size: 36, weight: .heavy)).frame(height: 44)
            Text(run.question.text(answer)).typeRole(.rowName).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).frame(height: 44)
            Text(factor).typeRole(.number).opacity(0.75)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 6)
    }

    private func tiles(_ places: Range<Int>? = nil, @ViewBuilder label: @escaping (DrillAnswer) -> some View) -> some View {
        let options = run.question.options
        return ForEach(places ?? options.indices, id: \.self) { index in
            DrillTile(kind: kind(options[index]), side: look.keySide, isLow: isCanThrow || options[index] == .timing(after: nil)) { run.answer(options[index]) } label: { label(options[index]) }
                .accessibilityLabel(run.question.text(options[index]).plainSpaces)
                .accessibilityIdentifier("quiz.answer.\(index)")
        }
    }

    private var isCanThrow: Bool { if case .canThrow = run.question { true } else { false } }

    private func kind(_ option: DrillAnswer) -> TileKind {
        if run.isAsking { return .open }
        return run.question.isRight(option) ? .right : option == run.answer ? .wrong : .unused
    }

    /// Without motion: the player adds the fast moves.
    private var stillPad: some View {
        VStack(spacing: Spacing.s) {
            DrillTile(kind: .open, look: .onStage) {
                withAnimation(hasMotion && !reduceMotion ? .spring(duration: 0.2, bounce: 0.3) : nil) { run.addMove() }
                if run.isAsking { AccessibilityNotification.Announcement("\(run.stillMoves)").post() }
            } label: {
                Label("Next move", systemImage: "plus").typeRole(.section)
            }
            .accessibilityIdentifier("quiz.move")
            DrillTile(kind: .open, look: .onStageSolid) { run.callStill() } label: {
                Text(LivePad.label).typeRole(.section)
            }
            .accessibilityIdentifier("quiz.ready")
        }
        .disabled(!run.isAsking)
        .accessibilityHidden(!run.isAsking)
    }

    /// "Show me" while asking, the one solid button after a miss, and nothing while the next question comes by itself. Nothing either
    /// under a pad that has to be hit in time.
    @ViewBuilder private var bottom: some View {
        let isOnStage = live != nil || isLarge
        if run.isAsking {
            if live == nil || isStill {
                Button("Show me") { run.answer(nil) }.typeRole(.rowName).foregroundStyle(isOnStage ? .white : .brand)
                    .frame(minWidth: 120, minHeight: minimumTouchSize).contentShape(.rect)
                    .buttonStyle(.row)
                    .accessibilityIdentifier("quiz.show")
            }
        } else if run.round.isRight != true {
            Button("Got it") { run.next() }.buttonStyle(SolidButtonStyle(isOnHero: isOnStage)).accessibilityIdentifier("quiz.next")
        } else if !run.isMovingOn, isAnswered {
            // The answer is what counts here, so this is quiet.
            Button { run.next() } label: { Text("Next").frame(maxWidth: .infinity, minHeight: 34) }
                .buttonStyle(OutlinedButtonStyle(isOnHero: isOnStage)).accessibilityIdentifier("quiz.next")
        }
    }

    // MARK: Accessibility text sizes

    /// The question, its numbers and the answers stay at the bottom; what is around them scrolls above. After the answer, that has all the room.
    private var largeText: some View {
        VStack(spacing: Spacing.s) {
            topBar
            if hasNotice { NoticeStrip(layer: .quiz).foregroundStyle(.ink) }
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if isAnswered {
                        verdictTile
                        largePicture
                    } else {
                        Text(title).typeRole(.stage).accessibilityAddTraits(.isHeader)
                        Text([run.round.isReturn ? "Again." : nil, run.question.fullSetting, isTiming && run.round.current == 0 ? TimingDrillQuestion.premise : nil].compactMap(\.self).joined(separator: " "))
                            .typeRole(.rowName).dynamicTypeSize(...DynamicTypeSize.accessibility3)
                            .accessibilityHidden(true)  // the question says it
                        if isTiming { largePicture }  // of the others there is only an empty rail
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.l).padding(.bottom, Spacing.xl)
            }
            .id("\(run.number) \(isAnswered)")  // from its top again
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(trigger: run.number)
            // More text fades out instead of being cut in half. At the end, this is only the space under it.
            .mask { VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Spacing.xl) } }
            .padding(.horizontal, -Spacing.l)
            .foregroundStyle(.white)
            if run.isAsking {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(run.question.promptLines.map(\.text).joined(separator: isRead ? ". " : " ")).typeRole(.rowName)
                    if live == nil, let facts = run.question.factsLine(of: run.movesWithEnergy) { Text(facts).typeRole(.number) }
                }
                .minimumScaleFactor(0.7)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
                .modifier(Prompt(spoken: "\(title). \(spokenQuestion)", focus: $focus))
                if live != nil { rail.padding(.vertical, Spacing.xs) }
                largeAnswers
            }
            bottom
        }
        .padding(.horizontal, Spacing.l).padding(.top, 62).padding(.bottom, 34)
    }

    @ViewBuilder private var largePicture: some View {
        switch run.question {
        case .read: EmptyView()
        case .timing(let timing): lanes(timing, height: 40)
        default: rail
        }
    }

    @ViewBuilder private var largeAnswers: some View {
        switch run.question {
        case .read: VStack(spacing: Spacing.s) { tiles { Text(run.question.text($0)).typeRole(.rowName).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, Spacing.s) }.frame(height: 72) }
        case .count: answers.frame(height: 136)
        case .nextThrow: answers.frame(height: 84)
        case .canThrow: answers.frame(height: 240)
        case .timing: answers.frame(height: 140)
        case .call: answers.frame(height: 176)
        }
    }
}

/// The color after a right call, over everything. It is there for every question, or the change to a live one would replace the whole screen.
private struct CallFlood: ViewModifier {
    let run: RoundRun
    let call: CallQuestion?
    let origin: CGPoint
    /// Where it drains to: the key.
    let end: CGPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let type = call?.type ?? .normal
        var progress = call != nil && run.flood == .full ? 1.0 : 0, isDraining = run.flood == .drained
        var form = EffectForm.automatic
        #if DEBUG
        if let held = Harness.flood, run.flood == .full { (progress, isDraining, form) = (held.progress, held.isDraining, .moving) }
        #endif
        return content
            .flood(type.flood, depth: type.floodDepth, from: run.floodWaves || isDraining ? end : origin, progress: progress, isDraining: isDraining, wave: run.floodWaves ? 1 : 0) {
                if let call { FloodWords(question: call, isDrifting: run.floodWaves) }
            }
            .animation(hasMotion && call != nil && run.flood != .none ? reduceMotion ? .easeInOut(duration: 0.25) : run.flood == .full ? .easeOut(duration: 0.5) : .easeInOut(duration: 0.45) : nil, value: run.flood)
            .animation(hasMotion && run.floodWaves ? .easeInOut(duration: 0.6) : nil, value: run.floodWaves)
            .environment(\.effectForm, form)
    }
}

/// A question that was missed before.
private struct AgainChip: View {
    var body: some View {
        Label("Again", systemImage: "arrow.counterclockwise").typeRole(.chip).foregroundStyle(.black.opacity(0.8))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.white, in: .capsule).fixedSize()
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
