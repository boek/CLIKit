# ``LibCLI``

Build interactive terminal apps in Swift the way you build SwiftUI apps.

## Overview

An ``App`` describes its interface in `body`: a ``Window`` whose content is a view. Views keep
their own state with `@State`, react to keys with `onKeyPress`, and do work with side effects, such
as reading files or waiting on timers, in `task`. The runtime reads keys, mouse events, and pastes
from the terminal, hands them to the views that asked for them, and redraws only the lines that
changed.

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

An app is also an ArgumentParser command, so it declares its arguments with `@Argument`,
`@Option`, and `@Flag`, and gets `--help`, usage errors, and subcommands for free.

LibCLI is one of a family of libraries:

| Library | Purpose |
|---|---|
| LibTerminal | The terminal itself: raw input, decoding keys and mouse events, colors, images. Re-exported by LibCLI. |
| LibCLI | Apps, scenes, the runtime, and the environment actions views use to reach it. |
| LibTUI | SwiftUI-style views, state, environment, event handlers, key bindings, layout, and text styles. Re-exported by LibCLI. |
| LibComponents | Reusable views: text fields, lists, viewports, and key help. |
| LibCLITesting | A fake terminal for driving apps in tests, a screen emulator, and snapshots. A separate product, `import CLIKitTesting`. |
| CLIKitMarkdown | Markdown rendered as styled text. A separate product, not part of `import CLIKit`. |

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:StateAndDataFlow>
- ``App``
- ``Scene``
- ``Window``
- ``SceneConfiguration``

### Terminal input

- <doc:HandlingInput>
- ``MouseTracking``

### Reaching the runtime

- ``QuitAction``
- ``ExitAction``
- ``InterruptAction``
- ``TerminalActions``
- ``TraceEvent``

### Exiting

- ``Exit``
- ``AppError``

### Moving from 1.0

- <doc:MigratingFrom1>

### Line-based programs

Programs that read lines from standard input and write output, without a full-screen interface.

- ``LineProgram``
