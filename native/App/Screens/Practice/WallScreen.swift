import BattleCore
import BattleUI
import SwiftUI

/// All of the wall, with names.
struct WallScreen: View {
    @Environment(AppModel.self) private var model
    @State private var quizzes: Quizzes?
    @State private var position = ScrollPosition()
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            if let wall = quizzes?.wall(model.league, model.data) {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    legend(wall)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s, alignment: .top), count: type.isAccessibilitySize ? 2 : 5), spacing: Spacing.l) {
                        ForEach(wall.tiles.indices, id: \.self) { index in
                            let tile = wall.tiles[index]
                            VStack(spacing: 5) {
                                WallTile(tile.species.types, tile.standing, size: 50)
                                Text(tile.species.name).typeRole(.note).foregroundStyle(tile.standing == .notMet ? .inkSoft : .ink)
                                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(wall.spoken(index))
                            .accessibilityIdentifier("wall.tile.\(index)")
                        }
                    }
                    let day = model.updates.status.rankingsDay
                    if !day.isEmpty { Text("The top \(Rankings.topCount) of PvPoke's rankings as of \(dateText(day)), best first.").typeRole(.note).foregroundStyle(.inkSoft) }
                }
                .padding(Spacing.l)
            }
        }
        .scrollPosition($position)
        .screenBackground(model.league.accent)
        .navigationTitle("Top \(Rankings.topCount)")
        .navigationBarTitleDisplayMode(.inline)
        .holdsReadiness(while: quizzes == nil)
        .task(id: model.quizDataVersion) {
            quizzes = try? await model.quizzes()
            #if DEBUG
            Harness.scrollToEnd { position.scrollTo(edge: .bottom) }
            #endif
        }
        .onAppear { quizzes = quizzes ?? model.quizzesRead }
        .accessibilityIdentifier("wall")
    }

    /// What the three shapes mean, with how many there are of each.
    private func legend(_ wall: WallState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(wall.isUnlit ? WallState.invitation : wall.countText).typeRole(.section).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("wall.count")
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.l))
            layout {
                ForEach(WallState.Standing.allCases, id: \.self) { standing in
                    HStack(spacing: 7) {
                        WallTile([.water], standing, size: 22)
                        Text("\(standing.text) \(wall.count(standing))").typeRole(.number).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text(WallState.knownGloss).typeRole(.note).foregroundStyle(.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
