# CLIKit

Swift libraries for writing interactive terminal programs, in the style of
[Bubble Tea](https://github.com/charmbracelet/bubbletea) with SwiftUI-style views.

```swift
.package(path: "../CLIKit"),  // or a git URL once it has its own repository

.executableTarget(name: "MyTool", dependencies: [
    .product(name: "CLIKit", package: "CLIKit"),
]),
.testTarget(name: "MyToolTests", dependencies: ["MyTool"]),
```

`import CLIKit` brings in everything: the runtime, views, styles, components, the terminal,
ArgumentParser, and the testing helpers.

Requires macOS 14 (for the parameter packs in LibTUI's view builder) and Swift 6.2.

## Modules

CLIKit is built from these modules, which it re-exports. They're internal to the package for now;
import `CLIKit`.

| Module | Purpose |
|---|---|
| **LibTerminal** | Raw input, decoding keys, pastes, mouse events, and terminal replies; colors and color profiles; kitty graphics and half-block images. |
| **LibCLI** | The runtime: `Program` (model, update, view), commands, subscriptions, rendering, terminal queries, and `MainProgram` for `@main`, with command-line arguments from [ArgumentParser](https://github.com/apple/swift-argument-parser). Re-exports ArgumentParser. |
| **LibTUI** | SwiftUI-style views: `View`, `@ViewBuilder`, `Text`, `VStack`/`HStack`, `Spacer`, `ForEach`, `GeometryReader`, and modifiers like `.padding`, `.frame`, `.border`, `.bold`. |
| **LibStyle** | `Style` for colors, padding, borders, sizing, and alignment; `Layout` for joining blocks; `TextBlock` for measuring and wrapping. |
| **LibComponents** | `TextInput`, `List`, `Viewport`, `KeyBinding`, and `Help`. |
| **LibCLITesting** | `TestTerminal` for driving programs in tests, `Screen` for checking what's on it, and `Snapshots`. |

```swift
import CLIKit

@main
struct Counter: MainProgram {
    var subscriptions: [Subscription<Key>] { [.keys { $0 }] }

    func initialize() -> (Int, Command<Key>?) { (0, nil) }

    func update(_ count: inout Int, _ key: Key) -> Command<Key>? {
        switch key {
        case .up: count += 1
        case .down: count -= 1
        case .character("q"): return .quit
        default: break
        }
        return nil
    }

    func view(_ count: Int) -> some View {
        VStack(alignment: .leading) {
            Text("Count: ") + Text("\(count)").bold()
            Text("↑/↓ to change, q to quit").faint()
        }
    }
}
```

### Examples

`Examples/` has small programs built only on the libraries:

```sh
swift run Counter                       # Program basics, timers, help
swift run Picker Swift Rust Go Zig      # an inline picker: filtering, lists, the mouse, printing the result
swift run Pager README.md               # a pager: Viewport, borders, layout derived from the window
```

### Documentation

Each library has a DocC catalog with articles, starting with *Getting Started* in LibCLI. In Xcode,
choose **Product › Build Documentation**, or run:

```sh
xcodebuild docbuild -scheme LibCLI -destination 'platform=macOS'
```

## Tests

```sh
swift test
```

Snapshot tests keep reference screens in `__Snapshots__` folders beside the tests. After an
intentional change to what a screen shows, re-record them with `SNAPSHOT_RECORD=1 swift test`.
