import BattleCore
import BattleUI
import SwiftUI

// What a round is made of. Everything here stands on the stage, in white, unless it says otherwise.

/// What is behind a question: the opponent's types, or the colors of the timing drill.
struct StageLook: Equatable {
    let id: String
    let gradient: LinearGradient
    let symbol: String

    init(_ opponent: Opponent?) {
        id = opponent?.id.rawValue ?? "timing"
        gradient = opponent.map { .hero($0.types) } ?? .timing
        symbol = opponent.map { ($0.types.first ?? .normal).symbol } ?? "timer"
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// The opponent's colors behind the upper part of the screen. Another opponent's sweep across it.
struct Stage: View {
    let look: StageLook
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            StageShape(look: look).id(look.id)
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

    var body: some View {
        Rectangle().fill(look.gradient)
            .overlay(alignment: .topTrailing) {
                // Wide symbols are no wider than the others, so that they do not run under the question.
                Image(systemName: look.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 250, height: 250)
                    .foregroundStyle(.white.opacity(0.11))
                    // Fades out to the left, where the words are.
                    .mask { LinearGradient(colors: [.black.opacity(0.1), .black], startPoint: .leading, endPoint: .trailing) }
                    .rotationEffect(.degrees(-12)).offset(x: 62, y: 72)
            }
            .overlay {
                // Shade behind the clock, so that the system writes it in white on every type.
                LinearGradient(stops: [.init(color: .black.opacity(0.22), location: 0), .init(color: .clear, location: 0.3)], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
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
/// a dot is missed and right when it came back.
struct Ticks: View {
    let round: Round
    /// On the last screen no question is the current one.
    var isOver = false
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: size * 0.8) {
            ForEach(0...(round.slots.last?.opponent ?? 0), id: \.self) { place in
                HStack(spacing: size * 0.3) {
                    ForEach(round.slots.indices.filter { round.slots[$0].opponent == place }, id: \.self) { index in
                        mark(round.slots[index].outcome, isCurrent: !isOver && index == round.current)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isOver ? "" : "Question \(round.current + 1) of \(round.slots.count)")
        .accessibilityHidden(isOver)
    }

    private func mark(_ outcome: Round.Outcome?, isCurrent: Bool) -> some View {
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

/// Which attack flies into which types: the picture of the first question. The factors come in with the answer.
struct ReadPicture: View {
    let question: ReadQuestion
    let isRevealed: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            cell(question.attack, factor: nil)
                .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(question.attack.flood).stroke(.white.opacity(0.85), lineWidth: 2) }
            Image(systemName: "arrow.right").font(.system(size: 24, weight: .heavy))
            HStack(spacing: Spacing.s) {
                ForEach(question.opponent.types, id: \.self) { type in
                    cell(type, factor: isRevealed ? question.factorText(for: type) : nil)
                        .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(type.fill).stroke(.white.opacity(0.45), lineWidth: 1) }
                }
            }
        }
        .accessibilityHidden(true)  // the words name them all
    }

    /// Large while asking; the factors make it small.
    private func cell(_ type: PokemonType, factor: String?) -> some View {
        let isLarge = !isRevealed
        return VStack(spacing: isLarge ? 10 : 3) {
            Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold)
                .frame(maxWidth: isLarge ? 64 : 26, maxHeight: isLarge ? 64 : factor == nil ? 34 : 22)
            Text(type.name).typeRole(isLarge ? .rowName : .chip).lineLimit(1).minimumScaleFactor(0.7)
            if let factor { Text(factor).typeRole(.figure).lineLimit(1).minimumScaleFactor(0.7).transition(.scale(scale: 0.5).combined(with: .opacity)) }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The moves of a question as cards in the colors of their types: which one charges which, or both players' in the timing drill.
struct MoveRow: View {
    let question: DrillQuestion
    /// The charged moves whose energy is given.
    let withEnergy: [ChargedMove]

    var body: some View {
        HStack(spacing: Spacing.s) {
            if case .timing(let timing) = question {
                card(timing.yours.name, type: timing.yours.type, over: "You", under: timing.yours.turnsText, isLow: true)
                card(timing.theirs.name, type: timing.theirs.type, over: "They", under: timing.theirs.turnsText, isLow: true)
            } else if let fast = question.opponent?.fast {
                card(fast.name, type: fast.type, under: withEnergy.isEmpty ? nil : fast.gainText)
                Image(systemName: "arrow.right").font(.system(size: 20, weight: .heavy))
                ForEach(question.charged, id: \.id) { move in card(move.name, type: move.type, under: withEnergy.contains(move) ? move.costText : nil) }
            }
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)  // the question names them, and their energies
    }

    private func card(_ name: String, type: PokemonType?, over: String? = nil, under: String?, isLow: Bool = false) -> some View {
        VStack(spacing: 3) {
            if let over {
                Text(over).typeRole(.note).opacity(0.9)
            } else {
                Image(systemName: (type ?? .normal).symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 26, height: 24)
            }
            Text(name).typeRole(.number).multilineTextAlignment(.center).lineLimit(isLow ? 1 : 2).minimumScaleFactor(0.65)
            if let under { Text(under).typeRole(.note).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill((type ?? .normal).fill)
                .stroke(.white.opacity(0.8), lineWidth: 1.5)
        }
    }
}

/// What came of the answer: a mark, a line, and a line or two under it. On a card, so that the mark's color can be seen on any stage.
struct VerdictTile: View {
    let verdict: DrillVerdict
    let isRight: Bool
    /// In the place of the live pad, which is much taller.
    var isTall = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Group { if isTall { tall } else { wide } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(verdict.spoken(isRight: isRight))
            .accessibilityIdentifier("quiz.reveal")
    }

    private var tall: some View {
        VStack(spacing: Spacing.m) {
            VerdictMark(isRight ? .met : .missed, size: 76, draws: hasMotion)
            Text(verdict.headline).typeRole(.hero).foregroundStyle(.ink).lineLimit(3).padding(.top, Spacing.s)
            ForEach(verdict.details, id: \.self) { Text($0).typeRole(.rowName).foregroundStyle(.inkSoft).lineLimit(2) }
        }
        .multilineTextAlignment(.center).minimumScaleFactor(0.7)
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RoundedRectangle(cornerRadius: Radius.stage, style: .continuous).fill(.card).shadow(color: .black.opacity(0.22), radius: 12, y: 6) }
    }

    private var wide: some View {
        HStack(spacing: Spacing.m) {
            if !type.isAccessibilitySize { VerdictMark(isRight ? .met : .missed, size: 34, draws: hasMotion) }
            VStack(alignment: .leading, spacing: 2) {
                Text(verdict.headline).typeRole(.figure).foregroundStyle(.ink).lineLimit(type.isAccessibilitySize ? nil : 1)
                ForEach(verdict.details, id: \.self) { Text($0).typeRole(.detail).foregroundStyle(.inkSoft) }
            }
            .lineLimit(type.isAccessibilitySize ? nil : 2).minimumScaleFactor(type.isAccessibilitySize ? 1 : 0.55)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 84)
        .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.card).shadow(color: .black.opacity(0.22), radius: 12, y: 6) }
    }
}

enum TileKind { case open, right, wrong, unused }

/// An answer. Its place never changes. Told apart by shape and mark before color: filled is right, hollow with an x is wrong.
struct DrillTile<Label: View>: View {
    let kind: TileKind
    /// Of a stage, instead of standing under it.
    var isOnStage = false
    /// As wide as the screen: the mark stands at the end of the line instead of in the corner.
    var isLow = false
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label.foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: isLow ? .trailing : .topTrailing) {
                    if let mark { Image(systemName: mark).font(.system(size: 14, weight: .black)).foregroundStyle(ink).padding(11) }
                }
        }
        .buttonStyle(DrillTileStyle(kind: kind, isOnStage: isOnStage))
        .disabled(kind != .open)
        .modifier(AnswerMotion(kind: kind))
        .zIndex(kind == .right ? 1 : 0)
        .accessibilityValue(kind == .right ? "Right answer" : kind == .wrong ? "Wrong" : "")
    }

    private var ink: Color {
        switch kind {
        case .open: isOnStage ? .white : .ink
        case .right: .onGain
        case .wrong: .ink
        case .unused: .inkSoft
        }
    }

    private var mark: String? { kind == .right ? "checkmark" : kind == .wrong ? "xmark" : nil }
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

/// Gives way within a frame, and comes back with a little spring.
private struct DrillTileStyle: ButtonStyle {
    let kind: TileKind
    let isOnStage: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        return configuration.label
            .background { shape(isPressed) }
            .contentShape(.rect)
            .scaleEffect(isPressed && !reduceMotion ? 0.96 : 1)
            .animation(isPressed || reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.4), value: isPressed)
    }

    @ViewBuilder private func shape(_ isPressed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        switch kind {
        case .open where isOnStage: shape.fill(.white.opacity(isPressed ? 0.34 : 0.18)).stroke(.white.opacity(0.6), lineWidth: 1.5)
        case .open:
            shape.fill(.card).stroke(isPressed ? Color.brand : .hairline, lineWidth: isPressed ? 2.5 : 1)
                .shadow(color: .black.opacity(isPressed ? 0.04 : 0.1), radius: isPressed ? 2 : 8, y: isPressed ? 1 : 4)
        case .right: shape.fill(.gain).shadow(color: .black.opacity(0.18), radius: 10, y: 5)
        case .wrong: shape.strokeBorder(.loss, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        case .unused: shape.fill(.card.opacity(0.55))
        }
    }
}

/// The lower half of the screen as one key. It judges the moment the finger comes down, not when it lifts.
struct LivePad: View {
    let isOpen: Bool
    let action: (Date) -> Void
    @State private var isDown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.stage, style: .continuous)
        Text("Ready").typeRole(.display)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                shape.fill(LinearGradient(colors: [.white.opacity(isDown ? 0.42 : 0.26), .white.opacity(isDown ? 0.3 : 0.1)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(.white.opacity(isDown ? 1 : 0.75), lineWidth: isDown ? 4 : 2)
            }
            .scaleEffect(isDown && !reduceMotion ? 0.97 : 1)
            .animation(isDown ? nil : .spring(duration: 0.3, bounce: 0.3), value: isDown)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
                guard !isDown else { return }  // the finger only moved
                isDown = true
                action(touch.time)
            }.onEnded { _ in isDown = false })
            .opacity(isOpen ? 1 : 0)
            .allowsHitTesting(isOpen)
            .accessibilityElement()
            .accessibilityLabel("Ready")
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(!isOpen)
            .accessibilityIdentifier("quiz.pad")
    }
}

