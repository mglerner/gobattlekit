#if DEBUG
import BattleCore
import BattleUI
import SwiftUI

/// The effects on stand-ins for the quiz screens, for `-route`:
///
///     effects                     all of them, to play with
///     effects:NAME                one: flood, drain, ripple, liquid or glow. `flood.fire`, `drain.fire`: in that type's color
///     effects:NAME:0.4            held there, with the shader also under -noAnimations
///     effects:NAME:0.4:plain      held there, in the form without motion
///     effects:NAME:0.1,0.3,0.5    several of them in one picture
struct EffectsGallery: View {
    enum Name: String, CaseIterable { case flood, drain, ripple, liquid, glow }

    @State var name: Name
    var type = PokemonType.water
    var progress: [Double] = []
    var form = EffectForm.automatic
    /// Every effect can be chosen.
    var hasPicker = false

    /// Opens it over the app if the route is one of these. Presented by UIKit, so that nothing else has to know of it.
    static func open(_ route: String) -> Bool {
        let parts = route.split(separator: ":").map(String.init)
        guard parts.first == "effects" else { return false }
        var gallery = EffectsGallery(name: .flood, hasPicker: parts.count == 1)
        if parts.count > 1 {
            let words = parts[1].split(separator: ".").map(String.init)
            guard let name = Name(rawValue: words[0]) else { Harness.complain("unknown effect \(parts[1])"); return true }
            gallery = EffectsGallery(name: name)
            if words.count > 1 {
                guard let type = PokemonType(rawValue: words[1]) else { Harness.complain("unknown type \(words[1])"); return true }
                gallery.type = type
            }
        }
        if parts.count > 2 {
            let progress = parts[2].split(separator: ",").compactMap { Double($0) }
            guard !progress.isEmpty else { Harness.complain("unknown progress \(parts[2])"); return true }
            (gallery.progress, gallery.form) = (progress, parts.last == "plain" ? .plain : .moving)
        }
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        let page = UIHostingController(rootView: gallery)
        page.modalPresentationStyle = .fullScreen
        guard let root = window?.rootViewController else { Harness.complain("no window for the effects"); return true }
        root.present(page, animated: false)
        return true
    }

    var body: some View {
        ZStack {
            if progress.count > 1 { Series(name: name, progress: progress) { stand($0) } } else { stand(progress.first) }
        }
        .environment(\.effectForm, form)
        .overlay(alignment: .bottom) {
            if hasPicker {
                Picker("Effect", selection: $name) { ForEach(Name.allCases.filter { $0 != .drain }, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).padding(Spacing.l)
            }
        }
        .task { await EffectShaders.prepare() }
    }

    @ViewBuilder private func stand(_ progress: Double?) -> some View {
        Group {
            switch name {
            case .flood, .drain: FloodStand(type: type, progress: progress, isDrain: name == .drain)
            case .ripple: TileStand()
            case .liquid: RailStand(progress: progress)
            case .glow: GlowStand()
            }
        }
        .environment(\.effectProgress, progress)
    }
}

/// Whole screens at a third of their size, and the small effects one under the other at full size.
private struct Series<Stand: View>: View {
    let name: EffectsGallery.Name
    let progress: [Double]
    @ViewBuilder let stand: (Double) -> Stand

    var body: some View {
        let isWhole = name == .flood || name == .drain
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 0), count: isWhole ? 3 : 1), spacing: isWhole ? 0 : 14) {
            ForEach(progress, id: \.self) { progress in
                if isWhole {
                    stand(progress).frame(width: 402, height: 874).scaleEffect(1 / 3).frame(width: 134, height: 291)
                } else {
                    HStack(spacing: 10) {
                        Text(progress, format: .number).typeRole(.note).frame(width: 36)
                        switch name {
                        case .ripple:
                            TileStand.Card(text: "7", isChosen: false).tapRipple()
                            TileStand.Card(text: "7", isChosen: true).tapRipple(.white)
                            TileStand.Clear(text: "3").frame(height: 82).tapRipple(.white)
                        case .glow:
                            RailStand.Bar(energy: 48, before: 48, cost: 45, gain: 12).glow(in: .rect(cornerRadius: 12))
                            TypeTile([.water, .ground], size: 60).glow(in: .rect(cornerRadius: 60 * 0.32))
                        default:
                            RailStand.Bar(energy: 36, before: 27, cost: 45, gain: 9)
                        }
                    }
                    .environment(\.effectProgress, progress)
                }
            }
        }
        .padding(.top, 70).padding(.horizontal, isWhole ? 0 : 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .background(LinearGradient.hero([.ghost, .fairy]))
        .ignoresSafeArea()
    }
}

