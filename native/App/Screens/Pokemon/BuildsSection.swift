import BattleCore
import BattleUI
import SwiftUI

/// The groups of spreads that pogodives.com calls builds, in its own words, with the player's copies in each.
///
/// Reachable on purpose, and nothing to do with the strict floors: the two are never one list.
struct BuildsSection: View {
    let builds: SpeciesBuilds
    let vintage: BuildVintage
    let preset: BuildPreset
    /// Those that fit the league.
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        PageSection("Reachable builds") {
            Text("From pogodives.com, for \(preset == .oneShield ? "1v1 only" : preset.label.lowercased()). A build is a group of IV spreads that all win a certain set of matchups; in the others they can differ. Being in one does not mean that a copy meets a strict stat floor.")
                .typeRole(.body).foregroundStyle(.ink)
            if let shown = builds.presets[preset] {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown.builds, id: \.role) { build in
                        Divider()
                        RegionRow(region: build.region, build: build, copies: copies)
                            .accessibilityIdentifier("pokemon.build.\(build.role.rawValue)")
                    }
                    ForEach(shown.families, id: \.name) { family in
                        Divider()
                        RegionRow(region: family, build: nil, copies: copies)
                            .accessibilityIdentifier("pokemon.family.\(family.name)")
                    }
                    Divider()
                }
                Text("The site counts only matchups that IVs decide; material ones are not decided by a single stat. Data of \(dateText(vintage.rankingsDate)), computed by \(dateText(vintage.renderedDate)), for level \(levelText(vintage.levelCap)).")
                    .typeRole(.note).foregroundStyle(.inkSoft)
            } else {
                Text("The site has no builds for this choice of shields.").typeRole(.body).foregroundStyle(.ink)
            }
        }
    }
}

private struct RegionRow: View {
    let region: BuildRegion
    /// Nil for a family, which is not a build.
    let build: Build?
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        let members = copies.filter { region.spreads.contains($0.copy.ivs) }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(region.name + (build == nil ? ", not a build" : "")).typeRole(.rowName).foregroundStyle(.ink)
            Text(members.isEmpty ? "None of your copies is in it."
                 : "Yours in it: \(members.map(\.copy.ivs.text).joined(separator: ", "))")
                .typeRole(.body).foregroundStyle(.ink)
            Text(verbatim: "\(region.reachability.qualifying) of \(region.reachability.total) spreads").typeRole(.number).foregroundStyle(.ink)
                .padding(.top, Spacing.xs)
            Text(region.rule).typeRole(.detail).foregroundStyle(.ink)
            if let caveat = region.ruleCaveat {
                Text("That rule is not exact: it covers \(caveat).").typeRole(.detail).foregroundStyle(.ink)
            }
            if !region.steps.isEmpty { StairSteps(steps: region.steps) }
            Text("Matchups that every spread in it wins: \(region.guarantees)").typeRole(.detail).foregroundStyle(.inkSoft)
            if let best = build?.best {
                Text("Most wins in it: \(best.ivs.text), \(best.wins) of \(best.total)").typeRole(.detail).foregroundStyle(.inkSoft)
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A Def/HP staircase: the more HP, the less defense is enough.
private struct StairSteps: View {
    let steps: [BuildRegion.Step]

    var body: some View {
        // The site repeats a step for each HP; an equal one adds nothing.
        let distinct = steps.enumerated().filter { $0.offset == 0 || $0.element.defense != steps[$0.offset - 1].defense }.map(\.element)
        let text = distinct.map { "Def \($0.defense.formatted(.number.precision(.fractionLength(1...2)).grouping(.never))) from HP \(Int($0.stamina))" }
        Text("Steps, equal ones joined: \(text.joined(separator: ", "))").typeRole(.note).foregroundStyle(.inkSoft)
    }
}
