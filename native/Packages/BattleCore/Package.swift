// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BattleCore",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [
        .library(name: "BattleCore", targets: ["BattleCore"]),
    ],
    targets: [
        // All logic. Foundation only: no UIKit, SwiftUI or SwiftData.
        .target(name: "BattleCore", resources: [.process("Targets/Resources")]),
        // Goldens are written by tools/golden: gopvpsim_* from gopvpsim, the rest from the Python app.
        .testTarget(name: "BattleCoreTests", dependencies: ["BattleCore"], resources: [.copy("Goldens")]),
    ]
)
