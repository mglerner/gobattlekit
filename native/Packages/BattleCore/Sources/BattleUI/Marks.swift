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

/// Met, met in part, missed or not checked, told apart by shape before color: full with a tick, a slice, hollow with a small x (so that it does not look like
/// a box to tick), hatched.
public struct VerdictMark: View {
    public enum Kind: Hashable, Sendable {
        case met, missed, unchecked
        /// Some but not all: the share, between 0 and 1.
        case some(Double)

        /// The one rule for a mark beside a count: full only if all are met, hollow only if none is or may be.
        /// - Parameter possible: Those met only if something is so that is not known.
        public init(met: Int, possible: Int = 0, of total: Int) {
            self = met > 0 && met >= total ? .met : met > 0 ? .some(Double(met) / Double(total)) : possible > 0 || total == 0 ? .unchecked : .missed
        }

        /// Beside `CopyVerdict.headline`, of a copy whose species has targets.
        public init(_ copy: CopyVerdict) {
            self = copy.rank == nil || copy.targets.isEmpty ? .unchecked : .init(met: copy.metCount, possible: copy.possibleCount, of: copy.targets.count)
        }

        /// Beside `SpeciesVerdict.headline`.
        public init(_ reach: TargetReach) {
            self = switch reach {
            case .all: .met
            case .some(let share): .some(share)
            case .none: .missed
            case .unchecked: .unchecked
            }
        }
    }

    let kind: Kind
    /// Draws itself when it appears.
    let draws: Bool
    /// White, because the card has the color.
    let isOnHero: Bool
    @ScaledMetric private var size: Double
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ kind: Kind, size: Double = 20, draws: Bool = false, isOnHero: Bool = false) {
        (self.kind, self.draws, self.isOnHero) = (kind, draws, isOnHero)
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    public init(outcome: TargetVerdict.Outcome, size: Double = 20, draws: Bool = false) {
        let kind: Kind = switch outcome {
        case .met: .met
        case .missed: .missed
        case .unreadable, .metIfUnderCap: .unchecked
        }
        self.init(kind, size: size, draws: draws)
    }

    private var progress: Double { draws && !reduceMotion ? drawn : 1 }

    private var gain: Color { isOnHero ? .white : .gain }
    private var onGain: Color { isOnHero ? Palette.ink.light.color : .onGain }
    private var quiet: Color { isOnHero ? .white : .quietMark }

    public var body: some View {
        Group {
            switch kind {
            case .met:
                ZStack {
                    Circle().trim(from: 0, to: min(progress * 2, 1)).stroke(gain, lineWidth: line).rotationEffect(.degrees(-90)).padding(line / 2)
                    Circle().fill(gain).scaleEffect(min(max(progress * 2 - 0.7, 0), 1))
                    Tick().trim(from: 0, to: min(max(progress * 2 - 1, 0), 1))
                        .stroke(onGain, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round, lineJoin: .round))
                        .padding(size * 0.27)
                }
            case .some(let share):
                ZStack {
                    Circle().strokeBorder(gain, lineWidth: line)
                    // Never so small or so large that it looks like none or all.
                    Slice(share: min(max(share, 0.2), 0.8) * progress).fill(gain).padding(line * 1.9)
                }
            case .missed:
                ZStack {
                    Circle().trim(from: 0, to: min(progress * 2, 1)).stroke(quiet, lineWidth: line).rotationEffect(.degrees(-90)).padding(line / 2)
                    Cross().trim(from: 0, to: min(max(progress * 2 - 1, 0), 1)).stroke(quiet, style: StrokeStyle(lineWidth: line, lineCap: .round)).padding(size * 0.33)
                }
            case .unchecked:
                Hatch().stroke(quiet, lineWidth: 1.5).clipShape(.circle)
                    .overlay { Circle().strokeBorder(quiet, lineWidth: 1) }
            }
        }
        .frame(width: size, height: size)
        .onAppear { if draws { withAnimation(.easeOut(duration: 0.55)) { drawn = 1 } } }
        .accessibilityHidden(true)  // the text beside it says the same
    }

    private var line: Double { max(size * 0.075, 1.5) }
}

/// Part of a disc, clockwise from the top.
private struct Slice: Shape {
    var share: Double
    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            path.move(to: center)
            path.addArc(center: center, radius: min(rect.width, rect.height) / 2, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share), clockwise: false)
            path.closeSubpath()
        }
    }
}

private struct Tick: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.06))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.12))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.14))
        }
    }
}

private struct Cross: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
    }
}

/// A Pokemon type: its name and a symbol, on its color.
public struct TypeChip: View {
    let type: PokemonType
    /// On a hero card, whose color is the type's already.
    let isOnHero: Bool

    public init(_ type: PokemonType, isOnHero: Bool = false) { (self.type, self.isOnHero) = (type, isOnHero) }

    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: type.symbol).imageScale(.small)
            Text(type.name).lineLimit(1).fixedSize()
        }
        .typeRole(.chip).foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(isOnHero ? AnyShapeStyle(.black.opacity(0.22)) : AnyShapeStyle(type.fill), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(type.name)
    }
}

