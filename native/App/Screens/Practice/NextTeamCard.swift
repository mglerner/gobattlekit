import BattleCore
import BattleUI
import SwiftUI

/// The three that the next round is against, and the way in.
struct NextTeamCard: View {
    /// Empty while the questions are read.
    let team: [Opponent]
    /// Counts of theirs that come up again today.
    let due: Int
    @Environment(AppModel.self) private var model
    @Environment(\.zoomNamespace) private var namespace
    @Environment(\.dynamicTypeSize) private var type
    /// Light passes over the three once when they appear.
    @State private var isSwept = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Next team").typeRole(.hero).accessibilityAddTraits(.isHeader)
                Text(Round.teamText(model.league, due: due)).typeRole(type.isAccessibilitySize ? .note : .detail).opacity(0.92)
                    .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(type.isAccessibilitySize ? 1 : 0.7)
            }
            if type.isAccessibilitySize {
                TeamTiles(team: team)
            } else {
                TeamBanner(team: team).sheen(strength: 0.35, isOn: isSwept).frame(height: 176).padding(.horizontal, -heroPadding)
            }
            Button { model.router.quiz = QuizRequest(kind: .team, source: namespace.map { ZoomSource(id: "team", namespace: $0) }) } label: {
                Label("Play", systemImage: "play.fill").font(.system(size: type.isAccessibilitySize ? 34 : 20, weight: .heavy, design: .rounded))
            }
            .buttonStyle(SolidButtonStyle(isOnHero: true))
            .disabled(team.isEmpty)
            .accessibilityHint("Starts a round of \(Round.length) questions")
            .accessibilityIdentifier("practice.team.play")
        }
        .heroCard(.hero(model.league))
        .modifier(QuizSource(id: "team", namespace: namespace))
        .task(id: team.isEmpty) {
            guard !team.isEmpty else { return }
            try? await Task.sleep(for: .seconds(0.4))
            isSwept = true
            try? await Task.sleep(for: .seconds(1.25))
            isSwept = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice.team")
    }
}

/// Three Pokemon in slanted bands of their types' colors.
private struct TeamBanner: View {
    let team: [Opponent]
    private static let slope = 0.24

    var body: some View {
        ZStack {
            TeamBands(team: team, slope: Self.slope)
            LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center)
            GeometryReader { geometry in
                InBands(slope: Self.slope, y: 0.38) {
                    ForEach(team) { one in
                        let type = one.types.first ?? .normal
                        Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 62, height: 56).scaleEffect(type.symbolScale)
                    }
                }
                TeamNames(team: team, slope: Self.slope, y: 0.76)
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(team.map(\.name).joined(separator: ", "))
        .accessibilityIdentifier("practice.team.names")
    }
}

/// Three Pokemon under each other, for accessibility text sizes: the symbol of the type, and the name.
private struct TeamTiles: View {
    let team: [Opponent]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ForEach(team) { one in
                HStack(spacing: Spacing.m) {
                    TypeTile(one.types, size: 56).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.7), lineWidth: 1.5) }
                    Text(one.name).typeRole(.number).lineLimit(2).minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
