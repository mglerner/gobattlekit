import BattleCore
import BattleUI
import SwiftUI

/// Targets from the same place, so that "Simulated" and the date are said once and never left out.
struct TargetGroup<Member: Identifiable>: Identifiable {
    let title: String
    let members: [Member]
    var id: String { title }

    static func groups(_ all: [Member], by target: (Member) -> CheckedTarget) -> [TargetGroup] {
        var titles: [String] = []
        var members: [String: [Member]] = [:]
        for member in all {
            let title = target(member).origin
            if members[title] == nil { titles.append(title) }
            members[title, default: []].append(member)
        }
        return titles.map { TargetGroup(title: $0, members: members[$0]!) }
    }
}

/// What each target asks for, how few spreads reach it, and by how much each copy misses.
struct StrictFloorsSection: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    /// In the order of the list above.
    let copies: [CopyVerdict]

    var body: some View {
        let library = model.targetLibrary
        PageSection("Targets") {
            Text("Each asks for certain stats, IVs or a rank. Often only a few spreads reach a strict stat floor. A copy meets a target or it does not; being in a build changes nothing here.")
                .typeRole(.body).foregroundStyle(.ink)
            if let note = model.outdatedTargetsNote(for: verdict.species.id, among: verdict.targets, in: verdict.league) {
                Text(note).typeRole(.detail).foregroundStyle(.inkSoft).accessibilityIdentifier("pokemon.outdated")
            }
            ForEach(TargetGroup.groups(verdict.targets, by: \.self)) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.title).typeRole(.detail).foregroundStyle(.inkSoft).padding(.bottom, Spacing.s)
                    ForEach(group.members) { target in
                        Divider()
                        if let ref = library?.ref(of: target, for: verdict.species.id, in: verdict.league) {
                            RouteLink(route: .target(ref)) {
                                HStack(spacing: Spacing.s) {
                                    row(target)
                                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pokemon.target.\(target.id)")
                        } else {
                            row(target).accessibilityIdentifier("pokemon.target.\(target.id)")
                        }
                    }
                    Divider()
                }
            }
        }
    }

    private func row(_ target: CheckedTarget) -> some View {
        let tally = TargetTally(target.id, copies), others = tally.others(limit: 3)
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(target.name).typeRole(.rowName).foregroundStyle(.ink)
            Text(target.asks).typeRole(.body).foregroundStyle(.ink)
            Text(verdict.rarity(of: target)).typeRole(.number).foregroundStyle(.ink)
            if !tally.met.isEmpty { line(VerdictMark(.met), "Met by \(tally.met.map(\.ivText).joined(separator: ", "))") }
            ForEach(others.shown) { copy in
                if let result = copy.targets.first(where: { $0.id == target.id }) {
                    line(VerdictMark(outcome: result.outcome), "\(copy.ivText) \(result.sentence.lowercasedFirst)")
                }
            }
            if let more = others.more { Text(more).typeRole(.detail).foregroundStyle(.inkSoft) }
            if let unchecked = tally.uncheckedSentence { line(VerdictMark(.unchecked), unchecked) }
            if let summary = target.target?.summary {
                Text(target.provenance == .generated ? model.game?.species.tidied(summary) ?? summary : summary)
                    .typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if let source = target.source, target.provenance != .generated {
                Text("Source: \(source)").typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if let dated = target.label?.dated {
                Text("Picked \(dated), so it may be out of date.").typeRole(.detail).foregroundStyle(.ink)
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ mark: VerdictMark, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            mark.alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            Text(text).typeRole(.detail).foregroundStyle(.ink)
        }
    }

}

extension CheckedTarget {
    /// "Simulated, Dec 19, 2026", or who wrote it.
    var origin: String {
        switch provenance {
        case .generated: "Simulated, " + (vintage.map { "\(dateText($0.blobDate)), for level \(levelText($0.levelCap))" } ?? "date unknown")
        case .expert: "Written by a person"
        case .user: "Your own"
        }
    }
}
