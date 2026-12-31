import SwiftUI

extension View {
    /// A color that spreads from a point over this view as a wave, bends and lights what it is about to reach, and settles to a plain
    /// fill. Give the view the whole screen. At progress 0 no shader runs.
    ///
    ///     stage.flood(type.fill, from: line, progress: isFull ? 1 : 0, isDraining: isOver) { MoveName() }
    ///         .animation(.easeOut(duration: 0.35), value: isFull)
    ///
    /// Shaders cannot draw UIKit views: none of a scroll view, a text field or a map in here.
    /// - Parameters:
    ///   - depth: The color far from the origin. The same as `color` or darker, so that words on it keep their contrast.
    ///   - origin: In this view's own coordinates. Animatable, so that the color can drain to another place.
    ///   - progress: 0 is nothing, 1 is all of it. Animatable. Without motion it is the opacity.
    ///   - isDraining: On the way back to 0: the same way, with a calmer edge, and the words go first. It makes no difference at 0 and at 1, so change it there.
    ///   - wave: Of one more wave, only darker, that runs out through the color while it is full: 0 to 1. Animatable on its own.
    ///   - strength: Of the edge, 0 to 1.
    ///   - words: On the color. They come and go with it.
    func flood(_ color: Color, depth: Color? = nil, from origin: CGPoint, progress: Double, isDraining: Bool = false, wave: Double = 0, strength: Double = 1,
               @ViewBuilder words: () -> some View = { EmptyView() }) -> some View {
        modifier(Flood(progress: progress, wave: wave, color: color, depth: depth ?? color.mix(with: .black, by: 0.22), origin: origin,
                       isDraining: isDraining, strength: strength, words: words()))
    }
}

private struct Flood<Words: View>: ViewModifier, Animatable {
    var progress, wave: Double
    let color, depth: Color
    var origin: CGPoint
    let isDraining: Bool
    let strength: Double
    let words: Words
    @Environment(\.effectForm) private var form
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, CGPoint.AnimatableData> {
        get { AnimatablePair(AnimatablePair(progress, wave), origin.animatableData) }
        set { (progress, wave, origin.animatableData) = (newValue.first.first, newValue.first.second, newValue.second) }
    }

    func body(content: Content) -> some View {
        let moves = form.isMoving(reduceMotion: reduceMotion), progress = min(max(progress, 0), 1)
        let (color, depth, origin, strength, calm, wave) = (color, depth, origin, strength, isDraining ? 1.0 : 0.0, wave)
        content
            .compositingGroup()  // or the shader runs once for every layer in here, and its light adds up
            .visualEffect { view, geometry in
                view.layerEffect(ShaderLibrary.flood(.float2(geometry.size), .float2(origin), .float(progress), .color(color), .color(depth),
                                                     .float(strength), .float(calm), .float(wave)),
                                 maxSampleOffset: CGSize(width: 18, height: 18), isEnabled: moves && progress > 0)
            }
            .overlay {
                if !moves, progress > 0 {
                    GeometryReader { geometry in
                        let size = geometry.size, reach = hypot(max(origin.x, size.width - origin.x), max(origin.y, size.height - origin.y))
                        Rectangle().fill(RadialGradient(colors: [color, depth], center: UnitPoint(x: origin.x / size.width, y: origin.y / size.height),
                                                        startRadius: 0, endRadius: reach))
                    }
                    .opacity(progress).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay {
                words.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .visualEffect { view, geometry in
                        view.colorEffect(ShaderLibrary.floodReveal(.float2(geometry.size), .float2(origin), .float(progress)), isEnabled: moves && progress < 1)
                    }
                    // Without motion after the words that were there have faded, not over them.
                    .opacity(moves ? isDraining ? max(progress * 4 - 3, 0) : progress > 0 ? 1 : 0 : max(progress * 2 - 1, 0)).allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}
