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
    return Command {
        do { return .results(try await catalog.search(term)) }
        catch { return .failed(error.localizedDescription) }
    }
```

Combine commands with ``Command/batch(_:)-(Command?...)`` to run them concurrently or
``Command/sequence(_:)-(Command?...)`` to run them one after another. Use
``Command/tick(_:_:)`` for timers, ``Command/query(_:timeout:_:)`` to ask the terminal a question,
and controls like ``Command/quit`` to manage the program itself. Commands still running when the
program exits are cancelled.

Keep dependencies such as a network client on the program value, not in the model, and capture them
in the command's closure. The program is configuration; the model is state.

## Subscriptions

Subscriptions deliver input for the whole life of the program: ``Subscription/keys(_:)``,
``Subscription/paste(_:)``, ``Subscription/mouse(_:)``, ``Subscription/focus(_:)``,
``Subscription/windowSize(_:)``, timers with ``Subscription/every(_:_:)``, or any asynchronous source
with ``Subscription/init(_:)``.

## Derive geometry instead of storing it

How big things are on screen depends on the window and the content, so it's derived rather than
stored. Write one function that computes the layout from the model, and call it from both `view`,
to draw, and `update`, to handle input that depends on size, such as paging a list or working out
which row a mouse click landed on:

```swift
struct ScreenLayout {
    let listHeight: Int
    let listTop: Int

    init(_ model: Model) {
        listTop = 2
        listHeight = max(0, model.size.rows - listTop - 1)
    }
}

// In update:
if model.items.handle(key, pageSize: ScreenLayout(model).listHeight) { return nil }

// In view:
model.items.view(height: ScreenLayout(model).listHeight) { item, isSelected in … }
```

Because both sides read the same function, paging, scrolling, and hit-testing always match what's
drawn, and there's no size to keep in sync after a resize. LibComponents follows the same rule:
components store only what the user changes, like a selection, and take heights as arguments.
Widths come from layout, since they don't affect how keys are handled.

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
