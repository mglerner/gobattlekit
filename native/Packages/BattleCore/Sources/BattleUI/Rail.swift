import BattleCore
import SwiftUI

/// What a `Rail` shows. Lengths are energy, on one scale everywhere: from 0 to the most there can be. So a move of 35 looks shorter than one of 60.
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
    /// Moves that finished after the line was reached: solid blocks with a rim.
    var late = 0
    /// Draws the line where the charged move is ready.
    var cost: Int?
    /// Before the answer: the line stands there, and nothing is made of it.
    var isAsking = false
    /// Two lines instead, for two moves.
    var costs: [ChargedMove] = []
    var isNumbered = true

    /// Before the answer.
    /// - Parameter showsCost: Its energy is given.
    public static func empty(_ charge: EnergyCharge, showsCost: Bool) -> Self { Self(start: charge.start, gain: charge.gain, cost: showsCost ? charge.cost : nil, isAsking: true) }

    /// The player's number of moves against what it takes.
    public static func counted(_ charge: EnergyCharge, _ count: Int) -> Self {
        Self(start: charge.start, gain: charge.gain, done: min(count, charge.moves), extra: max(count - charge.moves, 0), cost: charge.cost)
    }

    /// The moves that finished before the player's tap, against what it takes. Here also those past the line did.
    public static func called(_ charge: EnergyCharge, _ count: Int) -> Self {
        Self(start: charge.start, gain: charge.gain, done: min(count, charge.moves), late: max(count - charge.moves, 0), cost: charge.cost)
    }

    /// So many moves that have finished.
    /// - Parameter costs: Of two charged moves, once the answer is given.
    public static func finished(_ charge: EnergyCharge, _ count: Int, costs: [ChargedMove] = []) -> Self {
        // The last block may reach over the energy that there can be.
        Self(gain: charge.gain, done: count, costs: costs)
    }

    /// During a live question.
    public static func live(_ charge: EnergyCharge, _ moves: Double, isNumbered: Bool = false) -> Self {
        Self(start: charge.start, gain: charge.gain, done: Int(moves), underWay: moves - moves.rounded(.down), isNumbered: isNumbered)
    }

    /// How far along the rail an energy is, 0 to 1.
    public static func place(_ energy: Int) -> Double { min(Double(energy) / Double(EnergyCharge.cap), 1) }
}

/// Energy as a rail that fast moves fill block by block, up to the line where the charged move is ready. White and gold, for a stage.
///
/// Solid gold is there: paler what was left over, with a white rim what is more than needed or came after the line. A dashed outline is not there: what is missing, or a
/// move that was not needed, which has its number.
public struct Rail: View {
    let content: RailContent
    let name: String?
    let costName: String?
    let isAnimated: Bool
    let dropsLine: Bool
    let note, topNote: String?
    let hasWords: Bool
    let height: CGFloat
    let liquid: ((Double) -> AnyView)?
    @State private var isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - name: Of the fast move, above, unless something else on screen says it.
    ///   - costName: Of the charged move, under its line, beside its energy.
    ///   - isAnimated: The blocks land one after the other when the rail appears.
    ///   - dropsLine: Only the line comes in, on blocks that were there before.
    ///   - note: Under the left end.
    ///   - topNote: Above the right end.
    ///   - hasWords: Not at accessibility text sizes, where they would need more room than there is.
    ///   - liquid: Fills the blocks up to a share of the length, instead of plain gold. It is cut to the blocks, so it can never seem to reach further than they do.
    public init(_ content: RailContent, name: String? = nil, costName: String? = nil, isAnimated: Bool = false, dropsLine: Bool = false, note: String? = nil, topNote: String? = nil,
                hasWords: Bool = true, height: CGFloat = 46, liquid: ((Double) -> AnyView)? = nil) {
        (self.content, self.name, self.costName, self.isAnimated, self.dropsLine, self.note, self.topNote) = (content, name, costName, isAnimated, dropsLine, note, topNote)
        (self.hasWords, self.height, self.liquid) = (hasWords, height, liquid)
        _isShown = State(initialValue: !isAnimated && !dropsLine)
    }

