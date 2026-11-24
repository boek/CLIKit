# Getting Started

Write, run, and test a small interactive program.

## Add the libraries

Add the package to your `Package.swift`, then depend on the libraries your executable uses:

```swift
.executableTarget(name: "Counter", dependencies: ["LibCLI", "LibStyle", "LibComponents"]),
.testTarget(name: "CounterTests", dependencies: ["Counter", "LibCLITesting"]),
```

`import LibCLI` is all a program needs for the runtime. It also brings in the terminal types it uses,
such as ``Key``, `MouseEvent`, and ``Terminal``.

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
    init(invocation: Invocation, terminal: Terminal) {}
    var subscriptions: [Subscription<Message>] { [.keys(Message.key)] }
    func initialize() -> (Model, Command<Message>?) { (Model(), nil) }
    // update and view as above
}
```

`MainProgram.main()` builds the program from the command line, runs it on the system terminal, and
exits with 0, or 130 if interrupted. Throw ``Exit`` from `init(invocation:terminal:)` to print help
or a usage error instead of starting.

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