/// The color of the charged move runs over the whole screen from the line that was reached, with its name, and drains away.
struct FloodLayer: View {
    let question: CallQuestion
    let flood: RoundRun.Flood
    /// Where it starts.
    let origin: CGPoint
    /// Fades in and out in place.
    let isStill: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, reach = hypot(max(origin.x, size.width - origin.x), max(origin.y, size.height - origin.y)) + 20
            let type = question.charged.type ?? question.opponent.types[0]
            ZStack {
                Circle().fill(RadialGradient(colors: [type.flood, type.flood, type.fill], center: .center, startRadius: 0, endRadius: reach))
                    .stroke(.white.opacity(0.9), lineWidth: flood == .none ? 10 : 0)
                    .frame(width: reach * 2, height: reach * 2)
                    .overlay {
                        // Waves, away from the line. Only darker, so that the words keep their contrast.
                        ForEach(1..<6) { wave in
                            let radius = reach * 2 * CGFloat(wave) / 6
                            Circle().strokeBorder(.black.opacity(0.11), lineWidth: reach / 12).frame(width: radius, height: radius)
                        }
                    }
                    .scaleEffect(isStill || flood != .none ? 1 : 0.01)
                    .position(origin)
                VStack(spacing: 6) {
                    Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 120, height: 96).padding(.bottom, Spacing.l)
                    Text(question.charged.name).typeRole(.display).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    Text(question.countText).typeRole(.section)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.xl)
                .scaleEffect(isStill || flood != .none ? 1 : 0.7)
                .position(x: size.width / 2, y: size.height * 0.45)
            }
            .mask(alignment: .bottom) {
                // It runs out at the bottom.
                Rectangle().frame(height: !isStill && flood == .drained ? 0 : size.height)
            }
            .opacity(flood == .none || isStill && flood == .drained ? 0 : 1)
        }
        .animation(hasMotion && flood != .none ? flood == .full ? .easeOut(duration: isStill ? 0.25 : 0.35) : .easeInOut(duration: 0.35) : nil, value: flood)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One of several slanted bands that fill the width between them.
struct Band: Shape {
    let index: Int
    let count: Int
    /// How far it leans, as a share of the height.
    let slope: Double

    func path(in rect: CGRect) -> Path {
        // A little wider, so that no seam shows.
        let left = Self.left(index, count, slope, rect), right = Self.left(index + 1, count, slope, rect) + 1, lean = rect.height * slope
        return Path { path in
            path.move(to: CGPoint(x: left + lean, y: rect.minY))
            path.addLine(to: CGPoint(x: right + lean, y: rect.minY))
            path.addLine(to: CGPoint(x: right, y: rect.maxY))
            path.addLine(to: CGPoint(x: left, y: rect.maxY))
            path.closeSubpath()
        }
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
