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

/// What each target asks for, how rare that is, who says so and as of when.
struct TargetsSection: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict

    var body: some View {
        let library = model.targetLibrary
        PageSection("Targets") {
            if let note = model.outdatedTargetsNote(for: verdict.species.id) {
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
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(target.name).typeRole(.rowName).foregroundStyle(.ink)
            Text(target.asks + " " + rarity(target)).typeRole(.body).foregroundStyle(.ink)
            if let summary = target.target?.summary {
                Text(target.provenance == .generated ? model.game?.species.tidied(summary) ?? summary : summary)
                    .typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if let source = target.source, target.provenance != .generated {
                Text("Source: \(source)").typeRole(.detail).foregroundStyle(.inkSoft)
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func rarity(_ target: CheckedTarget) -> String {
        switch verdict.qualifyingCounts[target.id] ?? 0 {
        case 0: "No IV spread meets it at level \(levelText(verdict.maxLevel))."
        case 1: "Only 1 of 4096 IV spreads meets it."
        case let count: "\(count) of 4096 IV spreads meet it."
        }
    }
}

extension CheckedTarget {
    /// "Simulated, Dec 19, 2026", or who wrote it.
    var origin: String {
        switch provenance {
        case .generated: "Simulated, " + (vintage.map { "\(dateText($0.blobDate)), for level \(levelText($0.levelCap))" } ?? "date unknown")
        case .expert: "Written by a person, date unknown"
        case .user: "Your own"
        }
    }
}
