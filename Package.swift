// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CLIKit",
    // macOS 14 for parameter packs in generic types (LibTUI's TupleView).
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LibTerminal", targets: ["LibTerminal"]),
        .library(name: "LibCLI", targets: ["LibCLI"]),
        .library(name: "LibTUI", targets: ["LibTUI"]),
        .library(name: "LibStyle", targets: ["LibStyle"]),
        .library(name: "LibComponents", targets: ["LibComponents"]),
        .library(name: "LibCLITesting", targets: ["LibCLITesting"]),
        .executable(name: "Counter", targets: ["Counter"]),
        .executable(name: "Picker", targets: ["Picker"]),
        .executable(name: "Pager", targets: ["Pager"]),
    ],
    targets: [
        // The terminal: raw input, decoding, colors, images.
        .target(name: "LibTerminal"),
        // Styling text: colors, attributes, padding, borders, joining blocks.
        .target(name: "LibStyle", dependencies: ["LibTerminal"]),
        // SwiftUI-style views and layout.
        .target(name: "LibTUI", dependencies: ["LibStyle", "LibTerminal"]),
        // The runtime: programs, commands, subscriptions, rendering. Re-exports LibTerminal and LibTUI.
        .target(name: "LibCLI", dependencies: ["LibTerminal", "LibTUI"]),
        // Reusable components: text input, lists, viewports, key bindings, help.
        .target(name: "LibComponents", dependencies: ["LibStyle", "LibTerminal"]),
        // Driving programs in tests.
        .target(name: "LibCLITesting", dependencies: ["LibCLI", "LibTerminal"]),

        // Examples of building programs with the libraries; see Examples/.
        .executableTarget(name: "Counter", dependencies: ["LibCLI", "LibComponents"], path: "Examples/Counter"),
        .executableTarget(name: "Picker", dependencies: ["LibCLI", "LibComponents"], path: "Examples/Picker"),
        .executableTarget(name: "Pager", dependencies: ["LibCLI", "LibComponents"], path: "Examples/Pager"),

        .testTarget(name: "LibTerminalTests", dependencies: ["LibTerminal"]),
        .testTarget(name: "LibStyleTests", dependencies: ["LibStyle", "LibTerminal"]),
        .testTarget(name: "LibTUITests", dependencies: ["LibTUI", "LibStyle", "LibTerminal"]),
        .testTarget(name: "LibCLITests", dependencies: ["LibCLI", "LibCLITesting", "LibTerminal"]),
        .testTarget(name: "LibComponentsTests", dependencies: ["LibComponents", "LibStyle", "LibTerminal"]),
        .testTarget(name: "LibCLITestingTests", dependencies: ["LibCLITesting", "LibCLI", "LibTerminal"]),
        .testTarget(
            name: "ExamplesTests",
            dependencies: ["Counter", "Picker", "Pager", "LibCLI", "LibCLITesting"],
            exclude: ["__Snapshots__"]
        ),
    ]
)
