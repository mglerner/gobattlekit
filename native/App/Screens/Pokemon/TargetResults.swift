import BattleCore
import BattleUI
import SwiftUI

/// Every target of a copy with its gap, and how few spreads have none.
struct TargetResults: View {
    let copy: CopyVerdict
    let verdict: SpeciesVerdict

    var body: some View {
        ForEach(TargetGroup.groups(copy.targets, by: \.target)) { group in
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(group.title).typeRole(.note).foregroundStyle(.inkSoft)
                ForEach(group.members) { result in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        VerdictMark(outcome: result.outcome).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                        VStack(alignment: .leading, spacing: 0) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(result.target.name).foregroundStyle(.ink)
                                    Spacer()
                                    Text(result.sentence).foregroundStyle(result.isMet ? .ink : .inkSoft)
                                }
                                VStack(alignment: .leading) {
                                    Text(result.target.name).foregroundStyle(.ink)
                                    Text(result.sentence).foregroundStyle(.inkSoft)
                                }
                            }
                            .typeRole(.detail)
                            let count = verdict.qualifyingCounts[result.target.id] ?? 0
                            Text("\(count) of 4096 IV spreads \(count == 1 ? "meets" : "meet") it")
                                .typeRole(.note).foregroundStyle(.inkSoft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
