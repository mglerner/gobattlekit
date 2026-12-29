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
        .target(name: "BattleCore"),
        // Goldens are written by tools/golden/generate_goldens.py from the Python app.
        .testTarget(name: "BattleCoreTests", dependencies: ["BattleCore"], resources: [.copy("Goldens")]),
    ]
)
