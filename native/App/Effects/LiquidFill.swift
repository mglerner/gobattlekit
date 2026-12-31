import SwiftUI

/// Energy as a liquid that fills a rail from the left. It jumps to a new level and sloshes for a moment; the surface is never quite still.
/// Only the liquid: the rail, its hatching, its lines and its numbers are the caller's, over it and in shapes of their own.
///
///     LiquidFill(level: Double(energy) / 100).clipShape(.rect(cornerRadius: 7)).overlay { ... }
///
/// The level arrives 0.1 to 0.2 s after it is set, so dark words on the new part come in a little later.
///
/// Without motion a plain bar that ends at the same place.
struct LiquidFill: View {
    /// 0 to 1.
    let level: Double
    var color = Color.gold
    /// Towards the bottom.
    var deep = Color(red: 0.96, green: 0.62, blue: 0.05)
    @State private var slosh: Slosh
    /// The slosh is over: half the frames will do.
    @State private var isCalm = true
    @State private var birth = Date.now
    @Environment(\.effectForm) private var form
    @Environment(\.effectProgress) private var held
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter jumpedFrom: The level before, for a picture held at some share of the jump.
    init(level: Double, jumpedFrom: Double? = nil) {
        self.level = level
        _slosh = State(initialValue: Slosh(from: jumpedFrom ?? level, to: level))
    }

    var body: some View {
        if form.isMoving(reduceMotion: reduceMotion) {
            let slosh = slosh, birth = birth, held = held, (color, deep) = (color, deep)
            TimelineView(.animation(minimumInterval: isCalm ? 1 / 30 : nil, paused: held != nil)) { time in
                let elapsed = held.map { $0 * Slosh.duration } ?? time.date.timeIntervalSince(slosh.start)
                let clock = held.map { $0 * Slosh.duration } ?? time.date.timeIntervalSince(birth).truncatingRemainder(dividingBy: 3600)
                Rectangle().visualEffect { view, geometry in
                    let width = geometry.size.width
                    return view.colorEffect(ShaderLibrary.liquid(.float2(geometry.size), .float(slosh.level(elapsed) * width), .float(slosh.slant(elapsed, width)),
                                                                 .float(slosh.ripple(elapsed)), .float(clock), .color(color), .color(deep)))
                }
            }
            .onChange(of: level) { before, _ in
                self.slosh = Slosh(from: slosh.isOver ? before : slosh.level(Date.now.timeIntervalSince(slosh.start)), to: level)
            }
            .task(id: slosh.start) {
                isCalm = slosh.from == slosh.to
                guard !isCalm else { return }
                try? await Task.sleep(for: .seconds(Slosh.duration))
                if !Task.isCancelled { isCalm = true }
            }
            .accessibilityHidden(true)
        } else {
            GeometryReader { geometry in
                Rectangle().fill(color)
                    .overlay { LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center) }
                    .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.85)).frame(width: 2) }
                    .frame(width: geometry.size.width * min(max(level, 0), 1))
            }
            .accessibilityHidden(true)
        }
    }
}

/// A jump from one level to another, as a function of the seconds since.
private struct Slosh {
    let from, to: Double
    var start = Date.now

    static let duration = 1.1

    var isOver: Bool { Date.now.timeIntervalSince(start) > Self.duration }

    /// There after 0.2 s, 6% of the jump too far, and back.
    func level(_ t: Double) -> Double {
        let level = to - (to - from) * exp(-14 * t) * (cos(15.5 * t) + 14 / 15.5 * sin(15.5 * t))
        return min(max(level, 0), 1)
    }

    /// Points by which the top of the surface is ahead of the bottom.
    func slant(_ t: Double, _ width: Double) -> Double {
        let size = min(max((to - from) * width * 0.4, -16), 16)
        return size * exp(-4.2 * t) * sin(14 * t)
    }

    /// Points by which the surface waves. Never less than a gentle movement.
    func ripple(_ t: Double) -> Double { 0.7 + (from == to ? 0 : 1.6 * exp(-3 * t)) }
}
