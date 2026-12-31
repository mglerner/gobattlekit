import BattleUI
import SwiftUI

extension View {
    /// Ready: a bright rim, and every few seconds a sheen that runs across. The rim is there in every form, so motion alone says nothing.
    ///
    ///     rail.glow(in: .rect(cornerRadius: 12), isOn: isReady)
    func glow(_ tint: Color = .white, in shape: some InsettableShape, isOn: Bool = true) -> some View {
        sheen(tint, isOn: isOn)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                    .shadow(color: tint.opacity(0.55), radius: 5)
                    .opacity(isOn ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
            }
    }

    /// Only the sheen. One for a whole wall of tiles, not one each: it lights what is there by how solid it is, so outlines stay faint.
    /// Without motion there is nothing to see.
    func sheen(_ tint: Color = .white, strength: Double = 0.45, isOn: Bool = true) -> some View { modifier(Sheen(tint: tint, strength: strength, isOn: isOn)) }
}

private struct Sheen: ViewModifier {
    let tint: Color
    let strength: Double
    let isOn: Bool
    @State private var start = Date.now
    @Environment(\.effectForm) private var form
    @Environment(\.effectProgress) private var held
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isMoving = isOn && form.isMoving(reduceMotion: reduceMotion), (tint, strength) = (tint, strength)
        TimelineView(Sweeps(start: start, isPaused: !isMoving || held != nil)) { time in
            let place = held ?? Sweeps.place(time.date.timeIntervalSince(start))
            content.compositingGroup().visualEffect { view, geometry in
                view.colorEffect(ShaderLibrary.sheen(.float2(geometry.size), .float(place), .color(tint), .float(strength)),
                                 isEnabled: isMoving && place > 0 && place < 1)
            }
        }
        .onChange(of: isOn) { start = .now }
    }
}

/// Frames while the light runs across, none while it rests.
private struct Sweeps: TimelineSchedule {
    static let period = 3.6, sweep = 1.2

    let start: Date
    let isPaused: Bool

    /// 0 to 1, and 1 until the next one.
    static func place(_ elapsed: Double) -> Double {
        let share = min(max(elapsed, 0).truncatingRemainder(dividingBy: period) / sweep, 1)
        return share * share * (3 - 2 * share)
    }

    func entries(from: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = from
        return AnyIterator {
            guard let now = next else { return nil }
            if isPaused {
                next = nil
            } else {
                let elapsed = max(now.timeIntervalSince(start), 0), rounds = (elapsed / Self.period).rounded(.down)
                // A little into the next one: what is left of a rest can be less than a Date can tell apart, and then this would never end.
                next = elapsed - rounds * Self.period > Self.sweep ? start.addingTimeInterval((rounds + 1) * Self.period + 0.001)
                    : now.addingTimeInterval(1.0 / (mode == .lowFrequency ? 1 : 60))
            }
            return now
        }
    }
}
