import BattleCore
import BattleUI
import SwiftUI

// The user's word against the file's on what is a shadow: the button on a copy's row, the mark that stays there, and the list of all.

extension AppModel {
    /// What the copy would be if its shadow mark is wrong. Nil if it was typed in, which has a switch for that, or if there is none.
    func opposite(of copy: OwnedCopy) -> Species? { isTypedIn(copy) ? nil : game?.species.opposite(of: copy.pokemon) }

    func correctShadow(_ copy: OwnedCopy, to species: Species) async {
        await changeCorrections(ShadowCorrection.notice(copy.pokemon, as: species)) { try $0.correctShadow(copy.id) }
    }

    func removeCorrection(_ correction: ShadowCorrection) async {
        await changeCorrections("Correction removed: \(correction.title).") { $0.removeCorrection(correction.id) }
    }

    private func changeCorrections(_ text: String, _ change: @escaping @Sendable (inout UserData) throws -> Void) async {
        let before = data.shadowCorrections
        guard await self.change(change) else { return }
        intake.notice = Notice(text: text, symbol: "pencil.circle.fill") { [weak self] in await self?.change { $0.restoreCorrections(before) } }
    }
}

/// On the open row of a copy. Nothing if there is nothing to correct.
struct CorrectionButton: View {
    @Environment(AppModel.self) private var model
    let copy: OwnedCopy
    @Environment(\.dynamicTypeSize) private var type
    /// Corrected, a copy leaves the page, and the next one can open with its button under the same finger.
    @State private var shownSince = ContinuousClock.now

    var body: some View {
        if let species = model.opposite(of: copy) {
            let offer = ShadowCorrection.offer(for: copy.pokemon)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
            layout {
                Text("Not right?").typeRole(.detail).foregroundStyle(.inkSoft).accessibilityHidden(true)
                Button(offer) {
                    guard shownSince.duration(to: .now) > .seconds(0.7) else { return }
                    Task { await model.correctShadow(copy, to: species) }
                }
                    .buttonStyle(.inline)
                    .accessibilityLabel("Not right? \(offer)")
                    .accessibilityHint("Counts it as \(species.name) from now on")
                    .accessibilityIdentifier("pokemon.copy.correct")
            }
        }
    }
}

/// Wherever a copy is listed, so that what differs from the file is never hidden.
struct CorrectedMark: View {
    static let text = "Corrected by you"

    var body: some View {
        Label(Self.text, systemImage: "pencil").typeRole(.chip).foregroundStyle(.inkSoft)
    }
}

/// All corrections, each with what became of it in the last import.
struct CorrectionRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let states = model.data.correctionStates
        ForEach(model.data.shadowCorrections) { correction in
            VStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(correction.title).typeRole(.rowName).foregroundStyle(.ink)
                    Text(correction.detail(states[correction.id] ?? .noCopy)).typeRole(.detail).foregroundStyle(.inkSoft)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("entries.correction")
                Button("Remove") { Task { await model.removeCorrection(correction) } }
                    .buttonStyle(.inline)
                    .accessibilityLabel("Remove the correction of \(correction.title)")
                    .accessibilityIdentifier("entries.correction.remove")
            }
        }
    }
}
