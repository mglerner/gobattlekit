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
            Circle().stroke(tint.opacity(0.2), lineWidth: line)
            Circle().trim(from: 0, to: reduceMotion ? share : shown).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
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

/// Sparks that fly out from the middle, once, each time `trigger` changes. Nothing under Reduce Motion.
public struct Burst<Trigger: Equatable>: View {
    let trigger: Trigger
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static var count: Int { 14 }

    public init(_ trigger: Trigger, tint: Color = .gold) { (self.trigger, self.tint) = (trigger, tint) }

    public var body: some View {
        if !reduceMotion {
            ZStack {
                ForEach(0..<Self.count, id: \.self) { index in
                    Capsule().fill(index.isMultiple(of: 3) ? .brand : tint).frame(width: 5, height: 13)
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
