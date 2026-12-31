import SwiftUI

/// The type roles of the app. Apply with `typeRole(_:)`; every role follows Dynamic Type.
public enum TypeRole: Hashable, Sendable, CaseIterable {
    /// The name on a hero card.
    case hero
    /// The one number or answer that a screen is for.
    case display
    /// The name on a stage.
    case stage
    /// The digits of an answer tile.
    case answer
    /// What a question is about.
    case question
    /// A section of a page.
    case section
    /// Species in a row, target in a list.
    case rowName
    case body
    /// Sentences under a name.
    case detail
    /// Provenance, legends, units.
    case note
    /// Words on a chip.
    case chip
    /// The IVs that name a copy.
    case figure
    /// Numbers in a row or on the ruler.
    case number

    private var metrics: (size: CGFloat, style: Font.TextStyle) {
        switch self {
        case .display: (44, .largeTitle)
        case .hero, .stage: (32, .largeTitle)
        case .answer: (40, .largeTitle)
        case .question: (28, .title2)
        case .section: (22, .title2)
        case .rowName, .body: (17, .body)
        case .detail, .number: (15, .subheadline)
        case .note, .chip: (13, .footnote)
        case .figure: (20, .title3)
        }
    }

    func font(at type: DynamicTypeSize) -> Font {
        let size = TypeScale.size(metrics.size, relativeTo: metrics.style, at: type)
        return switch self {
        case .display: .system(size: size, weight: .heavy, design: .rounded).monospacedDigit()
        case .stage: .system(size: size, weight: .heavy, design: .rounded)
        case .answer: .system(size: size, weight: .heavy, design: .rounded).monospacedDigit()
        case .question: .system(size: size, weight: .heavy, design: .rounded)
        case .hero, .section: .system(size: size, weight: .bold, design: .rounded)
        case .rowName: .system(size: size, weight: .semibold, design: .rounded)
        // Digits that line up also inside sentences.
        case .body, .detail, .note: .system(size: size).monospacedDigit()
        case .chip: .system(size: size, weight: .semibold, design: .rounded)
        case .figure: .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
        case .number: .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
        }
    }
}

extension View {
    public func typeRole(_ role: TypeRole) -> some View { modifier(TypeRoleModifier(role: role)) }
}

private struct TypeRoleModifier: ViewModifier {
    let role: TypeRole
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View { content.font(role.font(at: type)) }
}

/// Apple's published iPhone text sizes. Used instead of the built-in text styles because those ignore Dynamic
/// Type on macOS, where the components are rendered for review.
enum TypeScale {
    static func size(_ base: CGFloat, relativeTo style: Font.TextStyle, at type: DynamicTypeSize) -> CGFloat {
        let row = table[style]!
        let index = DynamicTypeSize.allCases.firstIndex(of: type) ?? 3
        return (base * row[index] / row[3]).rounded()
    }

    // xSmall, small, medium, large (default), xLarge, xxLarge, xxxLarge, accessibility 1 to 5
    private static let table: [Font.TextStyle: [CGFloat]] = [
        // Grows less than Apple's, which starts from 34: these are bigger to begin with.
        .largeTitle: [31, 32, 33, 34, 35, 36, 38, 41, 44, 47, 50, 53],
        .title2: [19, 20, 21, 22, 24, 26, 28, 34, 39, 44, 50, 56],
        .title3: [17, 18, 19, 20, 22, 24, 26, 31, 37, 43, 49, 55],
        .body: [14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53],
        .subheadline: [12, 13, 14, 15, 17, 19, 21, 25, 30, 36, 42, 49],
        .footnote: [12, 12, 12, 13, 15, 17, 19, 23, 27, 33, 38, 44],
    ]
}