/// The symbol of a species' first type on the colors of both. Stands where other apps have a picture.
public struct TypeTile: View {
    let types: [PokemonType]
    @ScaledMetric private var size: Double

    public init(_ types: [PokemonType], size: Double = 44) {
        self.types = types
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    public var body: some View {
        let size = min(size, 60)
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).fill(LinearGradient.tile(types))
            .overlay {
                Image(systemName: (types.first ?? .normal).symbol).font(.system(size: size * 0.44 * (types.first ?? .normal).symbolScale, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Bounds such as "Def 132.70+", each in a pill. They wrap.
public struct StatPills: View {
    let texts: [String]
    /// What VoiceOver says instead.
    let spoken: String

    public init(_ texts: [String], spoken: String) { (self.texts, self.spoken) = (texts, spoken) }

    public var body: some View {
        Flow(spacing: 6) {
            ForEach(texts, id: \.self) { text in
                Text(text).typeRole(.chip).monospacedDigit().foregroundStyle(.ink)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.well, in: .capsule)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// From left to right, and on the next line what does not fit.
public struct Flow: Layout {
    let spacing: CGFloat

    public init(spacing: CGFloat) { self.spacing = spacing }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(proposal.width ?? .infinity, subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x = 0.0, y = 0.0, height = 0.0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width + 0.5 { (x, y, height) = (0, y + height + spacing, 0) }
            defer { (x, height) = (x + size.width + spacing, max(height, size.height)) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

extension LinearGradient {
    /// White text can stand on it.
    public static func hero(_ types: [PokemonType]) -> LinearGradient { LinearGradient(Palette.hero(types)) }
    public static func hero(_ league: League) -> LinearGradient { LinearGradient(Palette.hero(league)) }

    /// Brighter than a card, because a symbol needs less contrast than text. Two types share it along the diagonal.
    static func tile(_ types: [PokemonType]) -> LinearGradient {
        let first = (types.first ?? .normal).tile, last = types.count > 1 ? types[1].tile : first
        return LinearGradient(stops: [.init(color: first.color, location: 0), .init(color: first.color, location: 0.7),
                                      .init(color: last.color, location: 0.7), .init(color: last.color, location: 1)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Of the two drills that are about no league.
    public static let timing = LinearGradient(Palette.timing)
    public static let typeQuiz = LinearGradient(Palette.typeQuiz)

    /// From top to bottom in one type's colors, for one of several bands side by side.
    public static func band(_ type: PokemonType) -> LinearGradient { LinearGradient(colors: Palette.stage(type).map(\.color), startPoint: .top, endPoint: .bottom) }

    private init(_ colors: [RGB]) {
        // A second type is an accent in the corner.
        let places: [Double] = switch colors.count { case 4: [0, 0.4, 0.7, 1]; case 3: [0, 0.6, 1]; default: [0, 1] }
        let stops = zip(colors, places).map { Gradient.Stop(color: $0.color, location: $1) }
        self.init(stops: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension PokemonType {
    /// Fills the screen for a moment under large white text. Brighter than a stage, to stand off one in the same type's color.
    public var flood: Color { Palette.flood(self)[0].color }
    /// The same far from where it starts.
    public var floodDepth: Color { Palette.flood(self)[1].color }
    static let floodContrast = 3.4
    /// How much white the large symbol and the bands on a flood add to it.
    public static let floodSymbolShare = 0.07, floodBandShare = 0.1

    /// White text can stand on it.
    public var fill: Color { swatch.light.behindWhite(5.2).color }
    /// The same on a stage or in a band, in the colors that those have.
    public var stageFill: Color { Palette.stage(self)[0].color }
    /// The dark end of a stage: the side of a key that stands under it.
    public var stageEnd: Color { Palette.stage(self)[2].color }

    /// Under a white symbol in a small tile. Two types whose own color is gray have one that is not.
    var tile: RGB {
        switch self {
        case .normal: RGB(0xA56E58)
        case .dark: RGB(0x4B4080)
        default: swatch.light.behindWhite(3.2)
        }
    }

    /// Apple's symbols fill their box very differently. This makes them look the same size.
    public var symbolScale: Double {
        switch self {
        case .ghost, .ground: 0.86
        case .flying, .steel, .water, .electric: 1.12
        case .normal: 0.85
        default: 1
        }
    }

    /// Apple's symbols, not the game's.
    public var symbol: String {
        switch self {
        case .normal: "circle.fill"
        case .fire: "flame.fill"
        case .water: "drop.fill"
        case .electric: "bolt.fill"
        case .grass: "leaf.fill"
        case .ice: "snowflake"
        case .fighting: "figure.martial.arts"
        case .poison: "allergens.fill"
        case .ground: "mountain.2.fill"
        case .flying: "wind"
        case .psychic: "eye.fill"
        case .bug: "ladybug.fill"
        case .rock: "hexagon.fill"
        case .ghost: "theatermasks.fill"
        case .dragon: "lizard.fill"
        case .dark: "moon.fill"
        case .steel: "shield.fill"
        case .fairy: "sparkles"
        }
    }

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
