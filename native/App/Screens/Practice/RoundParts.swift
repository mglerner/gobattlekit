import BattleCore
import BattleUI
import SwiftUI

// What a round is made of. Everything here stands on the stage, in white, unless it says otherwise.

/// What is behind a question: the opponent's types, or those of the two moves of the timing drill.
struct StageLook: Equatable {
    enum Colors: Hashable { case types([PokemonType]), moves(PokemonType, PokemonType), drill }

    let id: String
    let colors: Colors

    init(_ question: DrillQuestion) {
        if case .timing(let timing) = question {
            colors = .moves(timing.yours.type ?? .normal, timing.theirs.type ?? .normal)
            id = "\(colors)"
        } else if let opponent = question.opponent {
            (id, colors) = (opponent.id.rawValue, .types(opponent.types))
        } else {
            (id, colors) = ("drill", .drill)
        }
    }

    /// Behind the picture of one question in a list.
    var gradient: LinearGradient {
        switch colors {
        case .types(let types): .hero(types)
        case .moves(let yours, _): .hero([yours])
        case .drill: .timing
        }
    }
    var symbol: String {
        switch colors {
        case .types(let types): (types.first ?? .normal).symbol
        case .moves, .drill: Round.Drill.timing.symbol
        }
    }
    /// The side of the keys under the stage.
    var keySide: Color {
        switch colors {
        case .types(let types): (types.first ?? .normal).stageEnd
        case .moves(let yours, _): yours.stageEnd
        case .drill: PokemonType.ghost.stageEnd
        }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// The opponent's colors behind the upper part of the screen. Another opponent's sweep across it.
struct Stage: View {
    let look: StageLook
    let height: CGFloat
    /// Where the opponent's color begins, if two moves share the stage: between their lanes. Nil leaves it out.
    var split: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            StageShape(look: look, split: split).id(look.id)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(Sweep()))
        }
        .frame(height: height)
        .clipShape(.rect(bottomLeadingRadius: Radius.stage, bottomTrailingRadius: Radius.stage, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension Radius { static let stage: CGFloat = 38 }

private struct StageShape: View {
    let look: StageLook
    let split: CGFloat?

    var body: some View {
        Rectangle().fill(look.gradient)
            .overlay {
                if let split { TheirHalf(look: look, split: split) }
            }
            .overlay(alignment: .topTrailing) {
                // Faint, and beside the words.
                Image(systemName: look.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 200, height: 190)
                    .foregroundStyle(.white.opacity(0.055)).rotationEffect(.degrees(-12)).offset(x: 56, y: 60)
            }
            .overlay {
                // Shade behind the clock.
                LinearGradient(stops: [.init(color: .black.opacity(0.22), location: 0), .init(color: .clear, location: 0.3)], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
    }
}

/// The color of the opponent's move, from between the two lanes down.
struct TheirHalf: View {
    let look: StageLook
    let split: CGFloat

    var body: some View {
        if case .moves(_, let theirs) = look.colors {
            Rectangle().fill(LinearGradient.band(theirs)).padding(.top, split - 3).mask { Below(split: split) }
            Below(split: split, isEdge: true).stroke(.white.opacity(0.4), lineWidth: 1.5)
        }
    }

    private struct Below: Shape {
        let split: CGFloat
        var isEdge = false

        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + split + 3))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + split - 3))
                guard !isEdge else { return }
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// Comes in from the right with a slanted edge, over the one before, which stays until it is covered.
private struct Sweep: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.mask { Slant(share: phase == .willAppear ? 0 : 1) }
            .opacity(phase == .didDisappear ? 0.999 : 1)
            .zIndex(phase == .didDisappear ? 0 : 1)
    }

    private struct Slant: Shape {
        var share: Double
        var animatableData: Double {
            get { share }
            set { share = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let lean = rect.height * 0.28, x = rect.maxX - (rect.width + lean) * share
            return Path { path in
                path.move(to: CGPoint(x: x + lean, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX + lean, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX + lean, y: rect.maxY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// The round so far, a mark for each question and a gap between opponents. Filled is right, hollow with an x is missed, hollow with
/// a dot is missed and right when it came back. While a missed one is asked again, its mark is that of the question on screen.
struct Ticks: View {
    let round: Round
    private let size: CGFloat = 13

    var body: some View {
        HStack(spacing: size * 0.8) {
            ForEach(0...(round.slots.last?.opponent ?? 0), id: \.self) { place in
                HStack(spacing: size * 0.3) {
                    ForEach(round.slots.indices.filter { round.slots[$0].opponent == place }, id: \.self) { index in
                        let isCurrent = index == round.current
                        OutcomeMark(outcome: isCurrent && round.phase == .asking ? nil : round.slots[index].outcome, isCurrent: isCurrent, size: size)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Question \(round.current + 1) of \(round.slots.count)\(round.isReturn ? ", again" : "")")
    }
}

/// How one question went.
struct OutcomeMark: View {
    /// Nil if it was not asked yet.
    let outcome: Round.Outcome?
    var isCurrent = false
    let size: CGFloat

    var body: some View {
        ZStack {
            switch outcome {
            case nil:
                Capsule().fill(.white.opacity(isCurrent ? 1 : 0.5)).frame(width: isCurrent ? size * 1.15 : size * 0.5, height: size * 0.5)
            case .right:
                Circle().fill(.white)
                Image(systemName: "checkmark").font(.system(size: size * 0.55, weight: .black)).foregroundStyle(.black.opacity(0.75))
            case .missed, .recovered:
                Circle().strokeBorder(.white, lineWidth: size * 0.12)
                if outcome == .missed {
                    Image(systemName: "xmark").font(.system(size: size * 0.42, weight: .black))
                } else {
                    Circle().frame(width: size * 0.34, height: size * 0.34)
                }
            }
        }
        .frame(width: size * 1.15, height: size)  // always as wide, or the row would move at every answer
        .foregroundStyle(.white)
        .transaction { if !hasMotion { $0.animation = nil } }
    }
}

/// Right the first time in a row: two of the marks that stand for it. No symbol of a type.
struct StreakMark: View {
    var body: some View {
        HStack(spacing: -5) {
            Image(systemName: "checkmark.circle")
            Image(systemName: "checkmark.circle.fill")
        }
        .imageScale(.small)
    }
}

/// Which attack flies into which types, and what comes of both together: the picture of the first question. With the answer the factors
/// come, and nothing moves.
struct ReadPicture: View {
    let question: ReadQuestion
    let isRevealed: Bool
    /// In a list.
    var isSmall = false

    var body: some View {
        HStack(spacing: isSmall ? 6 : 9) {
            cell(question.attack, factor: nil)
                .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(question.attack.stageFill).stroke(.white.opacity(0.9), lineWidth: 2) }
            Image(systemName: "arrow.right").font(.system(size: isSmall ? 15 : 20, weight: .heavy))
            ForEach(question.opponent.types, id: \.self) { type in
                cell(type, factor: question.factorText(for: type))
                    .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(type.stageFill).stroke(.white.opacity(0.6), lineWidth: 1.5) }
            }
            Text(isRevealed ? question.resultText : "= ?").typeRole(isSmall ? .figure : .section).lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .frame(width: isSmall ? 72 : 88, alignment: .leading)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)  // the words name them all
    }

    private func cell(_ type: PokemonType, factor: String?) -> some View {
        VStack(spacing: isSmall ? 3 : 10) {
            Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold)
                .frame(maxWidth: isSmall ? 26 : 54, maxHeight: isSmall ? 24 : 54).scaleEffect(type.symbolScale)
            Text(type.name).typeRole(isSmall ? .chip : .rowName).lineLimit(1).minimumScaleFactor(0.7)
            if let factor, isRevealed { Text(factor).typeRole(isSmall ? .number : .figure).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The moves of a question in the colors of their types, with the energies that it is about in large numbers. Two charged moves stand
/// under each other, because their numbers are compared.
struct MoveCells: View {
    let fast: FastMove
    let charged: [ChargedMove]
    /// Once it is no secret: what the fast moves gave, and with it which of the two are ready.
    var result: CanThrowQuestion?

    var body: some View {
        HStack(spacing: Spacing.s) {
            if charged.count > 1 {
                gained.frame(width: 112)
                VStack(spacing: 4) { ForEach(charged, id: \.id, content: row) }
            } else {
                cell(fast.name, type: fast.type, number: "+\(fast.energyGain)", after: "energy")
                ForEach(charged, id: \.id) { move in cell(move.name, type: move.type, before: "needs", number: "\(move.energy)") }
            }
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...(charged.count > 1 ? DynamicTypeSize.large : .xxLarge))
        .accessibilityHidden(true)  // the question says it
    }

    /// In the gold of the blocks that the move makes.
    private var gained: some View {
        VStack(spacing: 0) {
            Text(result?.sumText ?? "+\(fast.energyGain)").font(.system(size: result == nil ? 30 : 19, weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(fast.name).typeRole(.number).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.onGold)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.gold, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    private func row(_ move: ChargedMove) -> some View {
        HStack(spacing: 6) {
            Image(systemName: (move.type ?? .normal).symbol).font(.system(size: 13, weight: .bold)).frame(width: 18)
            Text(move.name).typeRole(.number).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if result == nil { Text("needs").typeRole(.number).opacity(0.9) }
            Text("\(move.energy)").typeRole(.figure)
            if let result { VerdictMark(result.energy >= move.energy ? .met : .missed, size: 20, isOnHero: true) }
        }
        .lineLimit(1)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill((move.type ?? .normal).stageFill).stroke(.white.opacity(0.6), lineWidth: 1.5) }
    }

    private func cell(_ name: String, type: PokemonType?, before: String? = nil, number: String, after: String? = nil) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: (type ?? .normal).symbol).font(.system(size: 13, weight: .bold))
                Text(name).typeRole(.number).lineLimit(1).minimumScaleFactor(0.6)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let before { Text(before).typeRole(.number) }
                Text(number).font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                if let after { Text(after).typeRole(.number) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill((type ?? .normal).stageFill)
                .stroke(.white.opacity(0.6), lineWidth: 1.5)
        }
    }
}

/// What came of the answer: a mark, a line, and after a miss a line or two under it. On a card, so that the mark's color can be seen on any stage.
struct VerdictTile: View {
    let verdict: DrillVerdict
    let isRight: Bool
    @Environment(\.dynamicTypeSize) private var type

    /// Three lines, one size for the two small ones.
    private var isTight: Bool { verdict.details.count > 1 && !type.isAccessibilitySize }

    var body: some View {
        HStack(spacing: Spacing.m) {
            if !type.isAccessibilitySize { VerdictMark(isRight ? .met : .missed, size: 34, draws: hasMotion) }
            VStack(alignment: .leading, spacing: 2) {
                Text(verdict.headline).typeRole(isRight ? .question : .figure).foregroundStyle(.ink).lineLimit(type.isAccessibilitySize ? nil : 1)
                ForEach(verdict.details, id: \.self) { Text($0).typeRole(isTight ? .note : .detail).foregroundStyle(.inkSoft) }
            }
            .dynamicTypeSize(...(isTight ? DynamicTypeSize.large : .accessibility5))
            .lineLimit(type.isAccessibilitySize ? nil : isTight ? 1 : 2).minimumScaleFactor(type.isAccessibilitySize ? 1 : 0.55)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 80)
        .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.card).shadow(color: .black.opacity(0.22), radius: 12, y: 6) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(verdict.spoken(isRight: isRight))
        .accessibilityIdentifier("quiz.reveal")
    }
}

enum TileKind { case open, right, wrong, unused }

enum KeyLook {
    /// Under a stage.
    case key
    /// On one, clear or white. The white one is for what the screen is about.
    case onStage, onStageSolid
}

/// An answer. Its place never changes. Told apart by shape and mark before color: filled is right, hollow with an x is wrong.
struct DrillTile<Label: View>: View {
    let kind: TileKind
    var look = KeyLook.key
    /// The color of the key's side.
    var side = PokemonType.ghost.stageEnd
    /// As wide as the screen: the mark stands at the end of the line instead of in the corner.
    var isLow = false
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label.foregroundStyle(ink).opacity(kind == .unused ? 0.3 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: isLow ? .trailing : .topTrailing) {
                    if let mark { Image(systemName: mark).font(.system(size: 14, weight: .black)).foregroundStyle(ink).padding(11) }
                }
        }
        .buttonStyle(DrillTileStyle(kind: kind, look: look, side: side))
        .disabled(kind != .open)
        .modifier(AnswerMotion(kind: kind))
        .modifier(KeyRipple(isOn: kind == .open, isOnStage: look == .onStage))
        .zIndex(kind == .right ? 1 : 0)
        .accessibilityValue(kind == .right ? "Right answer" : kind == .wrong ? "Wrong" : "")
    }

    private var ink: Color {
        switch kind {
        case .open: look == .onStage ? .white : look == .onStageSolid ? .inkOnWhite : .ink
        case .right: .onGain
        case .wrong, .unused: .ink
        }
    }

    private var mark: String? { kind == .right ? "checkmark" : kind == .wrong ? "xmark" : nil }
}

/// The ring of a touch. Weak, because the key moves too, and turns green or dashed under it.
private struct KeyRipple: ViewModifier {
    let isOn, isOnStage: Bool
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        #if DEBUG
        let held = Harness.share("-rippleAt")
        content.tapRipple(isOnStage ? .white : .brand, strength: 0.6, isOn: isOn)
            .environment(\.effectProgress, held).environment(\.effectForm, held == nil ? .automatic : .moving)
        #else
        content.tapRipple(isOnStage ? .white : .brand, strength: 0.6, isOn: isOn)
        #endif
    }
}

/// The right answer jumps, a wrong one shakes its head. Outside `DrillTile`, so that the closures do not carry its generic type.
private struct AnswerMotion: ViewModifier {
    let kind: TileKind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Pose { var scale = 1.0, x = 0.0 }

    func body(content: Content) -> some View {
        let moves = hasMotion && !reduceMotion
        return content.keyframeAnimator(initialValue: Pose(), trigger: kind) { view, pose in
            view.scaleEffect(pose.scale).offset(x: pose.x)
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                CubicKeyframe(moves && kind == .right ? 1.07 : 1, duration: 0.09)
                SpringKeyframe(1, duration: 0.25, spring: .bouncy)
            }
            KeyframeTrack(\.x) {
                CubicKeyframe(moves && kind == .wrong ? -7 : 0, duration: 0.06)
                CubicKeyframe(moves && kind == .wrong ? 6 : 0, duration: 0.08)
                CubicKeyframe(0, duration: 0.09)
            }
        }
    }
}

/// A key: a face on a side. It gives way within a frame, and comes back with a little spring.
private struct DrillTileStyle: ButtonStyle {
    let kind: TileKind
    let look: KeyLook
    let side: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var height: CGFloat { 5 }

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        return configuration.label
            .offset(y: hasSide ? isDown ? 1.5 : -2.5 : 0)
            .background { shape(isDown) }
            .contentShape(.rect)
            .scaleEffect(isDown && !hasSide && !reduceMotion ? 0.97 : 1)
            .animation(isDown || reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.4), value: isDown)
    }

    private var hasSide: Bool { kind == .right || kind == .open && look != .onStage }

    @ViewBuilder private func shape(_ isDown: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        switch kind {
        case .open where look == .onStage: shape.fill(.white.opacity(isDown ? 0.34 : 0.18)).stroke(.white.opacity(0.6), lineWidth: 1.5)
        case .open: key(shape, face: look == .onStageSolid ? .white : .key, side: look == .onStageSolid ? .white.mix(with: .black, by: 0.35) : side, isDown)
        case .right: key(shape, face: .gain, side: .gain.mix(with: .black, by: 0.4), false)
        case .wrong: shape.strokeBorder(.loss, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        case .unused: Color.clear
        }
    }

    private func key(_ shape: RoundedRectangle, face: Color, side: Color, _ isDown: Bool) -> some View {
        ZStack {
            shape.fill(side).padding(.top, height).shadow(color: .black.opacity(0.16), radius: isDown ? 3 : 8, y: isDown ? 1 : 4)
            shape.fill(face)
                .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(kind == .right ? 0.45 : 0.7), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                .padding(.top, isDown ? 4 : 0).padding(.bottom, isDown ? 1 : height)
        }
    }
}

/// The lower half of the screen as one key, in the color of the move to call. It judges the moment the finger comes down, not when it lifts.
///
/// It counts down to the first fast move and then lights up. From then on it shows only that each fast move has finished, with a pulse that is
/// the same for all of them: nothing on it may tell when the move is ready.
struct LivePad: View {
    let run: RoundRun
    let move: PokemonType
    let action: (Date) -> Void
    @State private var isDown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // After the tap it stays as it was, until the color covers it.
        TimelineView(.animation(paused: !run.isAsking || run.frozenTurns != nil)) { time in
            Face(move: move, beat: run.beat(at: time.date), pulse: run.sinceLanding(at: time.date).map { $0 / 0.35 }, isDown: isDown || !run.isAsking)
        }
        .animation(isDown ? nil : .spring(duration: 0.3, bounce: 0.3), value: isDown)
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
            guard !isDown else { return }  // the finger only moved
            isDown = true
            action(touch.time)
        }.onEnded { _ in isDown = false })
        .allowsHitTesting(run.isAsking)
        .accessibilityElement()
        .accessibilityLabel(Self.label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("quiz.pad")
    }

    /// What it does, at any time: nothing on it may say that now is the moment.
    static let label = "Call it"

    private struct Face: View {
        let move: PokemonType
        let beat: Int?
        /// Since the last fast move finished, 1 when it is over.
        let pulse: Double?
        let isDown: Bool

        var body: some View {
            PadKey(move: move, isLit: beat == nil, isDown: isDown) {
                if let pulse, pulse < 1 {
                    RoundedRectangle(cornerRadius: Radius.stage - 12 * (1 - pulse), style: .continuous).inset(by: 1).stroke(.white.opacity(0.6 * (1 - pulse)), lineWidth: 3 + 5 * (1 - pulse))
                        .padding(48 * (1 - pulse))
                }
                if let beat {
                    VStack(spacing: 0) {
                        Text("\(beat)").font(.system(size: 130, weight: .black, design: .rounded)).monospacedDigit().contentTransition(.identity)
                        Text("Get ready").typeRole(.section)
                    }
                } else {
                    VStack(spacing: Spacing.m) {
                        Image(systemName: move.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 118, height: 112)
                        Text(LivePad.label).font(.system(size: 52, weight: .black, design: .rounded))
                    }
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                }
            }
        }
    }
}

/// The large key in the color of a move, up or pressed.
private struct PadKey<Content: View>: View {
    let move: PokemonType
    var isLit = true
    let isDown: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.stage, style: .continuous), height: CGFloat = 9
        ZStack {
            shape.fill(move.stageEnd.mix(with: .black, by: 0.45)).padding(.top, height).shadow(color: .black.opacity(0.35), radius: isDown ? 6 : 16, y: isDown ? 2 : 9)
            ZStack {
                shape.fill(LinearGradient(colors: [move.flood, move.floodDepth], startPoint: .top, endPoint: .bottom))
                // Light from above.
                shape.fill(RadialGradient(colors: [.white.opacity(0.3), .white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.1), startRadius: 0, endRadius: 260)).opacity(isLit ? 1 : 0)
                shape.fill(.black.opacity(isLit ? 0 : 0.42))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 2.5).opacity(isLit ? 1 : 0.4)
                content
            }
            .foregroundStyle(.white)
            .padding(.top, isDown ? 6 : 0).padding(.bottom, isDown ? 3 : height)
        }
    }
}

/// What the pad becomes after a right call: still pressed, in the color of the move, with what the player counted.
struct CallKey: View {
    let question: CallQuestion

    var body: some View {
        PadKey(move: question.type, isDown: true) {
            VStack(spacing: Spacing.xs) {
                Image(systemName: "checkmark").resizable().scaledToFit().fontWeight(.black).frame(width: 96, height: 84).padding(.bottom, Spacing.m)
                Text(question.keyText).font(.system(size: 44, weight: .black, design: .rounded))
                Text(question.energyText).typeRole(.figure)
            }
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, Spacing.xl)
        }
    }
}

extension CallQuestion {
    /// Of the move to call.
    var type: PokemonType { charged.type ?? opponent.types[0] }
}

/// What stands on the color after a right call.
///
/// Behind the words is the symbol of the move's type once more, large and faint, and on Steel two bands of light, which move on while the color stands.
struct FloodWords: View {
    let question: CallQuestion
    let isDrifting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        words.frame(maxWidth: .infinity, maxHeight: .infinity).background { depth.accessibilityHidden(true) }
    }

