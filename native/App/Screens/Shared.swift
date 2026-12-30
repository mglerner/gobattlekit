import BattleUI
import SwiftUI

/// An honest stand-in for a tab that does nothing yet.
struct NotBuilt: View {
    let title: String
    let plan: String

    init(_ title: String, _ plan: String) { (self.title, self.plan) = (title, plan) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Not built yet").typeRole(.section).foregroundStyle(.ink)
                Text(plan).typeRole(.body).foregroundStyle(.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .navigationTitle(title)
        .accessibilityIdentifier("\(title.lowercased()).notbuilt")
    }
}
