import BattleCore
import SwiftUI

/// A Pokemon of the wall, told by shape: an outline is not met, filled to the diagonal is met, full is known.
public struct WallTile: View {
    let types: [PokemonType]
    let standing: WallState.Standing
    let size: CGFloat

    public init(_ types: [PokemonType], _ standing: WallState.Standing, size: CGFloat) {
        (self.types, self.standing, self.size) = (types, standing, size)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        ZStack {
            symbol.foregroundStyle(standing == .notMet ? Color.quietMark.opacity(0.75) : .ink)
            if standing != .notMet {
                ZStack {
                    Rectangle().fill(LinearGradient.tile(types))
                    symbol.foregroundStyle(.white)
                }
                .mask { if standing == .known { Rectangle() } else { LowerHalf() } }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(standing == .notMet ? AnyShapeStyle(.ink.opacity(0.24)) : AnyShapeStyle(LinearGradient.tile(types)), lineWidth: max(size * 0.05, 1.2)) }
    }

    /// Too small to tell apart below that.
    @ViewBuilder private var symbol: some View {
        if size >= 22 { Image(systemName: (types.first ?? .normal).symbol).font(.system(size: size * 0.42, weight: .bold)) }
    }
}

private struct LowerHalf: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