/// The part of a quiz screen in the opponent's colors.
private struct StageStand<Content: View>: View {
    let types: [PokemonType]
    var height: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) { content }
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.l).padding(.top, 80).padding(.bottom, Spacing.xl)
            .frame(maxWidth: .infinity, maxHeight: height ?? .infinity, alignment: .topLeading)
            .background {
                Rectangle().fill(LinearGradient.hero(types)).overlay(alignment: .topTrailing) {
                    Image(systemName: types[0].symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 250, height: 250)
                        .foregroundStyle(.white.opacity(0.09)).rotationEffect(.degrees(-12)).offset(x: 62, y: 92)
                }
                .clipShape(.rect(bottomLeadingRadius: height == nil ? 0 : 38, bottomTrailingRadius: height == nil ? 0 : 38, style: .continuous))
            }
    }
}

private struct FloodStand: View {
    let type: PokemonType
    let progress: Double?
    let isDrain: Bool
    @State private var isFull = false
    @State private var isDraining = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, origin = CGPoint(x: size.width * 0.46, y: size.height * 0.44)
            StageStand(types: [.water, .ghost]) {
                Text("Jellicent is attacking.").typeRole(.section).opacity(0.9).padding(.top, 70)
                Text("Tap when Surf is ready.").typeRole(.hero)
                Spacer().frame(height: 40)
                Text("Hex").typeRole(.number)
                RailStand.Bar(energy: 48, before: 36, cost: 45, gain: 12).environment(\.effectProgress, progress == nil ? nil : 1)
                Text("Ready").typeRole(.display).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { RoundedRectangle(cornerRadius: 38, style: .continuous).fill(.white.opacity(0.18)).stroke(.white.opacity(0.75), lineWidth: 2) }
                    .padding(.vertical, 30)
            }
            // Brighter than a card, as the words on it are large.
            .flood(type.fill.mix(with: .white, by: 0.16), depth: type.fill, from: origin, progress: progress ?? (isFull ? 1 : 0),
                   isDraining: progress == nil ? isDraining : isDrain) {
                VStack(spacing: 6) {
                    Image(systemName: type.symbol).resizable().scaledToFit().fontWeight(.bold).frame(width: 120, height: 96).padding(.bottom, Spacing.l)
                    Text(type == .water ? "Surf" : "\(type.name) move").typeRole(.display)
                    Text("after 4").typeRole(.section)
                }
                .foregroundStyle(.white)
            }
            .contentShape(.rect)
            .onTapGesture { play() }
        }
        .ignoresSafeArea()
    }

    /// As in a round: 0.35 s to fill, held, 0.35 s to drain.
    private func play() {
        guard !isFull else { return }
        isDraining = false
        withAnimation(.easeOut(duration: 0.35)) { isFull = true }
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            isDraining = true
            withAnimation(.easeInOut(duration: 0.35)) { isFull = false }
        }
    }
}

private struct TileStand: View {
    @Environment(\.effectProgress) private var held
    @State private var chosen: Int?

    var body: some View {
        VStack(spacing: Spacing.xl) {
            StageStand(types: [.ghost, .fairy], height: 440) {
                Text("Mimikyu").typeRole(.hero).padding(.top, 40)
                Text("How many to charge Shadow Sneak, from 0 energy?").typeRole(.section)
                HStack { ForEach(["2", "3"], id: \.self) { Clear(text: $0).tapRipple(.white) } }.frame(height: 90).padding(.top, Spacing.xl)
            }
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                ForEach(6..<12) { number in
                    Button { chosen = number } label: {
                        Card(text: "\(number)", isChosen: chosen == number)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen == number ? .isSelected : [])
                    .tapRipple()
                    // Held for a picture, only one of them.
                    .environment(\.effectProgress, number == 7 ? held : held == nil ? nil : 1)
                }
            }
            .padding(.horizontal, Spacing.l)
            Spacer()
        }
        .background(Color.canvas)
        .ignoresSafeArea()
    }

    struct Card: View {
        let text: String
        let isChosen: Bool

        var body: some View {
            Text(text).typeRole(.hero).foregroundStyle(isChosen ? .onGain : .ink).frame(maxWidth: .infinity).frame(height: 82)
                .background {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(isChosen ? Color.gain : .card)
                        .stroke(.hairline, lineWidth: 1).shadow(color: .black.opacity(0.1), radius: 8, y: 4)
                }
        }
    }

    struct Clear: View {
        let text: String

        var body: some View {
            Text(text).typeRole(.hero).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.white.opacity(0.18)).stroke(.white.opacity(0.6), lineWidth: 1.5) }
        }
    }
}

private struct RailStand: View {
    let progress: Double?
    @State private var moves = 3

