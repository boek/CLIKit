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
        // Everything in one module: `import CLIKit`.
        .library(name: "CLIKit", targets: ["CLIKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        // The umbrella module programs import. It re-exports every library below.
        .target(name: "CLIKit", dependencies: [
            "LibCLI", "LibCLITesting", "LibComponents", "LibStyle", "LibTerminal", "LibTUI",
        ]),

        // The terminal: raw input, decoding, colors, images.
        .target(name: "LibTerminal"),
        // Styling text: colors, attributes, padding, borders, joining blocks.
        .target(name: "LibStyle", dependencies: ["LibTerminal"]),
        // SwiftUI-style views and layout.
        .target(name: "LibTUI", dependencies: ["LibStyle", "LibTerminal"]),
        // The runtime: programs, commands, subscriptions, rendering, command-line parsing.
        // Re-exports LibTerminal, LibTUI, and ArgumentParser.
        .target(name: "LibCLI", dependencies: [
            "LibTerminal",
            "LibTUI",
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        // Reusable components that draw as views: text input, lists, viewports, key bindings, help.
        .target(name: "LibComponents", dependencies: ["LibTUI", "LibStyle", "LibTerminal"]),
        // Driving programs in tests.
        .target(name: "LibCLITesting", dependencies: ["LibCLI", "LibTerminal"]),

        // Examples of building programs with the libraries; see Examples/.
        .executableTarget(name: "Counter", dependencies: ["CLIKit"], path: "Examples/Counter"),
        .executableTarget(name: "Picker", dependencies: ["CLIKit"], path: "Examples/Picker"),
        .executableTarget(name: "Pager", dependencies: ["CLIKit"], path: "Examples/Pager"),

        .testTarget(name: "LibTerminalTests", dependencies: ["LibTerminal"]),
        .testTarget(name: "LibStyleTests", dependencies: ["LibStyle", "LibTerminal"]),
        .testTarget(name: "LibTUITests", dependencies: ["LibTUI", "LibStyle", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibCLITests", dependencies: ["LibCLI", "LibCLITesting", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibComponentsTests", dependencies: ["LibComponents", "LibTUI", "LibStyle", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(name: "LibCLITestingTests", dependencies: ["LibCLITesting", "LibCLI", "LibTerminal"], swiftSettings: mainActorByDefault),
        .testTarget(
            name: "ExamplesTests",
            dependencies: ["Counter", "Picker", "Pager", "CLIKit"],
            exclude: ["__Snapshots__"],
            swiftSettings: mainActorByDefault
        ),
    ]
)
