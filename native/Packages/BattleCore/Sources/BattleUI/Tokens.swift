import BattleCore
import SwiftUI

// The colors start from those of the Python app (src/gobattlekit/theme.py): teal for actions, yellow for scores, navy
// surfaces, and blue, gold and purple for the leagues. Each has a light and a dark variant here.
//
// Color says what a thing is (its type, its league) or what to do with it. What a verdict is, is always told by
// shape as well: a gain is filled, a loss hollow.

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

    /// Dark enough for white on it: 5.2 for text, 3.2 for large symbols. Purer first, so that the darker shade is not muddy.
    func behindWhite(_ contrast: Double) -> RGB {
        let gray = (r + g + b) / 3
        func purer(_ c: Double) -> Double { min(max(gray + (c - gray) * 1.35, 0), 1) }
        var color = RGB(purer(r), purer(g), purer(b))
        while color.contrast(with: RGB(0xFFFFFF)) < contrast { color = RGB(color.r * 0.97, color.g * 0.97, color.b * 0.97) }
        return color
    }

    init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    func mixed(with other: RGB, _ share: Double) -> RGB {
        RGB(r + (other.r - r) * share, g + (other.g - g) * share, b + (other.b - b) * share)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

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
    static let canvas = Swatch(light: RGB(0xEEF3F9), dark: RGB(0x06121F))
    static let arena = Swatch(light: RGB(0xEEF3F9), dark: RGB(0x000000))
    static let card = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x0F2538))
    /// Inside a card: fields, tiles and keys.
    static let well = Swatch(light: RGB(0xE7EEF6), dark: RGB(0x1B374F))
    /// The face of an answer key: it has to stand off black in the dark.
    static let key = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x1B374F))
    /// A row of a system list, which has no outline: lighter than a card in dark mode, to stand off the background.
    static let row = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x15304A))
    static let ink = Swatch(light: RGB(0x0D2137), dark: RGB(0xF5FAFF))
    static let inkSoft = Swatch(light: RGB(0x4A5D73), dark: RGB(0xAEC1D4))
    static let brand = Swatch(light: RGB(0x00738A), dark: RGB(0x2BD0E8))
    static let onBrand = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x04212C))
    static let gain = Swatch(light: RGB(0x0A7340), dark: RGB(0x4FDC92))
    static let onGain = Swatch(light: RGB(0xFFFFFF), dark: RGB(0x04281A))
    static let loss = Swatch(light: RGB(0xA84300), dark: RGB(0xFFA766))
    /// Fills only: streaks and best scores. Text on it is `onGold`.
    static let gold = Swatch(light: RGB(0xFFCC00), dark: RGB(0xFFD22E))
    static let onGold = Swatch(light: RGB(0x3A2B00), dark: RGB(0x3A2B00))
    /// Gold for text and small marks.
    static let goldInk = Swatch(light: RGB(0x7F5700), dark: RGB(0xFFD75A))
    static let danger = Swatch(light: RGB(0xC22724), dark: RGB(0xFF8A85))

    static func league(_ league: League) -> Swatch {
        switch league {
        case .great: Swatch(light: RGB(0x1565C0), dark: RGB(0x74B4FF))
        case .ultra: Swatch(light: RGB(0x7F5700), dark: RGB(0xFFC145))
        case .master: Swatch(light: RGB(0x6A1B9A), dark: RGB(0xD0A0FF))
        }
    }

    /// The colors of a gradient that white text can stand on.
    static func hero(_ league: League) -> [RGB] {
        switch league {
        case .great: [RGB(0x1565C0), RGB(0x123A8C)]
        case .ultra: [RGB(0x9A5B00), RGB(0x8A3D12)]
        case .master: [RGB(0x6A1B9A), RGB(0x34318F)]
        }
    }

    static let timing = [RGB(0x6A3FB5), RGB(0x24408E)]
    static let typeQuiz = [RGB(0xB3264F), RGB(0x6A1B7A)]

    /// Hand-picked for the types whose own color turns gray, muddy or olive when it gets dark enough for white text: from the light, over the
    /// middle, to the dark end. Nil for the others.
    static func ramp(_ type: PokemonType) -> [RGB]? {
        let colors: [UInt32]
        switch type {
        case .steel: colors = [0x2A6F92, 0x1B4A78, 0x14285C]
        case .dark: colors = [0x5A4A78, 0x3A3060, 0x1A1838]
        case .normal: colors = [0x8A5F4E, 0x6B4450, 0x3E2C4C]
        case .electric: colors = [0xA85A00, 0x8C4200, 0x5A2348]
        case .ice: colors = [0x007A94, 0x0A5C8C, 0x1A3A7A]
        case .rock: colors = [0x8A6420, 0x6E4A1E, 0x42303A]
        case .ground: colors = [0xA2561C, 0x7E3E1C, 0x4A2430]
        case .flying: colors = [0x4F68C4, 0x3F50A8, 0x2C2F7C]
        default: return nil
        }
        return colors.map(RGB.init)
    }

    private static let navy = RGB(0x0D2137)

    /// Of one type, from light to dark.
    static func stage(_ type: PokemonType) -> [RGB] {
        let first = type.swatch.light.behindWhite(5.2)
        return ramp(type) ?? [first, first.mixed(with: navy, 0.22), first.mixed(with: navy, 0.45)]
    }

    static func hero(_ types: [PokemonType]) -> [RGB] {
        let first = types.first ?? .normal
        guard types.count > 1 else { return stage(first) }
        // By a darker shade of the first, because blue and brown, say, meet in gray.
        return (ramp(first) ?? Array(stage(first).prefix(2))) + [ramp(types[1])?[1] ?? types[1].swatch.light.behindWhite(5.2)]
    }

    /// Fills the screen for a moment, under large white words: near the point where it starts, and far from it.
    /// Hand-picked where the stage is too: brighter than its light end and as pure, never mixed with white.
    static func flood(_ type: PokemonType) -> [RGB] {
        let colors: [UInt32]
        switch type {
        case .steel: colors = [0x2F86B5, 0x0F2350]
        case .dark: colors = [0x8664D6, 0x231A5C]
        case .normal: colors = [0xB8705A, 0x4A2048]
        case .electric: colors = [0xC87000, 0x5A1E48]
        case .ice: colors = [0x008CB4, 0x0C3A8C]
        case .rock: colors = [0xA87A18, 0x4A2438]
        case .ground: colors = [0xC8641A, 0x5A1C34]
        case .flying: colors = [0x5A7AE6, 0x26288C]
        default: return [type.swatch.light.behindWhite(PokemonType.floodContrast), type.swatch.light.behindWhite(5.2)]
        }
        return colors.map(RGB.init)
    }
}

