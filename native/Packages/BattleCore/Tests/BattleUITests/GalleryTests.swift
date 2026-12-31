import AppKit
@testable import BattleCore
@testable import BattleUI
import SwiftUI
import Testing

/// Renders the components to native/build/gallery/*.png, to be looked at. The tests only check that something
/// was drawn.
@MainActor @Suite(.serialized) struct GalleryTests {
    @Test func tokens() throws {
        try gallery("tokens") {
            let tokens: [(String, Color)] = [("ink", .ink), ("inkSoft", .inkSoft), ("gain", .gain), ("loss", .loss),
                                             ("brand", .brand), ("gold", .gold), ("goldInk", .goldInk), ("danger", .danger), ("quietMark", .quietMark),
                                             ("card", .card), ("well", .well), ("great", League.great.accent), ("ultra", League.ultra.accent),
                                             ("master", League.master.accent)]
            ForEach(tokens, id: \.0) { name, color in
                HStack {
                    Rectangle().fill(color).frame(width: 60, height: 24)
                    Text(name).typeRole(.body)
                }
            }
            ForEach(TypeRole.allCases, id: \.self) { Text("\($0) 0/15/15 138.66").typeRole($0) }
        }
    }

    @Test func marks() throws {
        try gallery("marks") {
            ForEach([14.0, 20, 40], id: \.self) { size in
                HStack {
                    ForEach([VerdictMark.Kind.met, .some(0.11), .some(0.25), .some(0.5), .some(0.9), .missed, .unchecked], id: \.self) { VerdictMark($0, size: size) }
                }
            }
            Hatch().stroke(.quietMark).frame(height: 24).clipped()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading) {
                ForEach(PokemonType.allCases, id: \.self) { type in HStack { TypeTile([type]); TypeChip(type) } }
            }
        }
    }

    /// A full mark says all, a hollow one with an x none.
    @Test func markBesideACount() {
        typealias Kind = VerdictMark.Kind
        #expect(Kind(met: 9, of: 9) == .met && Kind(met: 1, of: 1) == .met)
        #expect(Kind(met: 1, of: 4) == .some(0.25) && Kind(met: 8, possible: 1, of: 9) == .some(8.0 / 9))
        #expect(Kind(met: 0, of: 3) == .missed)
        #expect(Kind(met: 0, possible: 1, of: 3) == .unchecked && Kind(met: 0, of: 0) == .unchecked)
    }

    /// Each league by its hue, and none like the color of buttons.
    @Test func leaguesLookDifferent() {
        func hue(_ color: RGB) -> Double {
            NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1).hueComponent * 360
        }
        func apart(_ a: RGB, _ b: RGB) -> Double { let d = abs(hue(a) - hue(b)); return min(d, 360 - d) }
        for scheme in [\Swatch.light, \Swatch.dark] {
            let leagues = League.allCases.map { Palette.league($0)[keyPath: scheme] }
            for (index, color) in leagues.enumerated() {
                for other in leagues.dropFirst(index + 1) { #expect(apart(color, other) > 50) }
                #expect(apart(color, Palette.brand[keyPath: scheme]) > 20)
            }
        }
        for league in League.allCases { for color in Palette.hero(league) { #expect(apart(color, Palette.league(league).light) < 45) } }
    }

    @Test func controls() throws {
        try gallery("controls") {
            Button("Check a Pokemon") {}.buttonStyle(.solid)
            Button("Choose a file") {}.buttonStyle(.outlined)
            Button("Show all 12 copies") {}.buttonStyle(.inline)
            VStack(alignment: .leading) {
                Text("Quagsire").typeRole(.hero)
                HStack { TypeChip(.water, isOnHero: true); TypeChip(.ground, isOnHero: true) }
                Text("Power up 0/14/6").typeRole(.display)
            }
            .heroCard(.hero([.water, .ground]), symbol: "drop.fill")
            Text("A card").card()
            ForEach(League.allCases, id: \.self) { Text($0.label).typeRole(.hero).heroCard(.hero($0), symbol: "timer") }
        }
    }

    /// Counted right, too few, too many, live, called right and what is left over.
    @Test func rail() throws {
        let charge = EnergyCharge(gain: 11, cost: 60)
        try gallery("rail") {
            VStack(spacing: Spacing.xl) {
                Rail(.empty(charge), name: "Bubble")
                Rail(.counted(charge, 6), name: "Bubble", costName: "Play Rough")
                Rail(.counted(charge, 4), name: "Bubble", costName: "Play Rough")
                Rail(.counted(charge, 8), name: "Bubble", costName: "Play Rough")
                Rail(.live(EnergyCharge(start: 7, gain: 13, cost: 45), 2.6), name: "Hex")
                Rail(.called(EnergyCharge(gain: 13, cost: 45), 3), name: "Hex", costName: "Surf")
                Rail(.called(EnergyCharge(gain: 13, cost: 45), 5), name: "Hex", costName: "Surf")
                Rail(.leftOver(EnergyCharge(gain: 13, cost: 45)), name: "Hex")
                Rail(.leftOver(start: 6, gain: 11), name: "Bubble")
                Rail(.called(EnergyCharge(start: 6, gain: 11, cost: 60), 5), name: "Bubble", costName: "Play Rough")
                Rail(.finished(charge, 5), name: "Mud Shot")
                Rail(.finished(charge, 5, costs: [35, 55]), name: "Mud Shot")
            }
            .heroCard(.hero([.water, .fairy]))
        }
    }

    /// Two moves of 3 turns and 2: once asking, once answered; then the widest and the narrowest, and one without a difference.
    @Test func lanes() throws {
        func question(_ yours: Int, _ theirs: Int) -> TimingDrillQuestion {
            TimingDrillQuestion(yours: FastMove(id: "A", name: "Dragon Tail", energyGain: 9, turns: yours), theirs: FastMove(id: "B", name: "Thunder Fang", energyGain: 5, turns: theirs))
        }
        try gallery("lanes") {
            VStack(spacing: Spacing.xl) {
                Lanes(question(3, 2), isRevealed: false)
                ForEach([[3, 2], [5, 4], [1, 5], [4, 5], [4, 2]], id: \.self) { Lanes(question($0[0], $0[1]), isRevealed: true) }
            }
            .heroCard(.timing)
        }
    }

    @Test func wall() throws {
        try gallery("wall") {
            ForEach([46.0, 29, 14], id: \.self) { size in
                ForEach(WallState.Standing.allCases, id: \.self) { standing in
                    HStack(spacing: 5) { ForEach(PokemonType.allCases.prefix(7), id: \.self) { WallTile([$0, .steel], standing, size: size) } }
                }
            }
        }
    }

    @Test func ruler() throws {
        func tick(_ name: String, _ value: Double) -> StatLine.Tick { .init(id: name, name: name, value: value) }
        let lines = [
            StatLine(stat: .attack, range: 91.2...106.4, ticks: [tick("Attack 101.32", 101.32)]),
            StatLine(stat: .defense, range: 121.1...141.9, ticks: [tick("Defense 136.99", 136.99), tick("Defense 137.82", 137.82), tick("Defense 138.66", 138.66)]),
            StatLine(stat: .hp, range: 176...200, ticks: []),
        ]
        try gallery("ruler") {
            StatRuler(lines, stats: StatTriple(attack: 92.4, defense: 137.9, stamina: 193),
                      others: [StatTriple(attack: 104, defense: 124, stamina: 180), StatTriple(attack: 98, defense: 131, stamina: 191)],
                      outcomes: ["Defense 136.99": .met, "Defense 137.82": .met])
        }
    }

    /// 4.5:1 for text and 3:1 for marks, on every surface.
    @Test func contrast() {
        func check(_ color: Swatch, on surface: Swatch, _ minimum: Double, _ name: String, line: SourceLocation = #_sourceLocation) {
            #expect(color.light.contrast(with: surface.light) >= minimum, "\(name) light", sourceLocation: line)
            #expect(color.dark.contrast(with: surface.dark) >= minimum, "\(name) dark", sourceLocation: line)
        }
        let text = [("ink", Palette.ink), ("inkSoft", Palette.inkSoft), ("brand", Palette.brand), ("gain", Palette.gain), ("loss", Palette.loss),
                    ("goldInk", Palette.goldInk), ("danger", Palette.danger)] + League.allCases.map { ($0.label, Palette.league($0)) }
        for (surface, where_) in [(Palette.canvas, "canvas"), (Palette.arena, "arena"), (Palette.card, "card"), (Palette.well, "well"), (Palette.row, "row")] {
            for (name, color) in text { check(color, on: surface, 4.5, "\(name) on \(where_)") }
        }
        for type in PokemonType.allCases { check(type.swatch, on: Palette.card, 3, type.name) }
        // The marks for missed (a circle with an x) and not checked.
        for (surface, name) in [(Palette.canvas, "canvas"), (Palette.card, "card"), (Palette.well, "well")] {
            for scheme in [\Swatch.light, \Swatch.dark] {
                let under = surface[keyPath: scheme], mark = under.mixed(with: Palette.ink[keyPath: scheme], 0.6)  // as `quietMark`
                #expect(mark.contrast(with: under) >= 3, "quietMark on \(name)")
            }
        }
        // Only large text stands on a flood.
        for type in PokemonType.allCases { #expect(type.swatch.light.behindWhite(PokemonType.floodContrast).contrast(with: RGB(0xFFFFFF)) >= 3, "white on \(type.name) flood") }
        check(Palette.onGain, on: Palette.gain, 4.5, "onGain")
        check(Palette.onBrand, on: Palette.brand, 4.5, "onBrand")
        check(Palette.onGold, on: Palette.gold, 4.5, "onGold")
    }

    /// White on every gradient, also between its colors.
    @Test func whiteOnHeroes() {
        let white = RGB(0xFFFFFF)
        let heroes = PokemonType.allCases.flatMap { first in [Palette.hero([first])] + PokemonType.allCases.map { Palette.hero([first, $0]) } }
        for colors in heroes + League.allCases.map({ Palette.hero($0) }) + [Palette.timing, Palette.typeQuiz] {
            for (start, end) in zip(colors, colors.dropFirst()) { for share in stride(from: 0, through: 1, by: 0.25) { #expect(start.mixed(with: end, share).contrast(with: white) >= 4.5) } }
        }
    }

    private func gallery(_ name: String, @ViewBuilder _ content: () -> some View) throws {
        // Tests/BattleUITests/GalleryTests.swift -> native
        let native = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let folder = native.appending(path: "build/gallery")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (suffix, scheme, size) in [("", ColorScheme.light, DynamicTypeSize.large), ("-dark", .dark, .large), ("-AX5", .light, .accessibility5)] {
            let view = VStack(alignment: .leading, spacing: Spacing.m) { content() }
                .padding(Spacing.l).frame(width: 390, alignment: .leading)
                .foregroundStyle(.ink).background(.canvas)
                .environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, size)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            var image: CGImage?
            NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
            let png = NSBitmapImageRep(cgImage: try #require(image)).representation(using: .png, properties: [:])
            try #require(png).write(to: folder.appending(path: name + suffix + ".png"))
        }
    }
}
