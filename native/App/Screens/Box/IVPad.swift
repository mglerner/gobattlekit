import BattleUI
import SwiftUI

/// Three IVs and an optional CP, and one key for every value from 0 to 15.
struct IVPad: View {
    @Binding var ivs: [Int?]
    /// The stat that the next key goes into.
    @Binding var slot: Int
    @Binding var cp: String
    @FocusState.Binding var isTypingCP: Bool
    /// Folded away once all three are in, to leave the room to the answer. A field brings them back.
    @Binding var showsKeys: Bool
    @Environment(\.dynamicTypeSize) private var type

    private static let stats = ["Attack", "Defense", "HP"]

    var body: some View {
        VStack(spacing: Spacing.m) {
            if type.isAccessibilitySize {
                Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
                    GridRow { stat(0); stat(1) }
                    GridRow { stat(2); cpField }
                }
            } else {
                HStack(spacing: Spacing.s) {
                    ForEach(0..<3) { stat($0) }
                    cpField
                }
            }
            if !isTypingCP && showsKeys { keys }
        }
    }

    private func stat(_ index: Int) -> some View {
        let isSelected = slot == index && !isTypingCP && showsKeys
        return Button {
            slot = index
            isTypingCP = false
            showsKeys = true
        } label: {
            cell(Self.stats[index], isSelected: isSelected) {
                Text(ivs[index].map(String.init) ?? "-").typeRole(.figure).foregroundStyle(ivs[index] == nil ? .quietMark : .ink)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Self.stats[index]) IV")
        .accessibilityValue(ivs[index].map(String.init) ?? "Empty")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(showsKeys ? "" : "Shows the keys")
        .accessibilityAdjustableAction { direction in
            slot = index
            switch direction {
            case .increment: ivs[index] = min((ivs[index] ?? -1) + 1, 15)
            case .decrement: ivs[index] = max((ivs[index] ?? 16) - 1, 0)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("check.iv.\(Self.stats[index].lowercased())")
    }

    private var cpField: some View {
        cell("CP", isSelected: isTypingCP) {
            TextField("CP", text: $cp, prompt: Text("Any").foregroundStyle(.quietMark))
                .typeRole(.figure).foregroundStyle(.ink)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .focused($isTypingCP)
                .onChange(of: cp) { cp = String(cp.filter { $0.isASCII && $0.isNumber }.prefix(5)) }
                .accessibilityLabel("CP, optional")
                .accessibilityIdentifier("check.cp")
        }
        .onTapGesture { isTypingCP = true }
    }

    /// A name over a value.
    private func cell(_ name: String, isSelected: Bool, @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 0) {
            // The only text that gets smaller to fit: "Defense" at the very largest size.
            Text(name).typeRole(.note).foregroundStyle(.inkSoft).lineLimit(1).minimumScaleFactor(0.7)
            value()
        }
        .padding(Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 52)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(isSelected ? Color.brand : .quietMark.opacity(0.4), lineWidth: isSelected ? 2.5 : 1)
        }
        .contentShape(.rect)
    }

    private var keys: some View {
        Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
            ForEach(0..<4) { row in
                GridRow { ForEach(0..<4) { column in key(row * 4 + column) } }
            }
        }
    }

    private func key(_ value: Int) -> some View {
        Button {
            ivs[slot] = value
            slot = min(slot + 1, 2)
            if !ivs.contains(nil) { showsKeys = false }
        } label: {
            Text("\(value)").typeRole(.figure).foregroundStyle(.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(.well, in: .rect(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("check.key.\(value)")
    }
}
