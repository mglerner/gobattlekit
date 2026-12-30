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

/// What each strict target asks for, how few spreads reach it, and by how much each copy misses.
struct StrictFloorsSection: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    /// In the order of the list above.
    let copies: [CopyVerdict]

    var body: some View {
        let library = model.targetLibrary
        PageSection("Strict stat floors") {
            Text("Each asks for certain stats, which often only a few spreads reach. A copy meets one or it does not; being in a build changes nothing here.")
                .typeRole(.body).foregroundStyle(.ink)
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
        let results = copies.compactMap { copy in copy.targets.first { $0.id == target.id }.map { (copy: copy, result: $0) } }
        let met = results.filter(\.result.isMet), missed = results.filter { !$0.result.isMet }
        let unchecked = copies.count - results.count
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(target.name).typeRole(.rowName).foregroundStyle(.ink)
            Text(target.asks).typeRole(.body).foregroundStyle(.ink)
            Text(rarity(target)).typeRole(.number).foregroundStyle(.ink)
            if !met.isEmpty { line(VerdictMark(.met), "Met by \(met.map(\.copy.ivText).joined(separator: ", "))") }
            ForEach(missed.prefix(3), id: \.copy.id) { line(VerdictMark(outcome: $0.result.outcome), "\($0.copy.ivText) \($0.result.sentence.lowercasedFirst)") }
            if missed.count > 3 {
                Text("\(missed.count - 3) more \(missed.count == 4 ? "copy misses" : "copies miss") it.").typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if unchecked > 0 {
                line(VerdictMark(.unchecked), "\(unchecked) \(unchecked == 1 ? "copy was" : "copies were") not checked: too high, or level unknown")
            }
            if let summary = target.target?.summary {
                Text(target.provenance == .generated ? model.game?.species.tidied(summary) ?? summary : summary)
                    .typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if let source = target.source, target.provenance != .generated {
                Text("Source: \(source)").typeRole(.detail).foregroundStyle(.inkSoft)
            }
            if let dated = dated(target) {
                Text("Written \(dated), so it may be out of date.").typeRole(.detail).foregroundStyle(.ink)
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

    private func rarity(_ target: CheckedTarget) -> String {
        switch verdict.qualifyingCounts[target.id] ?? 0 {
        case 0: "No IV spread meets it at level \(levelText(verdict.maxLevel))"
        case 1: "Only 1 of 4096 IV spreads meets it"
        case let count: "\(count) of 4096 IV spreads meet it"
        }
    }

    /// The bundled file says so of targets that a person wrote some time ago.
    private func dated(_ target: CheckedTarget) -> String? {
        let parts = target.id.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == "bundled" else { return nil }
        return model.game?.bundled.label(of: verdict.id, in: verdict.league, target: parts[1])?.dated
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
