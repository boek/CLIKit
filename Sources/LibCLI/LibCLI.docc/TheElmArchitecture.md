# The Elm Architecture

How programs are structured, and the conventions that keep them declarative.

## Overview

Every program has the same loop:

1. ``Program/initialize()`` returns the starting model and, optionally, a command to run at launch.
2. Messages arrive from subscriptions and from finished commands.
3. ``Program/update(_:_:)`` applies each message to the model and returns any command to run next.
4. ``Program/view(_:)`` draws the model, and the renderer updates the screen.

`update` and `view` never perform side effects themselves. Anything that touches the outside world
is a ``Command`` returned from `update`, and anything that produces messages over time is a
``Subscription``. That keeps the program a plain description of how state changes, which you can
test by calling `update` with messages and checking the model.

## Commands

A command is work for the runtime to do after an update. Most produce one message:

```swift
case .search(let term):
    model.isSearching = true
    return Command(catching: { .results(try await catalog.search(term)) },
                   failure: { .failed($0.localizedDescription) })
```

``Command/init(catching:failure:fileID:line:)`` turns a thrown error into a message; work that can't
fail uses ``Command/init(_:fileID:line:)``.

Combine commands with ``Command/batch(_:)-(Command?...)`` to run them concurrently or
``Command/sequence(_:)-(Command?...)`` to run them one after another. Use
``Command/tick(_:fileID:line:_:)`` for timers, ``Command/query(_:timeout:_:)`` to ask the terminal a question,
and controls like ``Command/quit`` to manage the program itself. Commands still running when the
program exits are cancelled.

Keep dependencies such as a network client on the program value, not in the model, and capture them
in the command's closure. The program is configuration; the model is state.

## Subscriptions

Subscriptions deliver input for the whole life of the program: ``Subscription/keys(_:)``,
``Subscription/paste(_:)``, ``Subscription/mouse(_:)``, ``Subscription/focus(_:)``,
``Subscription/windowSize(_:)``, timers with ``Subscription/every(_:_:)``, each element of an
`AsyncSequence` with ``Subscription/stream(_:_:)``, or any asynchronous source with
``Subscription/init(_:)``.

## Sizes from the window

Widths come from layout: views are offered the window's width and fit themselves to it, so most
programs never handle a size. Heights are different when they change how input is handled, such as
how far a page key moves a list or which row a mouse click landed on. Components that scroll store
their ``height``, and the program sets it from ``Subscription/windowSize(_:)``:

```swift
var subscriptions: [Subscription<Message>] { [.keys(Message.key), .windowSize(Message.resized)] }

func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
    switch message {
    case .resized(let size):
        model.items.height = size.rows - 3  // a title line, a divider, and help
    case .key(let key):
        if model.items.handle(key) { return nil }
    }
    return nil
}

// In view:
model.items.view { item, isSelected in … }
```

Because keys and drawing read the same stored height, paging, scrolling, and hit-testing always
match what's drawn. The starting size is delivered before the first frame, so the first frame is
already sized to the window.

## Tracing

Set ``ProgramOptions/trace`` to see what a program does: each message before `update`, each command
as it starts, how long each frame took, and subscriptions that failed, as ``TraceEvent``s. Events
reach the hook in order on a task of their own, so logging never slows the program down, and
nothing is described when there's no hook.

```swift
ProgramOptions(trace: { event in Log.write("\(event)") })
```

## Rendering

Views are LibTUI views, laid out SwiftUI-style in the window's width (and height, in the alternate
screen), or plain strings drawn exactly as written. The renderer:

- Rewrites only lines that changed since the last frame, inline below the prompt or in the alternate
  screen (``ProgramOptions/altScreen``).
- Clips lines to the window width and keeps the bottom of views taller than the window.
- Converts colors to what the terminal supports (``ProgramOptions/colorProfile``), so views can always
  use 24-bit colors.
- Limits redraws to ``ProgramOptions/framesPerSecond``, always drawing the final frame.

Use ``Command/println(_:)`` to print lines above an inline view, such as a log of finished work.
