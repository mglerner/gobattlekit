import BattleCore
import SwiftUI

/// A Pokemon of the wall, told by shape: an outline is not met, a full corner is met, full is known. All three are in its colors.
public struct WallTile: View {
    let types: [PokemonType]
    let standing: WallState.Standing
    let isDue: Bool
    let isShadow: Bool
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    /// - Parameters:
    ///   - isDue: A dot at the corner.
    ///   - isShadow: A dark inner rim, or it would look like its twin.
    public init(_ types: [PokemonType], _ standing: WallState.Standing, isDue: Bool = false, isShadow: Bool = false, size: CGFloat) {
        (self.types, self.standing, self.isDue, self.isShadow, self.size) = (types, standing, isDue, isShadow, size)
    }

    private var first: PokemonType { types.first ?? .normal }
    /// Light enough in the dark, and dark enough in the light.
    private var color: Color { scheme == .dark ? first.swatch.dark.color : first.tile.color }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous) }

    public var body: some View {
        ZStack {
            switch standing {
            case .notMet:
                color.opacity(0.07)
                symbol.foregroundStyle(color.opacity(0.5))
            case .met:
                color.opacity(scheme == .dark ? 0.26 : 0.2)
                LowerCorner().fill(first.tile.color)
                symbol.foregroundStyle(scheme == .dark ? .white : first.fill)
            case .known:
                Rectangle().fill(LinearGradient.tile(types))
                symbol.foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(standing == .notMet ? AnyShapeStyle(color.opacity(0.45)) : AnyShapeStyle(LinearGradient.tile(types)), lineWidth: max(size * 0.05, 1.2))
            if isShadow { shape.strokeBorder(.black.opacity(standing == .notMet ? 0.18 : 0.4), lineWidth: max(size * 0.06, 1.2)) }
        }
        .overlay(alignment: .topTrailing) {
            if isDue { Circle().fill(.gold).stroke(.card, lineWidth: 1.5).frame(width: max(size * 0.22, 7), height: max(size * 0.22, 7)).offset(x: size * 0.06, y: -size * 0.06) }
        }
    }

    /// Too small to tell apart below that.
    @ViewBuilder private var symbol: some View {
        if size >= 22 { Image(systemName: first.symbol).font(.system(size: size * 0.42 * first.symbolScale, weight: .bold)) }
    }
}

/// Up to a diagonal that passes the symbol without touching it.
private struct LowerCorner: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.42))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
