import BattleCore
import BattleUI
import SwiftUI

/// The groups of spreads that pogodives.com calls builds, with the player's copies in each.
///
/// Reachable on purpose, and nothing to do with the targets: the two are never one list.
struct BuildsSection: View {
    let builds: SpeciesBuilds
    let vintage: BuildVintage
    let preset: BuildPreset
    /// Those that fit the league.
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        PageSection("Reachable builds") {
            VStack(alignment: .leading, spacing: 0) {
                Text("Being in a build does not mean that a copy meets a target.").typeRole(.body).foregroundStyle(.ink)
                Disclosure("What is a build?") { Text("A group of IV spreads that all win a certain set of matchups. In the others they can differ.") }
            }
            if let shown = builds.presets[preset] {
                ForEach(shown.builds, id: \.role) { build in
                    RegionCard(region: build.region, build: build, copies: copies)
                        .accessibilityIdentifier("pokemon.build.\(build.role.rawValue)")
                }
                ForEach(shown.families, id: \.name) { family in
                    RegionCard(region: family, build: nil, copies: copies)
                        .accessibilityIdentifier("pokemon.family.\(family.name)")
                }
                Text("From pogodives.com, for \(preset == .oneShield ? "1v1 only" : preset.label.lowercased()). The site counts only matchups that IVs decide; material ones are not decided by a single stat. Data of \(dateText(vintage.rankingsDate)), pages of \(dateText(vintage.renderedDate)), for level \(levelText(vintage.levelCap)).")
                    .typeRole(.note).foregroundStyle(.inkSoft)
            } else {
                Text("The site has no builds for this choice of shields.").typeRole(.body).foregroundStyle(.ink).card()
            }
        }
    }
}

private struct RegionCard: View {
    let region: BuildRegion
    /// Nil for a family, which is not a build.
    let build: Build?
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        let members = copies.filter { region.spreads.contains($0.copy.ivs) }
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(region.name + (build == nil ? ", not a build" : "")).typeRole(.rowName).foregroundStyle(.ink)
                Text(members.isEmpty ? "None of your copies is in it."
                     : "Yours in it: \(members.map(\.copy.ivs.text).joined(separator: ", "))")
                    .typeRole(.body).foregroundStyle(members.isEmpty ? .inkSoft : .ink)
                if let pills = region.pills { StatPills(pills, spoken: region.plainRule) } else { Text(region.plainRule).typeRole(.detail).foregroundStyle(.ink) }
                if let caveat = region.ruleCaveat {
                    Text("That rule is not exact: it covers \(caveat).").typeRole(.detail).foregroundStyle(.ink)
                }
                Text(verbatim: "\(region.reachability.qualifying) of \(region.reachability.total) IV spreads").typeRole(.number).foregroundStyle(.inkSoft)
            }
            .accessibilityElement(children: .combine)
            Disclosure("Details") {
                if !region.steps.isEmpty { StairSteps(steps: region.steps) }
                Text("Matchups that every spread in it wins: \(region.guarantees)")
                if let best = build?.best { Text("Most wins in it: \(best.ivs.text), \(best.wins) of \(best.total)") }
            }
            .padding(.bottom, -Spacing.m)  // the button has room of its own
        }
        .card()
    }
}

/// A Def/HP staircase: the more HP, the less defense is enough.
private struct StairSteps: View {
    let steps: [BuildRegion.Step]

    var body: some View {
        // The site repeats a step for each HP; an equal one adds nothing.
        let distinct = steps.enumerated().filter { $0.offset == 0 || $0.element.defense != steps[$0.offset - 1].defense }.map(\.element)
        let text = distinct.map { "Defense \($0.defense.formatted(.number.precision(.fractionLength(1...2)).grouping(.never))) from HP \(Int($0.stamina))" }
        Text("Steps, equal ones joined: \(text.joined(separator: ", "))")
    }
}
