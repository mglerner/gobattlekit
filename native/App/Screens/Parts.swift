import BattleUI
import SwiftUI

// What several screens are made of. The components without words are in BattleUI.

/// False for pictures, which must not show something half drawn.
var hasMotion: Bool {
    #if DEBUG
    !Harness.isSet("-noAnimations")
    #else
    true
    #endif
}

extension String {
    /// For large text: no short word alone on the last line, and no "CP" away from its number. Only where VoiceOver and the tests get
    /// other text, because the spaces are not plain ones.
    var tidy: String {
        var text = replacing(" CP", with: "\u{A0}CP")
        if let space = text.lastIndex(of: " "), text.distance(from: space, to: text.endIndex) < 8 { text.replaceSubrange(space...space, with: "\u{A0}") }
        return text
    }
}

/// Counts up to a number when it appears. At once with Reduce Motion.
struct CountUp: View {
    let value: Int
    let text: (Int) -> String
    @State private var shown: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ value: Int, text: @escaping (Int) -> String) { (self.value, self.text) = (value, text) }

    var body: some View {
        let isStill = reduceMotion || !hasMotion
        Text(text(isStill ? value : shown ?? 0))
            .contentTransition(.numericText(value: Double(shown ?? 0)))
            .onAppear { if !isStill { withAnimation(.easeOut(duration: 0.6)) { shown = value } } }
            .onChange(of: value) { withAnimation(isStill ? nil : Motion.settle) { shown = value } }
    }
}

/// "Ready to build (12)" over a group of rows, and what that means.
struct GroupHeader: View {
    let title: String
    let count: Int?
    let note: String?

    init(_ title: String, count: Int? = nil, note: String? = nil) { (self.title, self.count, self.note) = (title, count, note) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title + (count.map { " (\($0.formatted(.count)))" } ?? "")).typeRole(note == nil ? .chip : .rowName).foregroundStyle(note == nil ? .inkSoft : .ink)
                .accessibilityAddTraits(.isHeader)
            if let note { Text(note).typeRole(.note).foregroundStyle(.inkSoft) }
        }
        .padding(.top, Spacing.l).padding(.horizontal, Spacing.xs)
    }
}

/// A card that opens a page.
struct LinkRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: Spacing.m) {
            if let symbol, !type.isAccessibilitySize {
                Image(systemName: symbol).foregroundStyle(.brand).frame(width: 28).accessibilityHidden(true)
            }
            LinkText(title: title, detail: detail)
        }
        .card(padding: Spacing.m)
        .accessibilityElement(children: .combine)
    }
}

struct LinkText: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).typeRole(.rowName).foregroundStyle(.ink)
            if let detail { Text(detail).typeRole(.detail).foregroundStyle(.inkSoft) }
        }
        .multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        Chevron()
    }
}

/// For a card that is a button as a whole.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).modifier(Press(isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == RowButtonStyle { static var row: RowButtonStyle { RowButtonStyle() } }

extension FormatStyle where Self == CountStyle {
    static var count: CountStyle { CountStyle() }
}

/// Digits are grouped only above 9999: "3000", "12,000".
struct CountStyle: FormatStyle {
    func format(_ value: Int) -> String {
        value.formatted(.number.grouping(abs(value) > 9999 ? .automatic : .never).locale(Locale(identifier: "en_US")))
    }
}

/// Says that something is missing, not zero.
struct HatchBand: View {
    var body: some View { Hatch().stroke(.quietMark, lineWidth: 1).frame(height: 10).clipped().accessibilityHidden(true) }
}

/// Opens in place what only some want to know.
struct Disclosure<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, @ViewBuilder content: () -> Content) { (self.title, self.content) = (title, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.open) { isOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
            }
            .buttonStyle(.inline)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen { VStack(alignment: .leading, spacing: Spacing.xs) { content }.typeRole(.detail).foregroundStyle(.inkSoft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// For the system's lists and forms: rounded groups on the app's background. Their contents go in `Rows`.
    func groupedLook(_ glow: Color = .brand) -> some View {
        listStyle(.insetGrouped).scrollContentBackground(.hidden).screenBackground(glow, isSoft: true)
    }
}

/// The contents of a list or form.
struct Rows<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Group { content }.listRowBackground(Color.row) }
}
