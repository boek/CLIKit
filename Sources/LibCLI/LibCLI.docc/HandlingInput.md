# Handling Input

Keys, focus, pastes, the mouse, and asking the terminal questions.

## Keys

When the terminal is interactive, the runtime reads input in raw mode, so every key arrives as a
``Key``, including Ctrl-C as `.ctrl("c")`. Views handle keys with `onKeyPress`:

```swift
.onKeyPress(.up) { selection -= 1 }
.onKeyPress(Keys.quit) { quit() }          // a KeyBinding
.onKeyPress { key in                         // every key; return .ignored for the rest
    guard let character = key.character else { return .ignored }
    typed.unicodeScalars.append(character)
    return .handled
}
```

A key goes first to the focused view and the views around it, innermost first, then to every other
handler, innermost first, until one returns `.handled`. Ctrl-C that no handler uses interrupts the
app, so it can't trap the user.

Describe keys once with `KeyBinding`, which also provides the help text for LibComponents' `Help`
bar, and `Keymap` to drive both handling and help from one table.

## Focus

`.focusable()` lets a view take focus. Handlers inside a focusable view only get keys while it has
focus, so two text fields don't both type. Tab and Shift-Tab move focus in the order views are
declared, and the first focusable view has focus when nothing else does. Inside, `isFocused` from the
environment says whether it's focused.

`@FocusState` reads and moves focus from code:

```swift
enum Field { case name, email }
@FocusState private var field: Field?

TextField("Name", text: $name).focused($field, equals: .name)
TextField("Email", text: $email).focused($field, equals: .email)
    .onKeyPress(.enter) { field = .name }
```

## Pastes

With bracketed paste on, which is the default, a paste arrives whole at `onPaste` instead of as a
key press per character. That keeps a pasted newline from submitting a form. Without a paste
handler, pastes arrive as key presses, as if they'd been typed.

## The mouse

Turn the mouse on for a scene with ``Scene/mouseTracking(_:)`` and ``MouseTracking/clicks``,
``MouseTracking/drags``, or ``MouseTracking/allMotion``, or while running with
``TerminalActions/setMouseTracking(_:)``. Then:

- `onTapGesture` runs when the view is clicked.
- `onMouse` gets every event over the view.
- `onMouse(.window)` gets every event anywhere, with rows and columns counted from 0 at the top
  left of the terminal.

Views find out what's under the pointer from where they were drawn in the last frame, innermost
first, and a view drawn on top, such as an `overlay`, hides the views beneath it. That works in the
full screen presentation. Inline, the runtime can't tell which screen row the view starts on, so
only `.window` handlers get events; work out positions from the layout.

While an app tracks the mouse, the terminal stops selecting text with it; most terminals still
select with Shift (or Option) held.

## Window focus

With ``Scene/reportsFocus(_:)``, the environment's `isWindowFocused` says whether the terminal
window has focus, which is useful for pausing animations or refreshing data when the user comes back.

## Asking the terminal

``TerminalActions/query(_:timeout:)`` asks the terminal a question and returns its answer, or nil if
it doesn't support the question:

```swift
@Environment(\.terminal) private var terminal
...
.task {
    let reply = await terminal.query(.kittyGraphics)
    supportsImages = reply == .kittyGraphics(imageID: TerminalQuery.kittyQueryImageID, message: "OK")
}
```

Terminals silently ignore queries they don't understand. To tell "unsupported" from "slow", the
runtime follows every query with a device attributes request, which nearly every terminal answers,
and in order. When that answer arrives first, the query resolves as nil right away instead of
waiting for the timeout. Queries still waiting when the app exits resolve as nil.

Prefer asking over guessing from environment variables: multiplexers like tmux and Zellij pass the
outer terminal's `TERM` through but don't support everything it does, and the terminal's own
answer reflects what will actually work.

All input modes the runtime turns on are turned off again when the app exits, including after an
error, so the shell gets ordinary input back.

## Handing the terminal to another program

``TerminalActions/runInForeground(_:arguments:environment:currentDirectory:)`` suspends the app,
runs a program that uses the terminal itself, such as an editor, and takes the terminal back when
the program exits:

```swift
@Environment(\.terminal) private var terminal
...
.onKeyPress(Keys.edit) {
    Task {
        let status = try await terminal.runInForeground("hx", arguments: [path])
        reload()
    }
}
```

While the program runs, the app reads no input, draws nothing, and is back in the terminal's usual
mode, as when it exits. Ctrl-C goes to the program. Afterwards the app reads the window's size again
and draws in full; its views, state, focus, and tasks carry on as they were.

``TerminalActions/suspend(isolation:_:)`` does the suspending for any work, such as running several
programs in a row. Start programs that read the terminal with `ForegroundProcess`: Foundation's
`Process` runs its child in a background process group, which the terminal stops as soon as it
reads.

Ctrl-Z arrives as a key in raw mode. To support job control, have it call
``TerminalActions/suspendToShell()``, which stops the app until the shell continues it with `fg`:

```swift
.onKeyPress(.ctrl("z")) { Task { try await terminal.suspendToShell() } }
```

In tests, `TestTerminal` counts `suspensions` and `processStops`, and `writeToScreen(_:)` stands in
for what another program draws.
