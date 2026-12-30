// swift-tools-version: 6.0
// SPDX-License-Identifier: MIT
import PackageDescription

// PestoCore is the UI-free engine: pasteboard watching, storage (SwiftData models and the storage actor), sync, paste,
// predicate.
// It builds and tests independently of Xcode — useful for CI and fast local iteration. Swift 6 language mode
// (tools 6.0) already checks concurrency strictly in every target, so no StrictConcurrency flag is set.
// PestoCLI and swift test consume this package; Pesto.app and PestoMobile build the same Sources/Core as one dynamic
// framework per platform in Pesto.yml (PestoCoreMacFramework / PestoCoreFramework).

let package = Package(
    name: "PestoCore",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "PestoExtensionCore", targets: ["PestoExtensionCore"]),
        .library(name: "PestoCore", targets: ["PestoCore"]),
        .library(name: "PestoCoreExtension", targets: ["PestoExtensionCore"]),
        .library(name: "PestoCoreNetworking", targets: ["PestoCoreNetworking"])
    ],
    dependencies: [
        // No third-party deps in Core. Sparkle and snapshot-testing live in the Xcode-side targets.
    ],
    targets: [
        .target(
            name: "PestoExtensionCore",
            path: "Sources/ExtensionCore",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "PestoCore",
            dependencies: ["PestoExtensionCore"],
            path: "Sources/Core",
            exclude: [
                "AI/CLAUDE.md", "Backup/CLAUDE.md", "Paste/CLAUDE.md", "Pasteboard/CLAUDE.md", "Storage/CLAUDE.md",
                "Sync/CLAUDE.md"
            ],
            // The SwiftData @Model files (Storage/Models) need Xcode's macro plugin, which is the toolchain every
            // supported build already uses (CommandLineTools cannot build this package at all, see AGENTS.md).
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "PestoCoreNetworking",
            dependencies: ["PestoCore"],
            path: "Sources/CoreNetworking",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .executableTarget(
            name: "PestoCLI",
            dependencies: ["PestoCore"],
            path: "Sources/CLI",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .executableTarget(
            name: "SyncPeerTool",
            dependencies: ["PestoCore"],
            path: "Tests/SyncPeerTool",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "PestoCoreTests",
            dependencies: ["PestoExtensionCore", "PestoCore", "PestoCoreNetworking", "SyncPeerTool"],
            path: "Tests/PestoCoreTests",
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "PestoRegressionTests",
            dependencies: ["PestoExtensionCore", "PestoCore"],
            path: "Tests/PestoRegressionTests"
        )
    ]
)
