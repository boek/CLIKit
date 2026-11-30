# CLIKit

[![CI](https://github.com/boek/CLIKit/actions/workflows/ci.yml/badge.svg)](https://github.com/boek/CLIKit/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Write interactive terminal apps the way you write SwiftUI apps: an `App` with a `Window`, views
with `@State`, and behavior from modifiers like `.onKeyPress` and `.task`. CLIKit draws inline
below the shell prompt or full screen, and redraws only the lines that change.

<!-- Record with `vhs docs/demo.tape`, then uncomment:
![Counter and Picker running in a terminal](docs/demo.gif)
-->

## Installation

Add CLIKit to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/boek/CLIKit", from: "3.0.0"),
],
targets: [
    .executableTarget(name: "MyTool", dependencies: [
        .product(name: "CLIKit", package: "CLIKit"),
    ]),
    .testTarget(name: "MyToolTests", dependencies: [
        "MyTool",
        .product(name: "CLIKitTesting", package: "CLIKit"),
    ]),
]
```

`import CLIKit` brings in everything an app needs: the runtime, views, styles, components, the
terminal, and ArgumentParser. Tests also `import CLIKitTesting` to drive apps on a fake terminal.

To show Markdown, also depend on `.product(name: "CLIKitMarkdown", package: "CLIKit")` and
`import CLIKitMarkdown`. `MarkdownRenderer` turns a document into lines of styled `Text` for a
`Viewport`, and draws wikilinks (`[[Page]]`, `[[Page|alias]]`) as links. It's a separate product
so apps without it don't build swift-markdown.

Requires Swift 6.2, and macOS 14 or later (for the parameter packs in LibTUI's view builder). CI also builds and tests on Linux.

## Modules

CLIKit is built from these modules. They aren't products of their own: import `CLIKit`, which
re-exports all of them except LibCLITesting, which `CLIKitTesting` re-exports.

| Module | Purpose |
|---|---|
| **LibTerminal** | Raw input, decoding keys, pastes, mouse events, and terminal replies; colors and color profiles; kitty graphics and half-block images. |
| **LibCLI** | Apps and the runtime: `App` for `@main`, with command-line arguments from [ArgumentParser](https://github.com/apple/swift-argument-parser); `Window` and scene modifiers; rendering; and environment actions such as `quit`, `exit`, and `terminal`. Re-exports ArgumentParser. |
| **LibTUI** | SwiftUI-style views and data flow: `View`, `@ViewBuilder`, `@State`, `@Binding`, `@Environment`, `@FocusState`, `Text`, stacks, `ForEach`, `GeometryReader`; layout modifiers like `.padding` and `.frame`; `Style` for text colors and attributes; and event and lifecycle modifiers like `.onKeyPress` (with `KeyBinding`), `.onTapGesture`, `.focusable`, and `.task`. |
| **LibComponents** | `TextField`, `List`, `Viewport`, `Keymap`, and `Help`. |
| **LibCLITesting** | `TestTerminal` for driving apps in tests, `Screen` for checking what's on it, and `Snapshots`. |

```swift
import CLIKit

@main
struct Counter: App {
    var body: some Scene {
        Window { CounterView() }
    }
}

struct CounterView: View {
    @State private var count = 0
    @Environment(\.quit) private var quit

    var body: some View {
        VStack(alignment: .leading) {
            Text("Count: ") + Text("\(count)").bold()
            Text("↑/↓ to change, q to quit").faint()
        }
        .onKeyPress(.up) { count += 1 }
        .onKeyPress(.down) { count -= 1 }
        .onKeyPress(.character("q")) { quit() }
    }
}
```

Coming from CLIKit 1.0's `Program`, `Command`, and `Subscription`? See *Migrating from CLIKit 1.0*
in LibCLI's documentation.

### Examples

`Examples/` has small apps built only on the libraries:

```sh
swift run Counter                       # state, key handlers, a timer task, help
swift run Picker Swift Rust Go Zig      # an inline picker: filtering, lists, the mouse, printing the result
swift run Pager README.md               # a pager: full screen, Viewport, reading a file in a task
```

### Documentation

Each library has a DocC catalog with articles, starting with *Getting Started* in LibCLI. It's
published on the [Swift Package Index](https://swiftpackageindex.com/boek/CLIKit/documentation).
To build it locally, choose **Product › Build Documentation** in Xcode, or run:

```sh
xcodebuild docbuild -scheme LibCLI -destination 'platform=macOS'
```

## Tests

```sh
swift test
```

Snapshot tests keep reference screens in `__Snapshots__` folders beside the tests. After an
intentional change to what a screen shows, re-record them with `SNAPSHOT_RECORD=1 swift test`.

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Report security
problems privately, as described in [SECURITY.md](SECURITY.md). Changes are listed in
[CHANGELOG.md](CHANGELOG.md).

## License

CLIKit is available under the MIT license. See [LICENSE](LICENSE).
