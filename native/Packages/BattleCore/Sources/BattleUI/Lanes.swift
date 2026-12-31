import BattleCore
import SwiftUI

/// Both players' fast moves on one time line, from a moment at which they begin together. White and gold, for a stage.
///
/// Before the answer it shows only the first move of each. After it, the first four of yours, a line at each good moment to throw, and
/// hatched after the line what is left of the opponent's move.
public struct Lanes: View {
    let question: TimingDrillQuestion
    let isRevealed: Bool
    let height: CGFloat
    let hasLabels: Bool
    let isAnimated: Bool
    @State private var isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - height: Of one lane.
    ///   - hasLabels: Whose lane it is, in front of it; with its move and its turns if the lanes are high enough for that.
    public init(_ question: TimingDrillQuestion, isRevealed: Bool, height: CGFloat = 32, hasLabels: Bool = true, isAnimated: Bool = false) {
        (self.question, self.isRevealed, self.height, self.hasLabels, self.isAnimated) = (question, isRevealed, height, hasLabels, isAnimated)
        _isShown = State(initialValue: !isAnimated)
    }

    private var yours: Int { question.yours.turns }
    private var theirs: Int { question.theirs.turns }
    private var mine: Int { TimingDrillQuestion.counts.upperBound }
    /// Up to the end of the opponent's move that is under way when the fourth of yours ends.
    private var turns: Int { (mine * yours + theirs - 1) / theirs * theirs }

    public var body: some View {
        HStack(spacing: Spacing.s) {
            if hasLabels {
                VStack(alignment: .leading, spacing: 6) {
                    label("You", question.yours)
                    label("They", question.theirs)
                }
                .frame(width: isTall ? 112 : nil, alignment: .leading)
            }
            GeometryReader { geometry in lanes(geometry.size.width) }.frame(height: 2 * height + 6)
        }
        .padding(.top, isTall ? 20 : 0)  // for the tags over the lines
        .foregroundStyle(.white)
        .onAppear { isShown = true }
        .accessibilityHidden(true)  // the words say the same
    }

    private var isTall: Bool { height >= 48 }

    private func label(_ who: String, _ move: FastMove) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(who).typeRole(isTall ? .chip : .number).opacity(isTall ? 0.85 : 1)
            if isTall {
                HStack(spacing: 4) {
                    Image(systemName: (move.type ?? .normal).symbol).imageScale(.small)
                    Text(move.name).lineLimit(1).minimumScaleFactor(0.7)
                }
                .typeRole(.number)
                Text(move.turnsText).typeRole(.chip)
            }
        }
        .fixedSize(horizontal: !isTall, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.large)  // three lines in the height of a lane
        .frame(height: height)
    }

    private func lanes(_ width: CGFloat) -> some View {
        let unit = width / Double(turns)
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 6) {
                ForEach(0..<2) { _ in
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.26)).stroke(.white.opacity(0.22), lineWidth: 1).frame(height: height)
                }
            }
            ForEach(0..<(isRevealed ? mine : 1), id: \.self) { index in
                block(index * yours, yours, unit) { shape in
                    shape.fill(.gold)
                    shape.fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center))
                    if unit * Double(yours) > 16 { Text("\(index + 1)").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.onGold) }
                }
                .modifier(Landing(isShown: isShown || index == 0, animation: landing(index)))
            }
            ForEach(0..<(isRevealed ? turns / theirs : 1), id: \.self) { index in
                block(index * theirs, theirs, unit) { shape in
                    shape.fill(.white.opacity(0.28))
                    shape.strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                }
                .offset(y: height + 6)
                .modifier(Landing(isShown: isShown || index == 0, animation: landing(index * mine * theirs / turns)))
            }
            if isRevealed {
                ForEach(question.goodCounts, id: \.self) { count in
                    let left = question.turnsLeft(after: count)
                    block(count * yours, left, unit) { shape in Hatch().stroke(.white, lineWidth: 1.5).clipShape(shape) }
                        .offset(y: height + 6)
                        .opacity(isShown ? 1 : 0).animation(landing(mine), value: isShown)
                    Capsule().fill(.white).frame(width: 4, height: 2 * height + 16).shadow(color: .black.opacity(0.5), radius: 2)
                        .offset(x: unit * Double(count * yours) - 2, y: -5)
                        .opacity(isShown ? 1 : 0).animation(landing(mine), value: isShown)
                    if isTall {
                        Text("throw").typeRole(.chip).fixedSize().frame(width: 60).offset(x: unit * Double(count * yours) - 30, y: -23)
                            .opacity(isShown ? 1 : 0).animation(landing(mine), value: isShown)
                    }
                }
            }
        }
    }

    private func block(_ start: Int, _ length: Int, _ unit: CGFloat, @ViewBuilder _ content: (RoundedRectangle) -> some View) -> some View {
        ZStack { content(RoundedRectangle(cornerRadius: 6, style: .continuous)) }
            .frame(width: max(unit * Double(length) - 4, 0), height: height - 6)
            .offset(x: unit * Double(start) + 2, y: 3)
    }

    private func landing(_ index: Int) -> Animation? {
        guard isAnimated else { return nil }
        return reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.2, bounce: 0.3).delay(0.04 * Double(index))
    }

    private struct Landing: ViewModifier {
        let isShown: Bool
        let animation: Animation?
        func body(content: Content) -> some View { content.opacity(isShown ? 1 : 0).animation(animation, value: isShown) }
    }
}