    var body: some View {
        StageStand(types: [.water, .ground]) {
            Text("Quagsire").typeRole(.hero).padding(.top, 40)
            Text("One more move").typeRole(.number).padding(.top, Spacing.l)
            Bar(energy: progress == nil ? moves * 5 : 36, before: progress == nil ? 15 : 27, cost: nil, gain: progress == nil ? 5 : 9)
            Text("Not ready: a gap up to the line").typeRole(.number).padding(.top, Spacing.l)
            Bar(energy: 36, before: 27, cost: 45, gain: 9)
            Text("Ready: some left over after the line").typeRole(.number).padding(.top, Spacing.l)
            Bar(energy: 48, before: 36, cost: 45, gain: 12)
            Text("From 6 left over").typeRole(.number).padding(.top, Spacing.l)
            Bar(energy: 39, before: 28, cost: nil, gain: 11, leftOver: 6)
            if progress == nil {
                Button("Next move") { moves = moves == 11 ? 0 : moves + 1 }.buttonStyle(.bordered).tint(.white).padding(.top, Spacing.xl)
            }
        }
        .ignoresSafeArea()
    }

    /// A rail with its marks over the liquid: a line between moves, their numbers, and hatching for what is missing or left over.
    struct Bar: View {
        let energy, before: Int
        let cost: Int?
        let gain: Int
        var leftOver = 0
        private let length = 60.0
        @Environment(\.effectProgress) private var held

        var body: some View {
            GeometryReader { geometry in
                let unit = geometry.size.width / length, landed = (energy - leftOver) / gain
                ZStack(alignment: .leading) {
                    // Under the liquid, which may slosh into it.
                    if let cost, energy < cost { hatch(energy, cost, unit, .white) }
                    LiquidFill(level: Double(energy) / length, jumpedFrom: Double(before) / length)
                    if leftOver > 0 { hatch(0, leftOver, unit, .onGold) }
                    if let cost, energy > cost { hatch(cost, energy, unit, .onGold) }
                    ForEach(0..<landed, id: \.self) { move in
                        Text("\(move + 1)").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.onGold)
                            .frame(width: unit * Double(gain))
                            .overlay(alignment: .trailing) {
                                if move < landed - 1 { Capsule().fill(Color.onGold.opacity(0.45)).frame(width: 1.5, height: 14) }
                            }
                            .offset(x: unit * Double(leftOver + move * gain))
                            // Not before the liquid is there.
                            .opacity(move == landed - 1 && (held ?? 1) < 0.1 ? 0 : 1)
                            .transition(.opacity.animation(.easeIn(duration: 0.1).delay(0.1)))
                    }
                    if let cost {
                        Capsule().fill(.white).frame(width: 4, height: 46).shadow(color: .black.opacity(0.5), radius: 2).frame(height: 28)
                            .offset(x: unit * Double(cost) - 2)
                    }
                }
                .frame(height: 28)
            }
            .frame(height: 28)
            .clipShape(ShoulderedRail())
            .padding(5)
            .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.26)).stroke(.white.opacity(0.22), lineWidth: 1) }
        }

        private func hatch(_ from: Int, _ to: Int, _ unit: Double, _ color: Color) -> some View {
            Hatch().stroke(color.opacity(0.8), lineWidth: 1.5).clipped().overlay { Rectangle().strokeBorder(color.opacity(0.8), lineWidth: 1) }
                .frame(width: unit * Double(to - from), height: 28).offset(x: unit * Double(from))
        }
    }

    /// Round corners at the sides, but open above and below for the line that stands out there.
    private struct ShoulderedRail: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path(roundedRect: rect, cornerRadius: 7, style: .continuous)
            path.addRect(rect.insetBy(dx: 7, dy: -9))
            return path
        }
    }
}

private struct GlowStand: View {
    var body: some View {
        StageStand(types: [.fairy, .steel], height: nil) {
            Text("Ready").typeRole(.section).padding(.top, 20)
            RailStand.Bar(energy: 48, before: 48, cost: 45, gain: 12).glow(in: .rect(cornerRadius: 12))
            Text("Not ready").typeRole(.section)
            RailStand.Bar(energy: 36, before: 36, cost: 45, gain: 12).glow(in: .rect(cornerRadius: 12), isOn: false)
            Text("One tile, known").typeRole(.section).padding(.top, Spacing.m)
            HStack(spacing: Spacing.l) {
                TypeTile([.water, .ground], size: 60).glow(in: .rect(cornerRadius: 60 * 0.32))
                TypeTile([.water, .ground], size: 60)
            }
            Text("The wall, one sheen for all").typeRole(.section).padding(.top, Spacing.m)
            VStack(spacing: 6) {
                ForEach(0..<3) { row in
                    HStack(spacing: 6) {
                        ForEach(0..<10) { column in
                            let type = PokemonType.allCases[(row * 10 + column) % 18]
                            if (row * 10 + column) % 4 == 3 {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1).frame(width: 28, height: 28)
                            } else {
                                TypeTile([type], size: 28)
                            }
                        }
                    }
                }
            }
            .padding(Spacing.m)
            .sheen()
            .background(.black, in: .rect(cornerRadius: Radius.card))
        }
        .ignoresSafeArea()
    }
}
#endif
