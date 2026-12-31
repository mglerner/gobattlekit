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
            if let wall = quizzes?.wall(model.league, model.data, on: model.environment.today()) {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    legend(wall)
                    ForEach(wall.sections, id: \.self) { section in
                        VStack(alignment: .leading, spacing: Spacing.m) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(section.title).typeRole(.section).foregroundStyle(.ink)
                                Spacer(minLength: Spacing.s)
                                Text(wall.countText(in: section)).typeRole(.number).foregroundStyle(.inkSoft)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(section.title). \(wall.countText(in: section)) known.")
                            .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s, alignment: .top), count: type.isAccessibilitySize ? 2 : 5), spacing: Spacing.l) {
                                ForEach(section.places, id: \.self) { tile($0, wall) }
                            }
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

    private func tile(_ index: Int, _ wall: WallState) -> some View {
        let tile = wall.tiles[index], name = SplitName(tile.species.name)
        return VStack(spacing: 5) {
            WallTile(tile.species.types, tile.standing, isDue: tile.isDue, isShadow: name.form?.contains("Shadow") == true, size: 54)
            VStack(spacing: 0) {
                Text(name.name).typeRole(.note).foregroundStyle(tile.standing == .notMet ? .inkSoft : .ink)
                if let form = name.form { Text(form).typeRole(.note).foregroundStyle(.inkSoft) }
            }
            .multilineTextAlignment(.center).lineLimit(type.isAccessibilitySize ? 2 : 1).minimumScaleFactor(type.isAccessibilitySize ? 0.5 : 0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wall.spoken(index))
        .accessibilityIdentifier("wall.tile.\(index)")
    }

    /// What the three shapes mean, with how many there are of each.
    private func legend(_ wall: WallState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(wall.title).typeRole(.section).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("wall.count")
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                ForEach(WallState.Standing.allCases, id: \.self) { standing in
                    HStack(spacing: 5) {
                        WallTile([.water], standing, size: 22)
                        Text("\(standing.text) \(wall.count(standing))").typeRole(type.isAccessibilitySize ? .number : .chip).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
                if wall.dueCount > 0 {
                    HStack(spacing: 5) {
                        Circle().fill(.gold).stroke(.ink.opacity(0.35), lineWidth: 1).frame(width: 10, height: 10).frame(width: type.isAccessibilitySize ? 22 : 10)
                        Text("\(WallState.dueText) \(wall.dueCount)").typeRole(type.isAccessibilitySize ? .number : .chip).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(wall.isUnlit ? WallState.invitationDetail : WallState.knownGloss).typeRole(.note).foregroundStyle(.inkSoft)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
