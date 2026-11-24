# Handling Input

Keys, pastes, the mouse, focus, and asking the terminal questions.

## Keys

When the terminal is interactive, the runtime reads input in raw mode, so every key arrives as a
``Key`` through ``Subscription/keys(_:)``, including Ctrl-C as `.ctrl("c")`. A program without a key
subscription is interrupted by Ctrl-C so it can't trap the user.

Match keys directly, or describe them once with `KeyBinding` from LibComponents, which also
provides the help text for a key hint bar:

```swift
enum Keys {
    static let quit = KeyBinding(.character("q"), .ctrl("c"), help: "q", "quit")
}

switch key {
case Keys.quit: return .quit
default: break
}
```

## Pastes

With ``ProgramOptions/bracketedPaste`` on, which is the default, a paste arrives whole through
``Subscription/paste(_:)`` instead of as a key press per character. That keeps a pasted newline from
submitting a form, and lets you insert the text in one step. Programs without a paste subscription
receive pastes as key presses, as if they'd been typed.

## The mouse

Set ``ProgramOptions/mouse`` to ``MouseTracking/clicks``, ``MouseTracking/drags``, or
``MouseTracking/allMotion`` to receive `MouseEvent`s through ``Subscription/mouse(_:)``, and change it
while running with ``Command/setMouseTracking(_:)``. Rows and columns count from 0 at the top left.

To find what was clicked, tag views with `mouseRegion(_:)`. In the alternate screen, the runtime
fills in each event's `regions` with the tags under the pointer in the frame last drawn, innermost
first, so clicks always match the screen:

```swift
Text(" Results ").mouseRegion(Tab.results)
...
case .mouse(let event) where event.action == .press:
    if let tab = event.region(Tab.self) { model.tab = tab }
    if let index = model.results.index(at: event) { model.results.selection = index }
```

LibComponents' `List` and `Viewport` tag their own rows. A view drawn on top, such as an `overlay`,
hides the regions beneath it. Inline, the runtime can't tell which screen row the view starts on,
so events have no regions; work out positions from the layout instead.

While a program tracks the mouse, the terminal stops selecting text with it; most terminals still
select with Shift (or Option) held.

## Focus

With ``ProgramOptions/reportsFocus`` on, ``Subscription/focus(_:)`` delivers true when the terminal
window gains focus and false when it loses it, which is useful for pausing animations or refreshing
data when the user comes back.

## Asking the terminal

``Command/query(_:timeout:_:)`` asks the terminal a question and delivers a message made from its
answer, or from nil if it doesn't support the question:

```swift
.query(.kittyGraphics) { reply in
    .graphicsSupport(reply == .kittyGraphics(imageID: TerminalQuery.kittyQueryImageID, message: "OK"))
}
```

Terminals silently ignore queries they don't understand. To tell "unsupported" from "slow", the
runtime follows every query with a device attributes request, which nearly every terminal answers,
and in order. When that answer arrives first, the query resolves as nil right away instead of
waiting for the timeout. Queries still waiting when the program exits resolve as nil.

Prefer asking over guessing from environment variables: multiplexers like tmux and Zellij pass the
outer terminal's `TERM` through but don't support everything it does, and the terminal's own
answer reflects what will actually work.

All input modes the runtime turns on are turned off again when the program exits, including after an
error, so the shell gets ordinary input back.
