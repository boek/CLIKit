// swift-tools-version: 6.2

import PackageDescription

/// Test targets that build views: views run on the main actor, as in SwiftUI, and this saves
/// marking every test `@MainActor`.
let mainActorByDefault: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "CLIKit",
    // macOS 14 for parameter packs in generic types (LibTUI's TupleView).
    platforms: [.macOS(.v14)],
    products: [
        // Everything an app needs in one module: `import CLIKit`.
        .library(name: "CLIKit", targets: ["CLIKit"]),
        // Driving apps on a fake terminal in tests: `import CLIKitTesting`.
        .library(name: "CLIKitTesting", targets: ["CLIKitTesting"]),
        // Markdown rendered as styled text, separate so CLIKit alone doesn't need swift-markdown.
        .library(name: "CLIKitMarkdown", targets: ["CLIKitMarkdown"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        .package(url: "https://github.com/swiftlang/swift-markdown", from: "0.5.0"),
    ],
    targets: [
        // The umbrella module apps import. It re-exports the libraries below, except the testing
        // helpers and Markdown, which have products of their own.
        .target(name: "CLIKit", dependencies: [
            "LibCLI", "LibComponents", "LibTerminal", "LibTUI",
        ]),
        // The umbrella module tests import. It re-exports LibCLITesting.
        .target(name: "CLIKitTesting", dependencies: ["LibCLITesting"]),

        // The terminal: raw input, decoding, colors, images.
        .target(name: "LibTerminal"),
        // SwiftUI-style views, state, layout, and styling text.
        .target(name: "LibTUI", dependencies: ["LibTerminal"]),
        // The runtime: apps, scenes, rendering, environment actions, command-line parsing.
        // Re-exports LibTerminal, LibTUI, and ArgumentParser.
        .target(name: "LibCLI", dependencies: [
            "LibTerminal",
            "LibTUI",
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        // Reusable components that draw as views: text input, lists, viewports, key bindings, help.
        .target(name: "LibComponents", dependencies: ["LibTUI", "LibTerminal"]),
        // Markdown documents as lines of styled Text.
        .target(name: "CLIKitMarkdown", dependencies: [
            "LibTUI",
            .product(name: "Markdown", package: "swift-markdown"),
        ]),
        // Driving programs in tests.
        .target(name: "LibCLITesting", dependencies: ["LibCLI", "LibTerminal"]),

        // Examples of building programs with the libraries; see Examples/.
        .executableTarget(name: "Counter", dependencies: ["CLIKit"], path: "Examples/Counter"),
        .executableTarget(name: "Picker", dependencies: ["CLIKit"], path: "Examples/Picker"),
        .executableTarget(name: "Pager", dependencies: ["CLIKit"], path: "Examples/Pager"),

        .testTarget(name: "LibTerminalTests", dependencies: ["LibTerminal"]),
        .testTarget(name: "LibTUITests", dependencies: ["LibTUI", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibCLITests", dependencies: ["LibCLI", "LibCLITesting", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibComponentsTests", dependencies: ["LibComponents", "LibTUI", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibCLITestingTests", dependencies: ["LibCLITesting", "LibCLI", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "CLIKitMarkdownTests", dependencies: ["CLIKitMarkdown", "LibTUI", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(
            name: "ExamplesTests",
            dependencies: ["Counter", "Picker", "Pager", "CLIKit", "CLIKitTesting"],
            exclude: ["__Snapshots__"],
            swiftSettings: mainActorByDefault
        ),
    ]
)
