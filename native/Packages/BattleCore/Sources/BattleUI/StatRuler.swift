import BattleCore
import SwiftUI

/// Three lines, one a stat: where a copy stands between the lowest and highest any spread can have, against
/// the floors that the targets ask for.
///
///     filled ink dot      this copy
///     small hollow dots   the player's other copies
///     tall blue bar       the floor of a target that it meets
///     tall hollow bar     the floor of any other target
///
/// What it meets is `VerdictEngine`'s answer. Past one floor, it can still miss the target for another reason.
public struct StatRuler: View {
    let lines: [StatLine]
    let stats: StatTriple
    let others: [StatTriple]
    let outcomes: [String: TargetVerdict.Outcome]
    @Environment(\.dynamicTypeSize) private var type

    /// - Parameter outcomes: Of this copy, by target id. A target that is not in it counts as not checked.
    public init(_ lines: [StatLine], stats: StatTriple, others: [StatTriple] = [], outcomes: [String: TargetVerdict.Outcome]) {
        (self.lines, self.stats, self.others, self.outcomes) = (lines, stats, others, outcomes)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ForEach(lines) { line in
                let value = line.stat.value(in: stats)
                VStack(alignment: .leading, spacing: 2) {
                    let heading = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    heading {
                        Text(line.stat.label).typeRole(.detail).foregroundStyle(.inkSoft)
                        if !type.isAccessibilitySize { Spacer() }
                        Text(line.stat.text(value)).typeRole(.number).foregroundStyle(.ink)
                    }
                    track(line, value: value)
                    HStack {
                        Text(line.stat.text(line.range.lowerBound))
                        Spacer()
                        Text(line.stat.text(line.range.upperBound))
                    }
                    .typeRole(.note).foregroundStyle(.inkSoft)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line.stat.label)
                .accessibilityValue(line.spoken(value, outcomes: outcomes))
            }
        }
    }

    private func track(_ line: StatLine, value: Double) -> some View {
        GeometryReader { geometry in
            let inset = Self.dot / 2, width = geometry.size.width - Self.dot, middle = geometry.size.height / 2
            let x = { (value: Double) in inset + width * line.position(value) }
            Capsule().fill(.hairline).frame(height: 2).position(x: geometry.size.width / 2, y: middle)
            ForEach(others.indices, id: \.self) { index in
                Circle().fill(.surface).stroke(.quietMark, lineWidth: 1).frame(width: 7, height: 7)
                    .position(x: x(line.stat.value(in: others[index])), y: middle)
            }
            ForEach(line.ticks) { tick in
                Group {
                    if outcomes[tick.id] == .met {
                        Capsule().fill(.gain)
                    } else {
                        Capsule().fill(.surface).stroke(.quietMark, lineWidth: 1)
                    }
                }
                .frame(width: 4, height: geometry.size.height)
                .position(x: x(tick.value), y: middle)
            }
            Circle().fill(.ink).stroke(.surface, lineWidth: 2).frame(width: Self.dot, height: Self.dot)
                .position(x: x(value), y: middle)
        }
        .frame(height: 24)
    }

    private static let dot: CGFloat = 14
}
