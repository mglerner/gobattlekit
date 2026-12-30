import BattleCore
import BattleUI
import SwiftUI

/// The three that the next round is against, and the way in.
struct NextTeamCard: View {
    /// Nil while it is read.
    let roster: Roster?
    @Environment(AppModel.self) private var model
    @Environment(\.zoomNamespace) private var namespace
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let league = model.league, team = roster.map(model.practice.team) ?? []
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Next team").typeRole(.hero).accessibilityAddTraits(.isHeader)
                Text("Read types, count moves, call the throw.").typeRole(.detail).opacity(0.9)
            }
            if type.isAccessibilitySize {
                TeamTiles(team: team)
            } else {
                TeamBanner(team: team).frame(height: 124).padding(.horizontal, -heroPadding)
            }
            Button { model.router.quiz = .team(from: namespace.map { ZoomSource(id: "team", namespace: $0) }) } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(SolidButtonStyle(isOnHero: true))
            .disabled(team.isEmpty)
            .accessibilityHint("Starts a round of \(Round.length) questions")
            .accessibilityIdentifier("practice.team.play")
        }
        .heroCard(.hero(league))
        .modifier(Source(namespace: namespace))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice.team")
    }

    private struct Source: ViewModifier {
        let namespace: Namespace.ID?
        func body(content: Content) -> some View {
            if let namespace { content.matchedTransitionSource(id: "team", in: namespace) } else { content }
        }
    }
}

/// Three Pokemon in slanted bands of their types' colors.
private struct TeamBanner: View {
    let team: [Opponent]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(team) { one in
                VStack(spacing: Spacing.s) {
                    Image(systemName: (one.types.first ?? .normal).symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 50, height: 42)
                    // "Quagsire (Shadow)" on two lines.
                    let form = one.name.firstIndex(of: "(")
                    VStack(spacing: 0) {
                        Text(form.map { one.name[..<$0].trimmingCharacters(in: .whitespaces) } ?? one.name).typeRole(.rowName)
                        if let form { Text(one.name[form...]).typeRole(.note) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).frame(height: 40, alignment: form == nil ? .center : .top)
                }
                .padding(.horizontal, 10).padding(.top, Spacing.m)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(one.name)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                ForEach(team.indices, id: \.self) { index in
                    Band(index: index, count: team.count, slope: 0.3).fill(LinearGradient.hero(team[index].types))
                    if index > 0 { Band.Edge(index: index, count: team.count, slope: 0.3).stroke(.white.opacity(0.85), lineWidth: 2) }
                }
                LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .top, endPoint: .center)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }
}

/// Three Pokemon side by side: the symbol of the type, and the name.
struct TeamTiles: View {
    let team: [Opponent]
    var size: Double = 56
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.s))
        layout {
            ForEach(team) { one in
                let inner = type.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: Spacing.m)) : AnyLayout(VStackLayout(spacing: Spacing.s))
                inner {
                    TypeTile(one.types, size: size)
                        .overlay { RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).stroke(.white.opacity(0.7), lineWidth: 1.5) }
                    Text(one.name).typeRole(.number).multilineTextAlignment(type.isAccessibilitySize ? .leading : .center).lineLimit(2).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .center)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
