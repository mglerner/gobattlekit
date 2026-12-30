// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BattleCore",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [
        .library(name: "BattleCore", targets: ["BattleCore"]),
        .library(name: "BattleUI", targets: ["BattleUI"]),
    ],
    targets: [
        // All logic. Foundation only: no UIKit, SwiftUI or SwiftData.
        .target(name: "BattleCore", resources: [.process("Targets/Resources")]),
        // Goldens are written by tools/golden: gopvpsim_* from gopvpsim, the rest from the Python app.
        .testTarget(name: "BattleCoreTests", dependencies: ["BattleCore"], resources: [.copy("Goldens")]),
        // Tokens and SwiftUI components. Also builds on macOS, so that tests can render them to pictures.
        .target(name: "BattleUI", dependencies: ["BattleCore"]),
        .testTarget(name: "BattleUITests", dependencies: ["BattleUI"]),
    ]
)
