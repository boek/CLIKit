# State and Data Flow

Where an app's data lives, how views share it, and when the screen redraws.

## Overview

CLIKit follows SwiftUI's model. Views are values the runtime builds again for every frame. Data
that has to outlive a frame lives in state the runtime keeps for the view, in an observable object,
or in the environment.

## State belongs to a place on screen

`@State` gives a view storage that the runtime keeps between frames. The storage belongs to the
view's position in the tree: the stack it's in, which branch of an `if` it's on, and its element in
a `ForEach`. While the view stays there, its state stays. When it leaves, as when an `if` stops
showing it, the state is dropped, and a view that comes back starts fresh. `.id(_:)` gives a view an
explicit identity, so changing the id resets its state on purpose.

Mark state `private` and change it from the view's body, its handlers, and its tasks. Setting
state draws another frame. Frames are limited to ``SceneConfiguration/framesPerSecond``, so many
changes in a row cost one redraw.

## Bindings share state with children

A child that needs to change its parent's state takes a `@Binding`, and the parent passes `$name`:

```swift
struct SearchView: View {
    @State private var query = ""
    var body: some View {
        TextField("Search", text: $query)
    }
}
```

Components in LibComponents work this way: `TextField` edits a `Binding<String>`, `List` moves a
`Binding<Int>` selection, and `Viewport` scrolls a `Binding<ViewportState>`.

## Observable objects hold shared models

For a model several views read, use an `@Observable` class. Put it in the environment with
`.environment(model)` and read it with `@Environment(Model.self)`, or pass it down directly:

```swift
@Observable final class Library {
    var albums: [Album] = []
}

Window { LibraryView().environment(library) }

struct AlbumCount: View {
    @Environment(Library.self) private var library
    var body: some View { Text("\(library.albums.count) albums") }
}
```

The runtime tracks which observable properties a frame read and redraws when any of them change,
wherever the change came from.

## The environment carries values and actions

`@Environment(\.key)` reads values set by the views around this one with
`.environment(\.key, value)`, or by the runtime. The runtime provides:

| Key | What it is |
|---|---|
| `quit` | Ends the app. |
| `exit` | Ends the app with a status and message. |
| `interrupt` | Ends the app as Ctrl-C does. |
| `terminal` | Prints above the view, sets the title, asks the terminal questions, and more. |
| `windowSize` | The terminal's size, which redraws views when it changes. |
| `isWindowFocused` | Whether the terminal window has focus, with ``SceneConfiguration/reportsFocus`` on. |
| `isFocused` | Whether the nearest focusable view has focus. |

Define your own with an `EnvironmentKey` and an `EnvironmentValues` property, as in SwiftUI.

## Side effects belong in tasks and handlers

Building views has to be free of side effects: the runtime builds them for every frame, and more
than once when layout asks how big a view wants to be. Start work in `task`, which runs once the view
appears and is cancelled when it goes away, or in an event handler. Use `onChange(of:)` to react to a
value changing, such as adjusting a scroll position when the window resizes:

```swift
Viewport($viewport)
    .onChange(of: windowSize.rows, initial: true) { viewport.height = windowSize.rows - 4 }
```

There's no setup step between parsing arguments and drawing: an app that has to read a file first
draws once without it, reads it in a task, and ends with ``ExitAction`` if it can't.
