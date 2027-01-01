import BattleCore
import BattleUI
import SwiftUI

/// The groups of spreads that pogodives.com calls builds, with the player's copies in each.
///
/// Reachable on purpose, and nothing to do with the targets: the two are never one list.
struct BuildsSection: View {
    let builds: SpeciesBuilds
    let vintage: BuildVintage
    let changedOpponents: ChangedOpponents?
    let preset: BuildPreset
    /// Those that fit the league.
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        PageSection("Builds") {
            if copies.isEmpty { Text(Gloss.builds).typeRole(.body).foregroundStyle(.ink) }  // else the answer above has said it
            if let changedOpponents { Text(changedOpponents.sentence).typeRole(.detail).foregroundStyle(.ink).accessibilityIdentifier("pokemon.builds.changedopponents") }
            if let shown = builds.presets[preset] {
                ForEach(shown.proper, id: \.role) { build in
                    RegionCard(region: build.region, promise: build.promise(in: shown, isOld: changedOpponents != nil), details: build.promiseDetails(in: shown, of: builds), best: build.best, copies: copies)
                        .accessibilityIdentifier("pokemon.build.\(build.role.rawValue)")
                }
                Text(builds.countsNote(date: builds.simulatedDate.map(dateText), levelCap: vintage.levelCap))
                    .typeRole(.note).foregroundStyle(.inkSoft)
            } else {
                Text("The site has no builds for this choice of shields.").typeRole(.body).foregroundStyle(.ink).card()
            }
        }
    }
}

private struct RegionCard: View {
    let region: BuildRegion
    /// What every spread in it wins.
    let promise: String
    let details: String?
    let best: Build.Best
    let copies: [BuildRecommendation.Verdict]

    var body: some View {
        let members = copies.filter { region.spreads.contains($0.copy.ivs) }
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(region.title).typeRole(.rowName).foregroundStyle(.ink)
                Text(members.isEmpty ? "None of your copies is in it."
                     : "Yours in it: \(names(members.map(\.copy.ivs)))")
                    .typeRole(.body).foregroundStyle(members.isEmpty ? .inkSoft : .ink)
                Text(promise).typeRole(.detail).foregroundStyle(.ink)
                if let pills = region.pills { StatPills(pills, spoken: region.plainRule) } else { Text(region.plainRule).typeRole(.detail).foregroundStyle(.ink) }
                if let caveat = region.plainCaveat { Text(caveat).typeRole(.detail).foregroundStyle(.ink) }
                Text(verbatim: "\(region.reachability.qualifying) of \(region.reachability.total) IV spreads").typeRole(.number).foregroundStyle(.inkSoft)
            }
            .accessibilityElement(children: .combine)
            Disclosure("Details") {
                if !region.steps.isEmpty { StairSteps(steps: region.steps) }
                if let details { Text(details) }
                Text("Most wins in it: \(best.ivs.text), \(best.wins) of \(best.total)")
            }
            .padding(.bottom, -Spacing.m)  // the button has room of its own
        }
        .card()
    }

    /// The first few of many, in the order of the list. "0/14/6, 1/15/8 and 26 more"
    private func names(_ ivs: [IVs]) -> String {
        ivs.count > 7 ? ivs.prefix(6).map(\.text).joined(separator: ", ") + " and \(ivs.count - 6) more" : ivs.map(\.text).joined(separator: ", ")
    }
}

/// A Def/HP staircase: the more HP, the less defense is enough.
private struct StairSteps: View {
    let steps: [BuildRegion.Step]

    var body: some View {
        // The site repeats a step for each HP; an equal one adds nothing.
        let distinct = steps.enumerated().filter { $0.offset == 0 || $0.element.defense != steps[$0.offset - 1].defense }.map(\.element)
        let text = distinct.map { "\($0.defense.formatted(.number.precision(.fractionLength(1...4)).grouping(.never))) at HP \(Int($0.stamina))" }
        Text("The more HP, the less Defense it needs: \(text.joined(separator: ", ")).")
    }
}
