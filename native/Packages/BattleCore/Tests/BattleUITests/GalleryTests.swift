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
                                             ("hairline", .hairline), ("quietMark", .quietMark), ("surfaceRaised", .surfaceRaised)]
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
            HStack { VerdictMark(.met); VerdictMark(.missed); VerdictMark(.unchecked) }
            Hatch().stroke(.quietMark).frame(height: 24).clipped()
            ForEach(PokemonType.allCases, id: \.self) { TypeChip($0) }
        }
    }

    @Test func ruler() throws {
        func tick(_ name: String, _ value: Double) -> StatLine.Tick { .init(id: name, name: name, value: value) }
        let lines = [
            StatLine(stat: .attack, range: 91.2...106.4, ticks: [tick("Attack 101.32", 101.32)]),
            StatLine(stat: .defense, range: 121.1...141.9, ticks: [tick("Bulk 136.99", 136.99), tick("Bulk 137.82", 137.82), tick("Bulk 138.66", 138.66)]),
            StatLine(stat: .hp, range: 176...200, ticks: []),
        ]
        try gallery("ruler") {
            StatRuler(lines, stats: StatTriple(attack: 92.4, defense: 137.9, stamina: 193),
                      others: [StatTriple(attack: 104, defense: 124, stamina: 180), StatTriple(attack: 98, defense: 131, stamina: 191)],
                      outcomes: ["Bulk 136.99": .met, "Bulk 137.82": .met])
        }
    }

    /// 4.5:1 for text and 3:1 for marks, on both surfaces.
    @Test func contrast() {
        for (surface, name) in [(Palette.surface, "surface"), (Palette.surfaceRaised, "raised")] {
            for (color, minimum) in [(Palette.ink, 4.5), (Palette.inkSoft, 4.5), (Palette.gain, 4.5), (Palette.loss, 4.5)]
                + PokemonType.allCases.map({ ($0.swatch, 3.0) }) {
                #expect(color.light.contrast(with: surface.light) >= minimum, "\(color) light on \(name)")
                #expect(color.dark.contrast(with: surface.dark) >= minimum, "\(color) dark on \(name)")
            }
        }
        #expect(Palette.onGain.light.contrast(with: Palette.gain.light) >= 4.5)
        #expect(Palette.onGain.dark.contrast(with: Palette.gain.dark) >= 4.5)
    }

    private func gallery(_ name: String, @ViewBuilder _ content: () -> some View) throws {
        // Tests/BattleUITests/GalleryTests.swift -> native
        let native = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let folder = native.appending(path: "build/gallery")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (suffix, scheme, size) in [("", ColorScheme.light, DynamicTypeSize.large), ("-dark", .dark, .large), ("-AX5", .light, .accessibility5)] {
            let view = VStack(alignment: .leading, spacing: Spacing.m) { content() }
                .padding(Spacing.l).frame(width: 390, alignment: .leading)
                .foregroundStyle(.ink).background(.surface)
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
