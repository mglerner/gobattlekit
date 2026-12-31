import BattleCore
import SwiftUI

/// What a `Rail` shows. Lengths are energy.
public struct RailContent: Equatable, Sendable {
    /// Left over from a throw before.
    var start = 0
    let gain: Int
    /// Fast moves that finished: solid blocks.
    var done = 0
    /// How far the next one is, 0 to 1.
    var underWay = 0.0
    /// Moves that were not needed: dashed blocks.
    var extra = 0
    /// Draws the line where the charged move is ready, and hatches what is missing up to there or left over after it.
    var cost: Int?
    /// Two lines instead, for two moves, with their costs under them and nothing hatched.
    var costs: [Int] = []
    var isNumbered = true
    /// The energy at the right end.
    let length: Int

    /// Before the answer.
    public static func empty(_ charge: EnergyCharge) -> Self { Self(gain: charge.gain, length: charge.energy(after: charge.moves)) }

    /// The player's number of moves against what it takes.
    public static func counted(_ charge: EnergyCharge, _ count: Int) -> Self {
        Self(start: charge.start, gain: charge.gain, done: min(count, charge.moves), extra: max(count - charge.moves, 0), cost: charge.cost,
             length: charge.start + max(count, charge.moves) * charge.gain)
    }

    /// A later throw, before the answer: only what the one before left over.
    public static func leftOver(start: Int, gain: Int) -> Self { Self(start: start, gain: gain, length: EnergyCharge.cap) }

    /// So many moves that have finished.
    /// - Parameter costs: Of two charged moves, once the answer is given.
    public static func finished(_ charge: EnergyCharge, _ count: Int, costs: [Int] = []) -> Self {
        // The last block may reach over the energy that there can be.
        Self(gain: charge.gain, done: count, costs: costs, length: EnergyCharge.cap)
    }

    /// During a live question the rail is always as long as the most energy there can be, so its length says nothing.
    public static func live(_ charge: EnergyCharge, _ moves: Double, isNumbered: Bool = false) -> Self {
        Self(start: charge.start, gain: charge.gain, done: Int(moves), underWay: moves - moves.rounded(.down), isNumbered: isNumbered, length: EnergyCharge.cap)
    }

    /// A live question after the tap.
    public static func called(_ charge: EnergyCharge, _ count: Int) -> Self {
        Self(start: charge.start, gain: charge.gain, done: min(count, charge.moves), extra: max(count - charge.moves, 0), cost: charge.cost, length: EnergyCharge.cap)
    }

    /// After the throw.
    public static func leftOver(_ charge: EnergyCharge) -> Self { Self(start: charge.leftOver, gain: charge.gain, length: EnergyCharge.cap) }

    /// How far along the rail the line stands, 0 to 1.
    public static func place(ofCost cost: Int) -> Double { Double(cost) / Double(EnergyCharge.cap) }
}

/// Energy as a rail that fast moves fill block by block, up to the line where the charged move is ready. White and gold, for a stage.
public struct Rail: View {
    let content: RailContent
    let name: String?
    let costName: String?
    let isAnimated: Bool
    let dropsLine: Bool
    let note: String?
    @State private var isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public static let height: CGFloat = 46