    /// The line is not part of what comes in.
    private var lineIsShown: Bool { isShown || content.isAsking }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if hasWords, name != nil || topNote != nil {
                HStack(spacing: Spacing.m) {
                    if let name { Text(name) }
                    Spacer(minLength: 0)
                    if let topNote { Text(topNote).opacity(0.9) }
                }
                .typeRole(.number).lineLimit(1).minimumScaleFactor(0.7)
            }
            if !content.costs.isEmpty {
                // Whose line it is, by the symbol of its type.
                ZStack(alignment: .leading) {
                    ForEach(content.costs, id: \.id) { move in
                        AtPlace(x: place(Double(move.energy))) {
                            Image(systemName: (move.type ?? .normal).symbol).resizable().scaledToFit().fontWeight(.heavy).padding(4).frame(width: 20, height: 20)
                                .background { Circle().fill((move.type ?? .normal).stageFill).stroke(.white, lineWidth: 1) }
                        }
                    }
                }
                .padding(.bottom, 2)
                .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
            }
            GeometryReader { geometry in bar(geometry.size.width) }.frame(height: height)
            if hasWords {
                // Laid out also without a line, so that nothing moves when it comes.
                ZStack(alignment: .leading) {
                    Text(note ?? " ").typeRole(.number).opacity(note == nil ? 0 : 0.9)
                    ForEach(content.costs, id: \.id) { move in AtPlace(x: place(Double(move.energy))) { Text("\(move.energy)").typeRole(.number) } }
                        .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
                    if let cost = content.cost {
                        AtPlace(x: place(Double(cost))) { Text(costName.map { "\($0) \(cost)" } ?? "\(cost)").typeRole(.number).lineLimit(1) }
                            .opacity(lineIsShown ? 1 : 0).animation(landing(content.done), value: isShown)
                    }
                }
            } else if !content.costs.isEmpty {
                ZStack(alignment: .leading) {
                    ForEach(content.costs, id: \.id) { move in AtPlace(x: place(Double(move.energy))) { Text("\(move.energy)").typeRole(.number) } }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // the two stand side by side
                .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
            }
        }
        .foregroundStyle(.white)
        .onAppear { isShown = true }
        .accessibilityHidden(true)  // the verdict says the same
    }

    /// 0 to 1.
    private func place(_ energy: Double) -> Double { min(energy / Double(EnergyCharge.cap), 1) }

    private var stepDelay: Double { min(0.045, 0.2 / Double(max(content.done, 1))) }
    private func landing(_ index: Int) -> Animation? {
        if dropsLine { return reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.16, bounce: 0.35) }
        return isAnimated ? reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.2, bounce: 0.4).delay(stepDelay * Double(index)) : nil
    }

    /// Where each block begins, without those that are past the end.
    private func froms(_ range: Range<Int>) -> [(index: Int, from: Double)] {
        range.map { (index: $0, from: Double(content.start + $0 * content.gain)) }.filter { $0.from < Double(EnergyCharge.cap) }
    }

    private func bar(_ width: CGFloat) -> some View {
        let start = Double(content.start), gain = Double(content.gain), inner = height - 10
        let filled = max(start + gain * (Double(content.done + content.late + content.extra) + content.underWay), content.isAsking ? 0 : Double(content.cost ?? 0))
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.28))
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 1)
            ZStack(alignment: .leading) {
                // A scale: a mark every 10 energy, on what is empty.
                ForEach((1..<10).filter { Double($0 * 10) > filled }, id: \.self) { ten in
                    Capsule().fill(.white.opacity(ten == 5 ? 0.42 : 0.24)).frame(width: 1.5, height: ten == 5 ? inner * 0.42 : inner * 0.26).frame(height: inner, alignment: .bottom)
                        .offset(x: (width - 10) * Double(ten) / 10 - 0.75)
                }
                if content.start > 0 {
                    part(0, start, width) { shape, _ in shape.fill(.gold.opacity(0.55)) }
                }
                if let liquid, content.done > 0 {
                    liquid(place(start + Double(content.done) * gain)).frame(width: width - 10, height: inner).mask(alignment: .leading) {
                        ZStack(alignment: .leading) { ForEach(froms(0..<content.done), id: \.index) { one in part(one.from, one.from + gain, width) { shape, _ in shape } } }
                    }
                }
                ForEach(froms(0..<content.done), id: \.index) { index, from in
                    part(from, from + gain, width) { shape, size in
                        if liquid == nil {
                            shape.fill(.gold)
                            shape.fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center))
                        }
                        if !isSplit(index), !isCut(index) { number(index + 1, size).foregroundStyle(.onGold) }
                    }
                    .scaleEffect(isShown || dropsLine || reduceMotion ? 1 : 0.4).opacity(isShown || dropsLine ? 1 : 0).animation(landing(index), value: isShown)
                }
                if content.underWay > 0 {
                    let from = start + Double(content.done) * gain
                    part(from, from + gain * content.underWay, width) { shape, _ in
                        shape.fill(.gold.opacity(0.5))
                        shape.strokeBorder(.gold, lineWidth: 1.5)
                    }
                }
                ForEach(froms(content.done..<content.done + content.extra), id: \.index) { index, from in
                    part(from, from + gain, width) { shape, size in
                        shape.strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        number(index + 1, size)
                    }
                    .opacity(isShown ? 1 : 0).animation(landing(index), value: isShown)
                }
                ForEach(froms(content.done..<content.done + content.late), id: \.index) { index, from in
                    part(from, from + gain, width) { shape, size in
                        shape.fill(.gold)
                        shape.strokeBorder(.white, lineWidth: 2.5)
                        number(index + 1, size).foregroundStyle(.onGold)
                    }
                }
                ForEach(content.costs, id: \.id) { mark(Double($0.energy), width) }
                if let cost = content.cost.map(Double.init) { line(cost, reached: start + Double(content.done) * gain, width) }
            }
            .frame(height: inner)
            .padding(5)
        }
    }

    /// What is missing up to the line or more than it takes, and the line.
    @ViewBuilder private func line(_ cost: Double, reached: Double, _ width: CGFloat) -> some View {
        if !content.isAsking {
            Group {
                if reached < cost {
                    part(reached, cost, width) { shape, _ in shape.strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                } else if reached > cost {
                    part(cost, reached, width) { shape, _ in shape.strokeBorder(.white, lineWidth: 2) }
                }
            }
            .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
            if content.done > 0, isSplit(content.done - 1) {
                // In the wider half of the block that the line cuts.
                let from = reached - Double(content.gain), isLeft = cost - from >= min(reached, Double(EnergyCharge.cap)) - cost
                part(isLeft ? from : cost, isLeft ? cost : reached, width) { _, size in number(content.done, size + 6).foregroundStyle(.onGold) }
                    .opacity(isShown ? 1 : 0).animation(landing(content.done), value: isShown)
            }
        }
        mark(cost, width)
    }

    private func mark(_ cost: Double, _ width: CGFloat) -> some View {
        Capsule().fill(.white).frame(width: 4, height: height + 8).shadow(color: .black.opacity(0.5), radius: 2)
            .frame(height: height - 10)  // it may stand out above and below
            .offset(x: (width - 10) * place(cost) - 2)
            .offset(y: lineIsShown || reduceMotion ? 0 : -26).opacity(lineIsShown ? 1 : 0).animation(landing(content.done), value: isShown)
    }

    /// One of two lines goes through the number of this block, which is then left out: its neighbours have theirs.
    private func isCut(_ index: Int) -> Bool {
        let middle = (Double(content.start) + (Double(index) + 0.5) * Double(content.gain))
        return content.costs.contains { abs(Double($0.energy) - middle) < 2.6 }
    }

    /// The line goes through this block.
    private func isSplit(_ index: Int) -> Bool {
        guard let cost = content.cost, index == content.done - 1 else { return false }
        return content.start + content.done * content.gain > cost
    }

    /// From one energy to another, with a gap to the next.
    private func part(_ from: Double, _ to: Double, _ width: CGFloat, @ViewBuilder _ content: (RoundedRectangle, CGFloat) -> some View) -> some View {
        let width = width - 10, x = width * place(from), size = max(width * place(to) - x - 2, 0)
        return ZStack { content(RoundedRectangle(cornerRadius: min(7, size / 2), style: .continuous), size) }.frame(width: size).offset(x: x + 1)
    }

    /// Only where it fits.
    @ViewBuilder private func number(_ number: Int, _ room: CGFloat) -> some View {
        let size: CGFloat = height > 50 && room >= 30 ? 22 : 14
        if content.isNumbered, room >= (number > 9 ? 18 : 12) { Text("\(number)").font(.system(size: size, weight: .heavy, design: .rounded)).monospacedDigit().fixedSize() }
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