    private var depth: some View {
        ZStack {
            Image(systemName: question.type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 420, height: 420)
                .foregroundStyle(.white.opacity(PokemonType.floodSymbolShare)).rotationEffect(.degrees(12)).offset(x: 110, y: -40)
            if question.type == .steel {
                LightBands(shift: isDrifting && !reduceMotion && hasMotion ? 60 : 0).fill(.white.opacity(PokemonType.floodBandShare))
                    .animation(hasMotion && !reduceMotion ? .easeOut(duration: 0.9) : nil, value: isDrifting)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
    }

    private var words: some View {
        VStack(spacing: 6) {
            Image(systemName: question.type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 140, height: 124).padding(.bottom, Spacing.l)
            Text(question.charged.name).font(.system(size: 50, weight: .black, design: .rounded)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
            HStack(spacing: Spacing.s) {
                Image(systemName: "checkmark.circle.fill")
                Text(question.floodText)
            }
            .typeRole(.section)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Spacing.xl).padding(.bottom, 60)
    }
}

/// Two bands of light on metal, 70 and 24 points wide, that lean by 26 degrees.
private struct LightBands: Shape {
    var shift: Double
    var animatableData: Double {
        get { shift }
        set { shift = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let tilt = tan(26 * Double.pi / 180), wider = 1 / cos(26 * Double.pi / 180)
        return Path { path in
            for (start, width) in [(-0.05 * rect.width, 70 * wider), (-0.05 * rect.width + 104 * wider, 24 * wider)] {
                let low = start + shift, high = low + rect.height * tilt
                path.addLines([CGPoint(x: low, y: rect.maxY), CGPoint(x: high, y: rect.minY), CGPoint(x: high + width, y: rect.minY), CGPoint(x: low + width, y: rect.maxY)])
                path.closeSubpath()
            }
        }
    }
}

/// After a miss, around the moment to call: before the move was ready, when it became ready, and after. The player's tap is marked, or that there was none.
struct CallMoments: View {
    let question: CallQuestion
    /// Nil if the player asked to be shown.
    let given: Int?

    var body: some View {
        HStack(spacing: Spacing.s) {
            ForEach(question.moments(given: given), id: \.moves) { moment in
                VStack(spacing: Spacing.s) {
                    Text(moment.movesText).typeRole(.rowName).opacity(0.9)
                    Text("\(moment.energy)").font(.system(size: 62, weight: .black, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(height: 66)
                    Text(moment.stateText).typeRole(.rowName)
                    Label(moment.givenText ?? " ", systemImage: moment.isReady ? "hand.raised.slash.fill" : "hand.tap.fill").typeRole(.chip).labelStyle(.titleAndIcon).padding(.top, Spacing.s).opacity(moment.isGiven ? 1 : 0)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(moment.isOnTime ? .inkOnWhite : .white)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    if moment.isOnTime {
                        shape.fill(.white)
                    } else if moment.isGiven {
                        shape.fill(.white.opacity(0.1))
                        shape.strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    } else {
                        shape.fill(.white.opacity(0.12))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(moment.spoken)
            }
        }
    }
}

/// The end of a list that scrolls: more text fades out instead of being cut in half. What is in the list ends with as much space.
struct FadesOut: ViewModifier {
    static let height: CGFloat = 36

    func body(content: Content) -> some View {
        // Not over the top, where the colors of the screen reach under the clock.
        content.mask { VStack(spacing: 0) { Rectangle().padding(.top, -400); LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.height) } }
    }
}

extension View { func fadesOut() -> some View { modifier(FadesOut()) } }

/// One of several slanted bands that fill the width between them.
struct Band: Shape {
    let index: Int
    let count: Int
    /// How far it leans, as a share of the height.
    let slope: Double
    /// Only the line on top of it.
    var isTop = false

    func path(in rect: CGRect) -> Path {
        // A little wider, so that no seam shows.
        let left = Self.left(index, count, slope, rect), right = Self.left(index + 1, count, slope, rect) + 1, lean = rect.height * slope
        return Path { path in
            path.move(to: CGPoint(x: left + lean, y: rect.minY))
            path.addLine(to: CGPoint(x: right + lean, y: rect.minY))
            guard !isTop else { return }
            path.addLine(to: CGPoint(x: right, y: rect.maxY))
            path.addLine(to: CGPoint(x: left, y: rect.maxY))
            path.closeSubpath()
        }
    }

    /// The middle of the part that is in sight, at a height, with half of its width there.
    static func middle(_ index: Int, _ count: Int, _ slope: Double, _ size: CGSize, y: CGFloat) -> (x: CGFloat, half: CGFloat) {
        let rect = CGRect(origin: .zero, size: size), lean = (size.height - y) * slope
        let from = max(left(index, count, slope, rect) + lean, 0), to = min(left(index + 1, count, slope, rect) + lean, size.width)
        return ((from + to) / 2, (to - from) / 2)
    }

    /// Where it begins at the bottom. The first starts out of sight, so that its slanted side does not show.
    private static func left(_ index: Int, _ count: Int, _ slope: Double, _ rect: CGRect) -> CGFloat {
        let lean = rect.height * slope
        return index == 0 ? -lean : index == count ? rect.width : rect.width * CGFloat(index) / CGFloat(count) - lean / 2
    }

    /// The line between a band and the one before it.
    struct Edge: Shape {
        let index: Int
        let count: Int
        let slope: Double

        func path(in rect: CGRect) -> Path {
            let x = Band.left(index, count, slope, rect)
            return Path { path in
                path.move(to: CGPoint(x: x + rect.height * slope, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
        }
    }
}

/// The three of a team side by side in slanted bands of their colors: the first type's, with a corner of the second's.
struct TeamBands: View {
    let team: [Opponent]
    let slope: Double
    /// Of the corner at most.
    var cornerSize: CGFloat = 46
    /// After a round, those against whom all was right: they have a gold line on top, and the others are a little darker.
    var perfect: [Bool]?

    var body: some View {
        ZStack {
            ForEach(team.indices, id: \.self) { index in
                let types = team[index].types, band = Band(index: index, count: team.count, slope: slope)
                band.fill(LinearGradient.band(types.first ?? .normal))
                if types.count > 1 { Corner(index: index, count: team.count, slope: slope, size: cornerSize).fill(types[1].stageFill) }
                if let perfect, !perfect[index] { band.fill(.black.opacity(0.25)) }
            }
            ForEach(1..<max(team.count, 2), id: \.self) { index in
                if index < team.count { Band.Edge(index: index, count: team.count, slope: slope).stroke(.white.opacity(0.85), lineWidth: 2) }
            }
            ForEach(team.indices.filter { perfect?[$0] == true }, id: \.self) { index in
                Band(index: index, count: team.count, slope: slope, isTop: true).stroke(.gold, lineWidth: 5)  // half of it is cut off
            }
        }
        .accessibilityHidden(true)
    }

    /// At the lower right of a band, cut off at 45 degrees as on a small tile.
    private struct Corner: Shape {
        let index, count: Int
        let slope: Double
        let size: CGFloat

        func path(in rect: CGRect) -> Path {
            let (middle, half) = Band.middle(index, count, slope, rect.size, y: rect.height), right = middle + half, size = min(rect.height * 0.3, size)
            // The side leans too, so the cut meets it a little further out.
            let up = size / (1 + slope)
            return Path { path in
                path.move(to: CGPoint(x: right - size, y: rect.maxY))
                path.addLine(to: CGPoint(x: right + (index == count - 1 ? 0 : up * slope), y: rect.maxY - (index == count - 1 ? size : up)))
                path.addLine(to: CGPoint(x: right + 1, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// Puts one view for each band of a `TeamBands` into the middle of it, at a height.
struct InBands: Layout {
    let slope: Double
    /// Of the middles of the views, as a share of the height.
    let y: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, view) in subviews.enumerated() {
            let (x, half) = Band.middle(index, subviews.count, slope, bounds.size, y: bounds.height * y)
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + bounds.height * y), anchor: .center, proposal: ProposedViewSize(width: half * 2 - 20, height: nil))
        }
    }
}

/// The names of the three in one size: the largest in which all of them fit, with what makes them special under them.
struct TeamNames: View {
    let team: [Opponent]
    let slope: Double
    let y: Double

    var body: some View {
        GeometryReader { geometry in
            let names = team.map { SplitName($0.name) }
            let size = names.enumerated().map { index, name -> CGFloat in
                let room = Band.middle(index, team.count, slope, geometry.size, y: geometry.size.height * y).half * 2 - 20
                let font = UIFont.systemFont(ofSize: 17, weight: .bold), width = (name.name as NSString).size(withAttributes: [.font: font]).width * 1.04  // rounded letters are wider
                return min(17, 17 * room / width)
            }.min() ?? 17
            InBands(slope: slope, y: y) {
                ForEach(team.indices, id: \.self) { index in
                    VStack(spacing: 0) {
                        Text(names[index].name).font(.system(size: max(size, 13), weight: .bold, design: .rounded))
                        if names.contains(where: { $0.form != nil }) { Text(names[index].form ?? " ").font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.92) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }
}
