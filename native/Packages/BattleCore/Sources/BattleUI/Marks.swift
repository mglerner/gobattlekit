import BattleCore
import SwiftUI

/// Diagonal stripes: data that is missing, or was not checked. Never blank, never a loss.
public struct Hatch: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 6
        }
        return path
    }
}

/// Met, missed, not checked or how many of several, told apart by shape before color.
public struct VerdictMark: View {
    public enum Kind: Hashable, Sendable {
        case met, missed, unchecked
        /// Some of several are met. Neutral, so that nobody takes it for "met".
        case count(Int)
    }

    let kind: Kind
    @ScaledMetric(relativeTo: .body) private var size = 20.0

    public init(_ kind: Kind) { self.kind = kind }

    public init(outcome: TargetVerdict.Outcome) {
        kind = switch outcome {
        case .met: .met
        case .missed: .missed
        case .unreadable, .metIfUnderCap: .unchecked
        }
    }

    public var body: some View {
        Group {
            switch kind {
            case .met:
                Circle().fill(.gain).overlay {
                    Image(systemName: "checkmark").resizable().scaledToFit().fontWeight(.bold)
                        .foregroundStyle(.onGain).padding(size * 0.27)
                }
            case .missed:
                Circle().strokeBorder(.quietMark, lineWidth: 1.5)
            case .count(let count):
                Circle().strokeBorder(.ink, lineWidth: 1.5).overlay {
                    Text("\(count)").font(.system(size: size * 0.6, weight: .semibold)).monospacedDigit().foregroundStyle(.ink)
                }
            case .unchecked:
                Hatch().stroke(.quietMark, lineWidth: 1.5).clipShape(.circle)
                    .overlay { Circle().strokeBorder(.quietMark, lineWidth: 1) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)  // the text beside it says the same
    }
}

/// A Pokemon type: its name, and a small swatch of a color of our own.
public struct TypeChip: View {
    let type: PokemonType
    @ScaledMetric(relativeTo: .subheadline) private var size = 11.0

    public init(_ type: PokemonType) { self.type = type }

    public var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: size * 0.25).fill(type.swatch.color).frame(width: size, height: size)
            Text(type.rawValue.capitalized).typeRole(.detail).foregroundStyle(.ink)
        }
    }
}

extension PokemonType {
    /// At least 3:1 against the surface in both modes, so that no type disappears.
    var swatch: Swatch {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .normal: (0x85807A, 0xB5AFA8)
        case .fire: (0xD2502A, 0xF07A50)
        case .water: (0x2F78C8, 0x62A5EC)
        case .electric: (0xA07F00, 0xF2CC3A)
        case .grass: (0x3E8E41, 0x74C176)
        case .ice: (0x2B8FA3, 0x86D7E6)
        case .fighting: (0xA83A4A, 0xDE6E7E)
        case .poison: (0x8B4BAE, 0xB980D8)
        case .ground: (0x9A6B35, 0xD0A26A)
        case .flying: (0x6B7FC4, 0x9DB0EE)
        case .psychic: (0xD04C80, 0xF283AC)
        case .bug: (0x6F8A1C, 0xACC94E)
        case .rock: (0x82723F, 0xBDAB72)
        case .ghost: (0x61508F, 0x9A87CE)
        case .dragon: (0x4A53C9, 0x8A92F4)
        case .dark: (0x55504E, 0x908A87)
        case .steel: (0x5D7F8C, 0x97B8C4)
        case .fairy: (0xC25BA6, 0xEE9AD6)
        }
        return Swatch(light: RGB(light), dark: RGB(dark))
    }
}
