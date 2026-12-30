import SwiftUI

/// The type roles of the app. Apply with `typeRole(_:)`; every role follows Dynamic Type.
public enum TypeRole: Hashable, Sendable, CaseIterable {
    /// A section of a page.
    case section
    /// Species in a row, target in a list.
    case rowName
    case body
    /// Sentences under a name.
    case detail
    /// Provenance, legends, units.
    case note
    /// The IVs that name a copy.
    case figure
    /// Numbers in a row or on the ruler.
    case number

    private var metrics: (size: CGFloat, style: Font.TextStyle) {
        switch self {
        case .section: (22, .title2)
        case .rowName, .body: (17, .body)
        case .detail, .number: (15, .subheadline)
        case .note: (13, .footnote)
        case .figure: (20, .title3)
        }
    }

    func font(at type: DynamicTypeSize) -> Font {
        let size = TypeScale.size(metrics.size, relativeTo: metrics.style, at: type)
        return switch self {
        case .section: .system(size: size, weight: .bold)
        case .rowName: .system(size: size, weight: .semibold)
        // Digits that line up also inside sentences.
        case .body, .detail, .note: .system(size: size).monospacedDigit()
        case .figure: .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
        case .number: .system(size: size, weight: .medium, design: .rounded).monospacedDigit()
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
        .title2: [19, 20, 21, 22, 24, 26, 28, 34, 39, 44, 50, 56],
        .title3: [17, 18, 19, 20, 22, 24, 26, 31, 37, 43, 49, 55],
        .body: [14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53],
        .subheadline: [12, 13, 14, 15, 17, 19, 21, 25, 30, 36, 42, 49],
        .footnote: [12, 12, 12, 13, 15, 17, 19, 23, 27, 33, 38, 44],
    ]
}
