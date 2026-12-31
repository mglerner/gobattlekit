import BattleCore
import BattleUI
import SwiftUI

/// The next team, what the user knows of the top 100, and the drills: one screen.
struct PracticeScreen: View {
    @Environment(AppModel.self) private var model
    @State private var quizzes: Quizzes?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                let today = model.environment.today(), team = quizzes?.teams[model.league]?.nextTeam(model.data.mastery ?? Mastery(), on: today) ?? []
                NextTeamCard(team: team)
                if let wall = quizzes?.wall(model.league, model.data, on: today) { WallCard(wall: wall, next: Set(team.map(\.id))) }
                Drills()
            }
            .padding(.horizontal, Spacing.l).padding(.top, Spacing.xs).padding(.bottom, Spacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .screenBackground(model.league.accent)
        .navigationTitle("Practice")
        .holdsReadiness(while: quizzes == nil)
        .task(id: model.quizDataVersion) {
            quizzes = try? await model.quizzes()  // a round that is opened says why not
            model.quizzesRead = quizzes
        }
        .task { await EffectShaders.prepare() }
        .accessibilityIdentifier("practice")
    }
}

/// The first thirty tiles of the wall. Leads to all of it.
private struct WallCard: View {
    let wall: WallState
    /// The next team, which has a ring.
    let next: Set<SpeciesID>
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        RouteLink(route: .wall) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text(wall.title).typeRole(.rowName).foregroundStyle(.ink)
                        .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
                    if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                    HStack(spacing: 4) {
                        Text(wall.allText)
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .typeRole(.number).foregroundStyle(.brand).fixedSize()
                }
                // Cut to whole rows, whatever the width of the phone.
                WallGrid(columns: 10, spacing: 6) {
                    ForEach(wall.tiles.prefix(30)) { tile in
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay {
                                GeometryReader { geometry in
                                    WallTile(tile.species.types, tile.standing, isShadow: SplitName(tile.species.name).form?.contains("Shadow") == true, size: geometry.size.width)
                                        .overlay {
                                            if next.contains(tile.id) {
                                                RoundedRectangle(cornerRadius: geometry.size.width * 0.3 + 2, style: .continuous).strokeBorder(.ink, lineWidth: 2).padding(-2.5)
                                            }
                                        }
                                }
                            }
                    }
                }
                Text(wall.isUnlit ? WallState.invitationDetail : WallState.knownGloss).typeRole(.note).foregroundStyle(.inkSoft)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .card(padding: Spacing.m)
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wall.isUnlit ? "\(wall.title). \(wall.tallyText). \(WallState.invitationDetail)" : "\(wall.title) \(wall.tallyText). \(WallState.knownGloss)")
        .accessibilityHint("Shows \(wall.allText.lowercased())")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("practice.wall")
    }
}

/// Ten questions of one kind.
private struct Drills: View {
    @Environment(AppModel.self) private var model
    @Environment(\.zoomNamespace) private var namespace
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            ForEach(Round.Drill.allCases, id: \.self) { drill in
                let kind = Round.Kind.drill(drill)
                Button { model.router.quiz = QuizRequest(kind: kind, source: namespace.map { ZoomSource(id: drill.rawValue, namespace: $0) }) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Image(systemName: drill.symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 28, height: 28).background(drill.tint, in: .rect(cornerRadius: 9, style: .continuous)).accessibilityHidden(true)
                            Text(drill.title).typeRole(.rowName).foregroundStyle(.ink)
                        }
                        Text(drill.hint).typeRole(.note).foregroundStyle(.inkSoft)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.card).stroke(.hairline, lineWidth: 1) }
                    .modifier(QuizSource(id: drill.rawValue, namespace: namespace))
                }
                .buttonStyle(.row)
                .accessibilityLabel(drill.title)
                .accessibilityHint("\(drill.hint). Starts a drill of \(Round.drillLength) questions")
                .accessibilityIdentifier("practice.drill.\(drill.rawValue)")
            }
        }
    }
}
