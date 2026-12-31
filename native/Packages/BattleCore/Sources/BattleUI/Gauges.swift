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
