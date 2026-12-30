import SwiftUI

// Color marks a difference you can act on; everything else is quiet. So `gain` and `loss` are the only
// saturated colors, the app's tint is the text color, and type chips are the one small exception.

/// An opaque sRGB color as numbers, so that contrast can be computed and tested.
struct RGB: Hashable, Sendable {
    let r, g, b: Double

    init(_ hex: UInt32) {
        (r, g, b) = (Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    /// WCAG relative luminance.
    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast ratio, 1 to 21.
    func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// A light/dark pair.
struct Swatch: Hashable, Sendable {
    let light, dark: RGB
    var opacity = 1.0

    var color: Color {
        #if canImport(UIKit)
        func platform(_ c: RGB) -> UIColor { UIColor(red: c.r, green: c.g, blue: c.b, alpha: opacity) }
        let light = platform(light), dark = platform(dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
        #else
        func platform(_ c: RGB) -> NSColor { NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: opacity) }
        let light = platform(light), dark = platform(dark)
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
        #endif
    }
}

enum Palette {
    // The first three repeat the iPhone's system colors, which iOS uses itself.
    static let surface = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x000000))
    static let surfaceRaised = Swatch(light: RGB(0xF2F2F7), dark: RGB(0x1C1C1E))
    static let ink = Swatch(light: RGB(0x000000), dark: RGB(0xFFFFFF))
    /// Darker than the system's secondary label, which is only 3.4:1 on white.
    static let inkSoft = Swatch(light: RGB(0x5F5F66), dark: RGB(0xA3A3AB))
    static let gain = Swatch(light: RGB(0x0B5CC4), dark: RGB(0x6FB2FF))
    static let onGain = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x04203F))
    static let loss = Swatch(light: RGB(0xA34A00), dark: RGB(0xFFA95C))
}

extension ShapeStyle where Self == Color {
    #if os(iOS)
    public static var surface: Color { Color(uiColor: .systemBackground) }
    public static var surfaceRaised: Color { Color(uiColor: .secondarySystemBackground) }
    public static var ink: Color { Color(uiColor: .label) }
    #else
    public static var surface: Color { Palette.surface.color }
    public static var surfaceRaised: Color { Palette.surfaceRaised.color }
    public static var ink: Color { Palette.ink.color }
    #endif
    /// Notes and units.
    public static var inkSoft: Color { Palette.inkSoft.color }
    /// A target met, a matchup gained. Always a filled shape.
    public static var gain: Color { Palette.gain.color }
    /// On a `gain` fill.
    public static var onGain: Color { Palette.onGain.color }
    /// A matchup lost to another copy. Always a hollow shape. A missed target is not a loss: it is quiet text.
    public static var loss: Color { Palette.loss.color }
    /// Rules and outlines.
    public static var hairline: Color { ink.opacity(0.2) }
    /// Marks that must be seen but not stand out: 3:1 against the surface or more.
    public static var quietMark: Color { ink.opacity(0.55) }
}

public enum Spacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 28
}

/// Smallest touch target.
public let minimumTouchSize: CGFloat = 44
