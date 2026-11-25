# CLIKit

Swift libraries for writing interactive terminal apps the way you write SwiftUI apps: an `App`
with a `Window`, views with `@State`, and behavior from modifiers like `.onKeyPress` and `.task`.

```swift
.package(path: "../CLIKit"),  // or a git URL once it has its own repository

.executableTarget(name: "MyTool", dependencies: [
    .product(name: "CLIKit", package: "CLIKit"),
]),
.testTarget(name: "MyToolTests", dependencies: ["MyTool"]),
```

`import CLIKit` brings in everything: the runtime, views, styles, components, the terminal,
ArgumentParser, and the testing helpers.

To show Markdown, also depend on `.product(name: "CLIKitMarkdown", package: "CLIKit")` and
`import CLIKitMarkdown`. `MarkdownRenderer` turns a document into lines of styled `Text` for a
`Viewport`, and draws wikilinks (`[[Page]]`, `[[Page|alias]]`) as links. It's a separate product so apps without it don't build swift-markdown.

Requires macOS 14 (for the parameter packs in LibTUI's view builder) and Swift 6.2.

## Modules

CLIKit is built from these modules, which it re-exports. They're internal to the package for now;
import `CLIKit`.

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