extension ShapeStyle where Self == Color {
    /// Behind everything.
    public static var canvas: Color { Palette.canvas.color }
    /// Under a stage: black in the dark, where the pixels of an OLED screen are then off.
    public static var arena: Color { Palette.arena.color }
    public static var card: Color { Palette.card.color }
    /// A row of a system list.
    public static var row: Color { Palette.row.color }
    /// Inside a card: fields, tiles and keys.
    public static var well: Color { Palette.well.color }
    /// The face of an answer key.
    public static var key: Color { Palette.key.color }
    public static var ink: Color { Palette.ink.color }
    /// On a white key, also in the dark.
    public static var inkOnWhite: Color { Palette.ink.light.color }
    /// Notes and units.
    public static var inkSoft: Color { Palette.inkSoft.color }
    /// What can be tapped, and this copy on the ruler.
    public static var brand: Color { Palette.brand.color }
    public static var onBrand: Color { Palette.onBrand.color }
    /// A target met, a matchup gained, a right answer. Always a filled shape.
    public static var gain: Color { Palette.gain.color }
    /// On a `gain` fill.
    public static var onGain: Color { Palette.onGain.color }
    /// A matchup lost to another copy. Always a hollow shape. A missed target is not a loss: it is quiet text.
    public static var loss: Color { Palette.loss.color }
    public static var gold: Color { Palette.gold.color }
    public static var onGold: Color { Palette.onGold.color }
    public static var goldInk: Color { Palette.goldInk.color }
    /// Deletes something.
    public static var danger: Color { Palette.danger.color }
    /// Rules and outlines.
    public static var hairline: Color { ink.opacity(0.13) }
    /// Marks that must be seen but not stand out: 3:1 against the surface or more.
    public static var quietMark: Color { ink.opacity(0.6) }
}

extension League {
    /// For text, symbols and thin marks.
    public var accent: Color { Palette.league(self).color }
}

public enum Spacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
}

public enum Radius {
    public static let card: CGFloat = 22
    public static let control: CGFloat = 16
    public static let tile: CGFloat = 14
}

/// Smallest touch target.
public let minimumTouchSize: CGFloat = 44
