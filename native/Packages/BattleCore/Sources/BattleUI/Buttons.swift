import SwiftUI

// Three kinds, and no others: solid for the one main action of a screen, outlined for the rest, plain for what stands
// in a line of text.

/// The one main action.
public struct SolidButtonStyle: ButtonStyle {
    let isOnHero: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameter isOnHero: White, for a hero card or a stage, where the brand color would sink in.
    public init(isOnHero: Bool = false) { self.isOnHero = isOnHero }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.typeRole(.rowName).multilineTextAlignment(.center)
            .foregroundStyle(isOnHero ? Palette.ink.light.color : isEnabled ? .onBrand : .inkSoft)
            .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isOnHero ? Color.white : isEnabled ? Color.brand : .well)
            .clipShape(.rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect)
            .modifier(Press(isPressed: configuration.isPressed))
    }
}

public struct OutlinedButtonStyle: ButtonStyle {
    let isOnHero: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameter isOnHero: White, on a stage.
    public init(isOnHero: Bool = false) { self.isOnHero = isOnHero }

    private var color: Color { isOnHero ? .white : .brand }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.typeRole(.rowName).multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? color : .inkSoft)
            .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            .frame(minHeight: minimumTouchSize)
            .background { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(color.opacity(isEnabled ? 0.1 : 0)) }
            .overlay { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(isEnabled ? color.opacity(0.7) : .hairline, lineWidth: 1.5) }
            .contentShape(.rect)
            .modifier(Press(isPressed: configuration.isPressed))
    }
}

/// "Show all 12 copies"
public struct InlineButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.typeRole(.rowName).multilineTextAlignment(.leading).foregroundStyle(.brand)
            .frame(minHeight: minimumTouchSize)
            .contentShape(.rect)
            .modifier(Press(isPressed: configuration.isPressed))
    }
}

/// Gives way under the finger.
public struct Press: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isPressed: Bool) { self.isPressed = isPressed }

    public func body(content: Content) -> some View {
        content.opacity(isPressed ? 0.75 : 1).scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : Motion.press, value: isPressed)
    }
}

extension ButtonStyle where Self == SolidButtonStyle { public static var solid: SolidButtonStyle { SolidButtonStyle() } }
extension ButtonStyle where Self == OutlinedButtonStyle { public static var outlined: OutlinedButtonStyle { OutlinedButtonStyle() } }
extension ButtonStyle where Self == InlineButtonStyle { public static var inline: InlineButtonStyle { InlineButtonStyle() } }

/// How things move. Every use must do without when Reduce Motion is on.
public enum Motion {
    public static let press = Animation.snappy(duration: 0.18)
    /// Something opens or changes places.
    public static let open = Animation.snappy(duration: 0.32)
    /// A mark, a ring or a dot finds its place.
    public static let settle = Animation.spring(duration: 0.55, bounce: 0.22)
}