    /// - Parameters:
    ///   - name: Of the fast move, above. Nil leaves out the words, as at accessibility text sizes.
    ///   - costName: Of the charged move, under its line.
    ///   - isAnimated: The blocks land one after the other when the rail appears.
    ///   - dropsLine: Only the line comes in, on blocks that were there before.
    ///   - note: Under the left end, for what is left over.
    public init(_ content: RailContent, name: String?, costName: String? = nil, isAnimated: Bool = false, dropsLine: Bool = false, note: String? = nil) {
        (self.content, self.name, self.costName, self.isAnimated, self.dropsLine, self.note) = (content, name, costName, isAnimated, dropsLine, note)
        _isShown = State(initialValue: !isAnimated && !dropsLine)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name { Text(name).typeRole(.number).lineLimit(1) }
            GeometryReader { geometry in bar(geometry.size.width) }.frame(height: Self.height)
            if name != nil {
                // Laid out also without a line, so that nothing moves when it comes.
                if !content.costs.isEmpty {
                    ZStack(alignment: .leading) {
                        ForEach(content.costs, id: \.self) { cost in AtPlace(x: place(Double(cost))) { Text("\(cost)").typeRole(.number) } }
                    }
                    .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
                } else {
                    let cost = content.cost.map { costName.map { name in "\(name) \(content.cost ?? 0)" } ?? "\($0)" }
                    AtPlace(x: place(Double(content.cost ?? 0))) { Text(cost ?? note ?? " ").typeRole(.number).lineLimit(1) }
                        .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
                }
            }
        }
        .foregroundStyle(.white)
        .onAppear { isShown = true }
        .accessibilityHidden(true)  // the verdict says the same
    }

    /// 0 to 1.
    private func place(_ energy: Double) -> Double { min(energy / Double(max(content.length, 1)), 1) }

    private var stepDelay: Double { min(0.045, 0.2 / Double(max(content.done, 1))) }
    private func landing(_ index: Int) -> Animation? {
        if dropsLine { return reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.16, bounce: 0.35) }
        return isAnimated ? reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.2, bounce: 0.4).delay(stepDelay * Double(index)) : nil
    }

    private func bar(_ width: CGFloat) -> some View {
        let start = Double(content.start), gain = Double(content.gain)
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.26))
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1)
            ZStack(alignment: .leading) {
                if content.start > 0 {
                    part(0, start, width) { shape in
                        shape.fill(.white.opacity(0.14))
                        Hatch().stroke(.white, lineWidth: 1.5).clipShape(shape)
                        shape.strokeBorder(.white, lineWidth: 1.5)
                    }
                }
                ForEach(0..<content.done, id: \.self) { index in
                    let from = start + Double(index) * gain
                    part(from, from + gain, width) { shape in
                        shape.fill(.gold)
                        shape.fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center))
                        if !isSplit(index), !isCut(index) { number(index + 1, gain, width).foregroundStyle(.onGold) }
                    }
                    .scaleEffect(isShown || dropsLine || reduceMotion ? 1 : 0.4).opacity(isShown || dropsLine ? 1 : 0).animation(landing(index), value: isShown)
                }
                if content.underWay > 0 {
                    let from = start + Double(content.done) * gain
                    part(from, from + gain * content.underWay, width) { shape in
                        shape.fill(.gold.opacity(0.5))
                        shape.strokeBorder(.gold, lineWidth: 1.5)
                    }
                }
                ForEach(0..<content.extra, id: \.self) { index in
                    let from = start + Double(content.done + index) * gain
                    part(from, from + gain, width) { shape in
                        shape.strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        number(content.done + index + 1, gain, width)
                    }
                    .opacity(isShown ? 1 : 0).animation(landing(content.done + index), value: isShown)
                }
                ForEach(content.costs, id: \.self) { mark(Double($0), width) }
                if let cost = content.cost.map(Double.init) { line(cost, reached: start + Double(content.done) * gain, width) }
            }
            .frame(height: Self.height - 10)
            .padding(5)
        }
    }

    /// What is missing up to the line or left over after it, and the line.
    @ViewBuilder private func line(_ cost: Double, reached: Double, _ width: CGFloat) -> some View {
        Group {
            if reached < cost {
                part(reached, cost, width) { shape in
                    Hatch().stroke(.white.opacity(0.75), lineWidth: 1.5).clipShape(shape)
                    shape.strokeBorder(.white.opacity(0.75), lineWidth: 1)
                }
            } else if reached > cost {
                part(cost, reached, width) { shape in Hatch().stroke(.onGold.opacity(0.75), lineWidth: 1.5).clipShape(shape) }
            }
        }
        .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
        if content.done > 0, isSplit(content.done - 1) {
            // In the wider half of the block that the line cuts.
            let from = reached - Double(content.gain), isLeft = cost - from >= reached - cost
            part(isLeft ? from : cost, isLeft ? cost : reached, width) { _ in
                number(content.done, Double(content.gain) / 2, width).foregroundStyle(.onGold).padding(.horizontal, 3).background(.gold, in: .capsule)
            }
            .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
        }
        mark(cost, width)
    }

    private func mark(_ cost: Double, _ width: CGFloat) -> some View {
        Capsule().fill(.white).frame(width: 4, height: Self.height + 8).shadow(color: .black.opacity(0.5), radius: 2)
            .frame(height: Self.height - 10)  // it may stand out above and below
            .offset(x: (width - 10) * place(cost) - 2)
            .offset(y: isShown || reduceMotion ? 0 : -26).opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
    }

    /// One of two lines goes through the number of this block, which is then left out: its neighbours have theirs.
    private func isCut(_ index: Int) -> Bool {
        let middle = (Double(content.start) + (Double(index) + 0.5) * Double(content.gain))
        return content.costs.contains { abs(Double($0) - middle) < 3.5 }
    }

    /// The line goes through this block.
    private func isSplit(_ index: Int) -> Bool {
        guard let cost = content.cost, index == content.done - 1 else { return false }
        return content.start + content.done * content.gain > cost
    }

    /// From one energy to another, with a gap to the next.
    private func part(_ from: Double, _ to: Double, _ width: CGFloat, @ViewBuilder _ content: (RoundedRectangle) -> some View) -> some View {
        let width = width - 10, x = width * place(from), end = width * place(to)
        return ZStack { content(RoundedRectangle(cornerRadius: min(7, max(end - x, 0) / 2), style: .continuous)) }
            .frame(width: max(end - x - 2, 0)).offset(x: x + 1)
    }

    /// Only where it fits.
    @ViewBuilder private func number(_ number: Int, _ gain: Double, _ width: CGFloat) -> some View {
        if content.isNumbered, (width - 10) * gain / Double(max(content.length, 1)) >= (number > 9 ? 20 : 14) {
            Text("\(number)").font(.system(size: 14, weight: .heavy, design: .rounded)).monospacedDigit()
        }
    }
}

/// Its one view, centered at a share of the width but never past the edges.
struct AtPlace: Layout {
    let x: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: subviews[0].sizeThatFits(proposal).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = subviews[0].sizeThatFits(proposal)
        let left = min(max(bounds.width * x - size.width / 2, 0), bounds.width - size.width)
        subviews[0].place(at: CGPoint(x: bounds.minX + left, y: bounds.minY), proposal: ProposedViewSize(size))
    }
}
