# Getting Started

Write, run, and test a small interactive program.

## Add the libraries

Add the package to your `Package.swift`, then depend on the libraries your executable uses:

```swift
.executableTarget(name: "Counter", dependencies: [.product(name: "CLIKit", package: "CLIKit")]),
.testTarget(name: "CounterTests", dependencies: ["Counter"]),
```

`import CLIKit` is all a program or its tests need. It brings in this runtime along with views,
styles, components, the terminal types such as ``Key`` and ``Terminal``, and the testing helpers.

## Describe the model and its messages

The model is everything that can change while the program runs. Messages are everything that can
change it: key presses, timer ticks, results of work the program started.

```swift
struct Model {
    var count = 0
    var isCounting = false
}

enum Message: Sendable {
    case key(Key)
    case tick
}
```

## Update the model

``Program/update(_:_:)`` receives the model to change in place and a message. It returns a
``Command`` when there's work to do next, or nil.

```swift
func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
    switch message {
    case .key(.up): model.count += 1
    case .key(.character(" ")):
        model.isCounting.toggle()
        return model.isCounting ? .tick(.milliseconds(250)) { _ in .tick } : nil
    case .key(.character("q")): return .quit
    case .key: break
    case .tick:
        guard model.isCounting else { break }
        model.count += 1
        return .tick(.milliseconds(250)) { _ in .tick }
    }
    return nil
}
```

A tick delivers one message. Returning another tick from `update` repeats it, and stopping is simply
not returning one.

## Draw the view

``Program/view(_:)`` describes the screen with SwiftUI-style views from LibTUI. It's called after
every update, and the renderer only rewrites lines that changed:

```swift
func view(_ model: Model) -> some View {
    VStack(alignment: .leading, spacing: 1) {
        HStack {
            Text("Count: ")
            Text("\(model.count)").bold().foregroundColor(.ansi256(204))
            if model.isCounting {
                Text("  counting…").faint()
            }
        }
        Text("↑/↓ change   space auto   q quit").faint()
    }
    .padding(.horizontal, 2)
    .padding(.vertical, 1)
}
```

Views are offered the window's width, and in the alternate screen its height too, so a `Spacer`
can push a footer to the bottom. A view can also be a plain `String`, drawn exactly as written.

## Subscribe to input and run

Key presses, pastes, mouse events, and window sizes arrive through ``Program/subscriptions``.
Conforming to ``MainProgram`` makes the type the executable's entry point:

```swift
@main
struct Counter: MainProgram {
    var subscriptions: [Subscription<Message>] { [.keys(Message.key)] }
    func initialize() -> (Model, Command<Message>?) { (Model(), nil) }
    // update and view as above
}
```

`MainProgram.main()` parses the command line, runs the program on the system terminal, and exits
with 0, or 130 if interrupted.

## Take arguments

A ``MainProgram`` is also an ArgumentParser `ParsableArguments`, so it declares its command line
with `@Argument`, `@Option`, and `@Flag`. `--help` and usage errors are handled before the program
starts:

```swift
@main
struct Pager: MainProgram {
    @Argument(help: "The file to read.") var path: String
    @Flag(help: "Show line numbers.") var numbered = false
    // initialize, update, and view
}
```

Arguments are configuration, like any other property of the program. Work with side effects, such as
reading the file they name, belongs in a ``Command`` like any other: start it from `initialize`,
deliver the result as a message, and end with ``Command/exit(_:message:)`` if it fails. The message
is printed after the terminal is restored, to stderr for a nonzero status:

```swift
func initialize() -> (Model, Command<Message>?) {
    (Model(), Command { [path] in
        do { return .loaded(try String(contentsOfFile: path, encoding: .utf8)) }
        catch { return .failed(error.localizedDescription) }
    })
}

func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
    switch message {
    case .loaded(let text):
        model.viewport.content = text
    case .failed(let reason):
        return .exit(1, message: "Can't read \(path): \(reason)")
    // …
    }
    return nil
}
```

Choose how the program runs, such as in the alternate screen or with mouse events, with
``MainProgram/options``:

```swift
var options: ProgramOptions { ProgramOptions(altScreen: true, mouse: .clicks) }
```

In tests, start the program from arguments as `main()` would:

```swift
let model = try await TestTerminal().run(Pager.self, arguments: ["notes.txt"]) { terminal in
    try await terminal.waitFor(text: "notes.txt")
    terminal.press(.character("q"))
}
```

Avoid building it with `init()`: an argument's default value is only applied by parsing.

## Test it

LibCLITesting runs the program on a fake terminal and lets a script type keys and wait for what
appears on screen:

```swift
@Test func counts() async throws {
    let model = try await TestTerminal().run(Counter()) { terminal in
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.up, .up)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("q"))
    }
    #expect(model.count == 2)
}
```

The package's `Examples` directory has complete programs to read and run:
`swift run Counter`, `swift run Picker Swift Rust Go`, and `swift run Pager README.md`.
