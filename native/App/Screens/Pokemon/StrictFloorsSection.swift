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
            VStack(alignment: .leading, spacing: 0) {
                Text("Often only a few spreads reach a strict stat floor. Being in a build changes nothing here.").typeRole(.body).foregroundStyle(.ink)
                Disclosure("What is a target?") { Text("It asks for certain stats, IVs or a rank. A copy meets it or does not.") }
            }
            if let note = model.outdatedTargetsNote(for: verdict.species.id, among: verdict.targets, in: verdict.league) {
                Text(note).typeRole(.detail).foregroundStyle(.inkSoft).accessibilityIdentifier("pokemon.outdated")
            }
            ForEach(TargetGroup.groups(verdict.targets, by: \.self)) { group in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(group.title).typeRole(.chip).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs)
                    ForEach(group.members) { target in
                        if let ref = library?.ref(of: target, for: verdict.species.id, in: verdict.league) {
                            RouteLink(route: .target(ref)) { row(target, isLink: true) }
                                .buttonStyle(.row)
                                .accessibilityIdentifier("pokemon.target.\(target.id)")
                        } else {
                            row(target, isLink: false).accessibilityIdentifier("pokemon.target.\(target.id)")
                        }
                    }
                }
            }
        }
    }

    /// What it asks for, how rare that is, and the copies that meet it or else the closest. The rest is on its own page.
    private func row(_ target: CheckedTarget, isLink: Bool) -> some View {
        let tally = TargetTally(target.id, copies), closest = tally.closest(to: target.id)
        return HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(target.name).typeRole(.rowName).foregroundStyle(.ink)
                if let pills = target.pills { StatPills(pills, spoken: target.asks) } else { Text(target.asks).typeRole(.body).foregroundStyle(.ink) }
                Text(verdict.rarity(of: target)).typeRole(.detail).foregroundStyle(.inkSoft)
                if !tally.met.isEmpty {
                    line(VerdictMark(.met, size: 16), "Met by \(tally.met.map(\.ivText).joined(separator: ", "))")
                } else if let closest, let result = closest.targets.first(where: { $0.id == target.id }) {
                    line(VerdictMark(outcome: result.outcome, size: 16), "\(tally.missed.count + tally.possible.count > 1 ? "Closest: " : "")\(closest.ivText) \(result.sentence.lowercasedFirst)")
                }
                if let unchecked = tally.uncheckedSentence { line(VerdictMark(.unchecked, size: 16), unchecked) }
                if let dated = target.label?.dated {
                    Text("Picked \(dated), so it may be out of date.").typeRole(.detail).foregroundStyle(.ink)
                }
            }
            Spacer(minLength: 0)
            if isLink { Chevron() }
        }
        .multilineTextAlignment(.leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func line(_ mark: VerdictMark, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            mark.alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            Text(text).typeRole(.detail).foregroundStyle(.ink)
        }
    }
}

extension CheckedTarget {
    /// "Simulated, Dec 19, 2026", or who picked it.
    var origin: String {
        switch provenance {
        case .generated: "Simulated, " + (vintage.map { "\(dateText($0.blobDate)), for level \(levelText($0.levelCap))" } ?? "date unknown")
        case .expert: "Hand-picked"
        case .user: "Your own"
        }
    }
}
