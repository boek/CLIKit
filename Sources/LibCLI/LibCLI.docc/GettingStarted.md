# Getting Started

Write, run, and test a small interactive app.

## Add the libraries

Add the package to your `Package.swift`, then depend on CLIKit from your executable, and on
CLIKitTesting from its tests:

```swift
.package(url: "https://github.com/boek/CLIKit", from: "3.0.0"),

.executableTarget(name: "Counter", dependencies: [.product(name: "CLIKit", package: "CLIKit")]),
.testTarget(name: "CounterTests", dependencies: [
    "Counter",
    .product(name: "CLIKitTesting", package: "CLIKit"),
]),
```

`import CLIKit` is all an app needs. It brings in the runtime along with views, state, styles,
components, and the terminal types such as ``Key`` and ``Terminal``. Tests also
`import CLIKitTesting` for the fake terminal.

## Describe the app

The ``App`` is the entry point. Mark it `@main` and return a ``Window`` from `body`:

```swift
@main
struct Counter: App {
    static let configuration = CommandConfiguration(abstract: "Count with the arrow keys.")

    var body: some Scene {
        Window { CounterView() }
    }
}
```

`configuration` is ArgumentParser's: it gives the app its `--help` text. Arguments declared on the
app with `@Argument`, `@Option`, and `@Flag` are parsed before `body` is read, so pass them to the
views that need them, as in `Window { PagerView(path: path) }`.

## Keep state in views

A view's `@State` lasts as long as the view stays in the same place on screen. Changing it draws a
new frame:

```swift
struct CounterView: View {
    @State private var count = 0
    @State private var isCounting = false
    @Environment(\.quit) private var quit

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text("Count: ")
                Text("\(count)").bold()
                if isCounting { Text("  counting…").faint() }
            }
            Text("↑/↓ change   space auto   q quit").faint()
        }
        .padding(1)
        .onKeyPress(.up) { count += 1 }
        .onKeyPress(.down) { count -= 1 }
        .onKeyPress(.character(" ")) { isCounting.toggle() }
        .onKeyPress(.character("q")) { quit() }
    }
}
```

`@Environment(\.quit)` reads an action from the runtime. Calling it ends the app after drawing the
final frame. ``ExitAction`` ends it with a status and message instead.

## Do work in tasks

`task` starts work when its view appears and cancels it when the view goes away or the app ends.
`task(id:)` also restarts the work whenever its id changes, which makes a timer that runs only while
counting is on:

```swift
.task(id: isCounting) {
    guard isCounting else { return }
    while true {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        count += 1
    }
}
```

Tasks run on the main actor, like everything else in the views, so they can change state directly.
Work that can fail ends the app from the task when it has to:

```swift
.task {
    do {
        text = try String(contentsOfFile: path, encoding: .utf8)
    } catch {
        exit(1, message: "Can't read \(path): \(error.localizedDescription)")
    }
}
```

While a task runs on the main actor, the app can't take keys or redraw. Do slow work, such as
reading and splitting a large file, in a detached task and keep only the result:

```swift
.task {
    let path = path
    do {
        lines = try await Task.detached {
            TextBlock.lines(try String(contentsOfFile: path, encoding: .utf8))
        }.value
    } catch {
        exit(1, message: "Can't read \(path): \(error.localizedDescription)")
    }
}
```

## Choose how it runs

Scene modifiers set how the window draws and what it asks of the terminal:

```swift
Window { PagerView(path: path) }
    .presentation(.fullScreen)   // the alternate screen; .inline, the default, draws below the prompt
    .mouseTracking(.clicks)
```

Inline, views take only the lines they need, and the final frame stays behind when the app ends. Full
screen, views are offered the whole window, so a `Spacer` can push a footer to the bottom.

## Run it

```sh
swift run Counter
```

The app exits with status 0 when it quits, 130 when interrupted with Ctrl-C, the status passed to
``ExitAction``, or 1 after printing any other error.

## Test it

`TestTerminal` from CLIKitTesting runs an app or a single view on a fake terminal while a script
types keys and waits for the screen to change:

```swift
@Test func countsWithKeys() async throws {
    let terminal = TestTerminal()
    try await terminal.run(CounterView()) { terminal in
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.up, .up)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("q"))
    }
}
```

Run the whole app from command-line arguments with `run(Counter.self, arguments: [...])`. State is
private to views, as in SwiftUI, so tests check what's on the screen.
