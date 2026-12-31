import BattleUI
import SwiftUI

extension View {
    /// A ring of light and refraction that leaves the finger the moment it comes down and has crossed the view 0.35 s later. For an answer
    /// tile, around its button, whose taps it does not take. Not inside something that scrolls.
    ///
    ///     DrillTile(...).tapRipple(isOn: kind == .open)
    ///
    /// Without motion a tint that fades, in place.
    /// - Parameters:
    ///   - tint: Must differ from the surface: the brand color on a card, white on a stage.
    ///   - cornerRadius: Of the view, for the form without motion.
    func tapRipple(_ tint: Color = .brand, cornerRadius: CGFloat = Radius.card, strength: Double = 1, isOn: Bool = true) -> some View {
        modifier(TapRipple(tint: tint, cornerRadius: cornerRadius, strength: strength, isOn: isOn))
    }
}

private struct TapRipple: ViewModifier {
    static let duration = 0.35

    let tint: Color
    let cornerRadius: CGFloat
    let strength: Double
    let isOn: Bool
    @State private var touch: (place: CGPoint, start: Date)?
    /// The finger is down: what follows is the same touch.
    @GestureState private var isDown = false
    @Environment(\.effectForm) private var form
    @Environment(\.effectProgress) private var held
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = form.isMoving(reduceMotion: reduceMotion), (tint, strength) = (tint, strength)
        TimelineView(.animation(paused: touch == nil)) { time in
            let progress = held ?? touch.map { min(max(time.date.timeIntervalSince($0.start) / Self.duration, 0), 1) } ?? 1
            let place = touch?.place
            content
                .compositingGroup()  // as in Flood.swift
                .visualEffect { view, geometry in
                    // Held for a picture, there is no finger: a little off the middle.
                    let origin = place ?? CGPoint(x: geometry.size.width * 0.36, y: geometry.size.height * 0.62)
                    return view.layerEffect(ShaderLibrary.tapRipple(.float2(geometry.size), .float2(origin), .float(progress), .color(tint), .float(strength)),
                                            maxSampleOffset: CGSize(width: 6, height: 6), isEnabled: moves && progress > 0 && progress < 1)
                }
                .overlay {
                    if !moves, progress < 1 {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(tint.opacity(0.22 * strength * (1 - progress)))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isDown) { _, isDown, _ in isDown = true }.onChanged { drag in
            guard isOn, !isDown || touch?.place != drag.startLocation else { return }
            touch = (drag.startLocation, .now)
        })
        .task(id: touch?.start) {
            guard touch != nil else { return }
            try? await Task.sleep(for: .seconds(Self.duration + 0.05))
            if !Task.isCancelled { touch = nil }
        }
    }
}
