# Migrating from CLIKit 1.0

Move a 1.0 program, built on The Elm Architecture, to 2.0's SwiftUI-style apps.

## Overview

CLIKit 2.0 replaces `Program`, `MainProgram`, `Command`, `Subscription`, and `ProgramOptions`. A
program's model becomes state in its views, its messages become event handlers, and its commands
become tasks and environment actions. Views, layout, `KeyBinding`, `Help`, `TestTerminal`, `Screen`,
and `Snapshots` work as before, apart from the styling changes below.

## The entry point

| 1.0 | 2.0 |
|---|---|
| `struct Tool: MainProgram` | `struct Tool: App` with `var body: some Scene { Window { ToolView() } }` |
| `var options: ProgramOptions { ProgramOptions(altScreen: true, mouse: .clicks) }` | `.presentation(.fullScreen).mouseTracking(.clicks)` on the window |
| `@Argument var path: String` on the program | The same on the app, passed to the view: `Window { ToolView(path: path) }` |
| `ProgramOptions(trace:)` | `.trace { event in ... }` on the window |

## Model and update

| 1.0 | 2.0 |
|---|---|
| `struct Model` and `initialize()` | `@State` properties on the views that use them, or an `@Observable` class |
| `update` handling `.key(...)` | `.onKeyPress(...)` |
| `Subscription.paste`, `.mouse`, `.focus` | `.onPaste`, `.onTapGesture` and `.onMouse`, `@Environment(\.isWindowFocused)` |
| `Subscription.windowSize` | `@Environment(\.windowSize)`, with `onChange(of:)` to react to it |
| `Subscription.stream`, `Subscription.every` | A `.task` that loops over the sequence or sleeps |

## Commands

| 1.0 | 2.0 |
|---|---|
| `Command { ... }` returning a message | A `.task`, or a `Task` from a handler, that sets state |
| `.tick` repeated from `update` | `.task(id: isRunning)` with a sleep loop |
| `.quit`, `.exit(1, message:)`, `.interrupt` | `@Environment(\.quit)`, `\.exit`, `\.interrupt` |
| `.println`, `.setWindowTitle`, `.query`, `.setMouseTracking`, `.writeControlSequence` | Methods of `@Environment(\.terminal)` |
| `.enterAltScreen`, `.exitAltScreen` | `terminal.enterFullScreen()`, `terminal.exitFullScreen()` |

## Components

| 1.0 | 2.0 |
|---|---|
| `TextInput` in the model, `handle(key)`, `view()` | `TextField("Placeholder", text: $text, prompt: "› ")`, styled with `.textFieldStyle(_:)` |
| `List` in the model, `handle(key)`, `view { ... }`, `index(at:)` | `List(items, selection: $selection) { item, isSelected in ... }`, clicks included, sized by layout |
| `Viewport` in the model, with a height set by hand | `@State var position = ViewportPosition()` and `Viewport(lines, position: $position)`, sized by layout |
| `ComponentID` | Not needed: views get their own identity from where they are |

## Styling

`Style` only colors text now. Lay out with views instead of styles and `Layout`:

| 1.0 | 2.0 |
|---|---|
| `Style().padding(…)`, `.margin(…)` | `.padding(…)` on the view |
| `Style().border(.rounded)` | `.border(.rounded)` on the view |
| `Style().width(…)`, `.height(…)`, `.align(…)` | `.frame(width:height:alignment:)` |
| `Style().overflow(.truncate())` | `Text(…).lineLimit(1)` |
| `Layout.horizontal`, `Layout.vertical`, `Layout.place` | `HStack`, `VStack`, `.frame(…)` |
| `Help.Entry(key:description:)` | `KeyBinding.HelpEntry`, or `KeyBinding(help: "↑↓", "move")` for help only |

LibStyle is now part of LibTUI, and `KeyBinding` moved there from LibComponents; `import CLIKit`
covers all of them. Replace `import LibStyle` with `import LibTUI`.

## Tests

`TestTerminal.run` takes a view, a scene, or an app type, and returns nothing: check the screen
instead of the model. `CommandInspection` is gone, since there are no commands to inspect; test
views by driving them on a `TestTerminal`.

## Errors

`ProgramError.interrupted` is now ``AppError/interrupted``. ``Exit`` is unchanged.
