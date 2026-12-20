// swift-tools-version: 6.0
//
// Tuck: a clipboard manager for macOS written from scratch.
// It depends on nothing but Apple's own frameworks: this file declares no package dependencies,
// and scripts/audit.sh fails the build if one ever appears.

import PackageDescription

let package = Package(
    name: "Tuck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Tuck", targets: ["Tuck"]),
    ],
    targets: [
        // Everything that can be tested without a running app: models, rules, search, encryption, storage.
        .target(name: "TuckCore", path: "Sources/TuckCore"),
        // The app itself: pasteboard, hotkey, panel, menu bar item, settings.
        .executableTarget(name: "Tuck", dependencies: ["TuckCore"], path: "Sources/Tuck"),
        .testTarget(name: "TuckCoreTests", dependencies: ["TuckCore"], path: "Tests/TuckCoreTests"),
    ]
)
