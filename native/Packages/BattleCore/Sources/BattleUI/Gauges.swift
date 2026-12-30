import BattleCore
import SwiftUI

/// A share of a whole as a ring, with something in the middle. Fills when it appears.
public struct Ring<Center: View>: View {
    let share: Double
    let tint: Color
    let line: CGFloat
    let center: Center
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ share: Double, tint: Color, line: CGFloat = 8, @ViewBuilder center: () -> Center) {
        (self.share, self.tint, self.line, self.center) = (share, tint, line, center())
    }

    public var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: line)  // on a hero card, also a golden one
            Circle().trim(from: 0, to: reduceMotion ? share : shown).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(share > 0 ? 1 : 0)  // the round end would be a dot
            center
        }
        .padding(line / 2)
        .onAppear { withAnimation(.easeOut(duration: 0.6)) { shown = share } }
        .onChange(of: share) { withAnimation(Motion.settle) { shown = share } }
    }
}

/// The streak as a flame that is lit while it lasts.
public struct StreakBadge: View {
    let count: Int
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ count: Int, label: String) { (self.count, self.label) = (count, label) }

    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: count > 0 ? "flame.fill" : "flame")
                .symbolEffect(.bounce, options: .speed(1.4), value: reduceMotion ? 0 : count)
            Text(label).contentTransition(.numericText(value: Double(count)))
        }
        .typeRole(.chip)
        .foregroundStyle(count > 0 ? Color.onGold : .inkSoft)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(count > 0 ? AnyShapeStyle(Color.gold) : AnyShapeStyle(Color.well), in: .capsule)
    }
}

/// Energy filling up to what a move costs, one fast move after the other. Empty, and without the mark, until shown.
public struct EnergyMeter: View {
    let charge: EnergyCharge
    let isShown: Bool
    let height: CGFloat
    let isAnimated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ charge: EnergyCharge, isShown: Bool, height: CGFloat = 20, isAnimated: Bool = true) {
        (self.charge, self.isShown, self.height, self.isAnimated) = (charge, isShown, height, isAnimated)
    }

    public var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / Double(max(charge.total, 1))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.35, style: .continuous).fill(.well)
                if charge.start > 0 {
                    // Left over: hatched, because no move of this round made it.
                    Hatch().stroke(.goldInk, lineWidth: 1.5).frame(width: unit * Double(charge.start)).clipped().opacity(isShown ? 1 : 0)
                }
                ForEach(0..<charge.moves, id: \.self) { index in
                    RoundedRectangle(cornerRadius: min(height * 0.25, 5), style: .continuous).fill(.gold)
                        .stroke(.goldInk, lineWidth: 1)
                        .frame(width: max(unit * Double(charge.gain) - 2, 1), height: height - 4)
                        .scaleEffect(isShown ? 1 : 0.4)
                        .offset(x: unit * Double(charge.start + index * charge.gain) + 1)
                        .opacity(isShown ? 1 : 0)
                        .animation(reduceMotion || !isShown || !isAnimated ? nil : .spring(duration: 0.25, bounce: 0.35).delay(0.5 * Double(index) / Double(charge.moves)), value: isShown)
                }
                Capsule().fill(.ink).frame(width: 3, height: height + 8)
                    .offset(x: min(unit * Double(charge.cost), geometry.size.width - 3))
                    .opacity(isShown ? 1 : 0)
            }
            .frame(height: height)
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: height * 0.35).inset(by: -4))
        .accessibilityHidden(true)
    }
}

/// Sparks that fly out from the middle, once, each time `trigger` changes. Nothing under Reduce Motion.
public struct Burst<Trigger: Equatable>: View {
    let trigger: Trigger
    let isOnHero: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static var count: Int { 14 }

    /// - Parameter isOnHero: On a hero card, where the brand color would look like dirt.
    public init(_ trigger: Trigger, isOnHero: Bool = false) { (self.trigger, self.isOnHero) = (trigger, isOnHero) }

    public var body: some View {
        if !reduceMotion {
            ZStack {
                // On a hero card, words stand below.
                ForEach((0..<Self.count).filter { !isOnHero || abs($0 - Self.count / 2) > 1 }, id: \.self) { index in
                    Capsule().fill(index.isMultiple(of: 3) ? isOnHero ? .white : .brand : .gold).frame(width: 5, height: 13)
                        .keyframeAnimator(initialValue: Spark(), trigger: trigger) { view, spark in
                            view.offset(y: -spark.distance).opacity(spark.opacity)
                        } keyframes: { _ in
                            KeyframeTrack(\.distance) {
                                MoveKeyframe(16)
                                SpringKeyframe(index.isMultiple(of: 2) ? 92 : 66, duration: 0.6, spring: .smooth)
                            }
                            KeyframeTrack(\.opacity) {
                                MoveKeyframe(1)
                                LinearKeyframe(1, duration: 0.3)
                                LinearKeyframe(0, duration: 0.3)
                            }
                        }
                        .rotationEffect(.degrees(360 / Double(Self.count) * Double(index)))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Outside `Burst`, so that its key paths do not carry the generic type into the keyframe closures.
private struct Spark {
    var distance = 0.0
    var opacity = 0.0
}
