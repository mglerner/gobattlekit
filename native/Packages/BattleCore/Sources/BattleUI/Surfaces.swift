import BattleCore
import SwiftUI

extension View {
    /// The one kind of box that things stand on.
    public func card(padding: CGFloat = Spacing.l) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { CardShape() }
    }

    /// A card in the colors of a species or a league, for the answer that a screen is for. Text on it is white.
    /// - Parameter symbol: Large and faint in the corner.
    public func heroCard(_ gradient: LinearGradient, symbol: String? = nil) -> some View {
        padding(heroPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background {
                RoundedRectangle(cornerRadius: Radius.card + 6, style: .continuous).fill(gradient)
                    .overlay(alignment: .topTrailing) {
                        if let symbol {
                            Image(systemName: symbol).font(.system(size: 150, weight: .bold)).foregroundStyle(.white.opacity(0.1))
                                .rotationEffect(.degrees(-12)).offset(x: 34, y: -22)
                        }
                    }
                    .clipShape(.rect(cornerRadius: Radius.card + 6, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                    .accessibilityHidden(true)
            }
    }

    /// Behind a whole screen: the canvas, with a glow at the top.
    public func screenBackground(_ glow: Color = .brand, isSoft: Bool = false) -> some View { background { ScreenBackground(glow: glow, isSoft: isSoft) } }
}

/// Inside a hero card.
public let heroPadding = Spacing.l + 4

private struct CardShape: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.card)
            .stroke(.hairline, lineWidth: 0.5)
            .shadow(color: Color(.sRGB, red: 0.05, green: 0.13, blue: 0.22, opacity: 0.07), radius: 10, y: 4)
    }
}

public struct ScreenBackground: View {
    let glow: Color
    /// Behind rows, which a strong glow swallows in dark mode.
    let isSoft: Bool
    @Environment(\.colorScheme) private var scheme

    public init(glow: Color = .brand, isSoft: Bool = false) { (self.glow, self.isSoft) = (glow, isSoft) }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.canvas
            LinearGradient(colors: [glow.opacity(isSoft && scheme == .dark ? 0.1 : 0.2), glow.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 320)
        }
        .ignoresSafeArea()
    }
}

/// The symbol that a row opens a page.
public struct Chevron: View {
    public init() {}
    public var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.quietMark).accessibilityHidden(true)
    }
}
