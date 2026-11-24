# ``LibCLI``

Build interactive terminal programs in Swift with The Elm Architecture.

## Overview

LibCLI runs a ``Program``: a starting model, an `update` function that changes the model in
response to messages, and a `view` that describes the screen with SwiftUI-style views. The runtime reads keys, mouse
events, and pastes from the terminal, delivers them as messages, and redraws only the lines that
changed. Side effects such as network requests and timers are ``Command``s that the runtime performs
for you, so `update` and `view` stay pure and easy to test.

```swift
import LibCLI

@main
struct Counter: MainProgram {
    init(invocation: Invocation, terminal: Terminal) {}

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

LibCLI is one of a family of libraries:

| Library | Purpose |
|---|---|
| LibTerminal | The terminal itself: raw input, decoding keys and mouse events, colors, images. Re-exported by LibCLI. |
| LibCLI | The runtime: programs, commands, subscriptions, rendering. |
| LibTUI | SwiftUI-style views: `Text`, stacks, spacers, frames, padding, borders. Re-exported by LibCLI. |
| LibStyle | Lower-level styling of text: colors, attributes, padding, borders, joining blocks. Re-exported by LibTUI. |
| LibComponents | Reusable pieces: text input, lists, scrolling views, key bindings and help. |
| LibCLITesting | A fake terminal for driving programs in tests, a screen emulator, and snapshots. |

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:TheElmArchitecture>
- ``Program``
- ``MainProgram``
- ``ProgramOptions``

### Doing work

- ``Command``
- ``Subscription``

### Terminal input

- <doc:HandlingInput>
- ``MouseTracking``

### Exiting

- ``Exit``
- ``ProgramError``

### Line-based programs

Programs that read lines from standard input and write output, without a full-screen interface.

- ``Runtime``
- ``Application``
- ``Invocation``
- ``Event``
- ``Action``
- ``Transition``
