# ``LibComponents``

Reusable views for interactive terminal apps.

## Overview

Components are views that edit state you own through bindings, like SwiftUI's controls:

```swift
struct SearchView: View {
    let albums: [Album]
    @State private var query = ""
    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading) {
            TextField("Search", text: $query, prompt: "› ")
                .frame(width: 30, alignment: .leading)
            List(matches, selection: $selection, height: 8) { album, isSelected in
                Text(album.title).bold(isSelected)
            }
            .border(.rounded)
            Help().view([Keys.play, Keys.quit])
        }
        .onChange(of: query) { selection = 0 }
    }
}
```

- ``TextField`` edits a `Binding<String>`. It's focusable, and only types while it has focus, so
  several fields on a screen take turns with Tab.
- ``List`` moves a `Binding<Int>` selection with arrow, page, and vim-style keys, the mouse wheel,
  and clicks. It shows `height` rows, keeping the selection near the middle.
- ``Viewport`` scrolls a ``ViewportState``, which holds the text and scroll position.

Lists and viewports use their keys whether or not they have focus, after the focused view has had a
chance at them. A list below a filter field moves with the arrow keys the field leaves alone. Change
or disable their bindings, ``ListKeys`` and ``ViewportState/Keys``, to leave keys to other views.

Width comes from the layout: a text field scrolls to the width it's offered, a viewport clips its
lines, and help drops entries that don't fit. Height decides which lines a viewport shows and how far
page keys move, so ``ViewportState`` stores it. Set it when the window resizes:

```swift
@State private var viewport = ViewportState()
@Environment(\.windowSize) private var windowSize

Viewport($viewport)
    .onChange(of: windowSize.rows, initial: true) { viewport.height = windowSize.rows - 4 }
```

### Key bindings and help

A ``KeyBinding`` pairs keys with help text. `onKeyPress` takes bindings, and ``Help`` turns a list of
them into a hint bar that fits the window, so the keys a screen handles and the keys it advertises
come from the same place:

```swift
enum Keys {
    static let play = KeyBinding(.enter, help: "↵", "play")
    static let quit = KeyBinding(.character("q"), help: "q", "quit")
}

content
    .onKeyPress(Keys.play) { play(selection) }
    .onKeyPress(Keys.quit) { quit() }

Help().view([Keys.play, ListKeys().up, ListKeys().down], pinned: [Keys.quit])
// ↵ play   ↑/k up   ↓/j down   q quit
```

Disable a binding with ``KeyBinding/enabled(_:)`` when its action isn't available; it stops matching
and disappears from help.

A ``Keymap`` keeps a screen's bindings and the actions they perform in one table, so key handling and
help both read it. Entries whose action isn't available are skipped when handling keys and hidden
from help:

```swift
let keymap = Keymap<Action>([(Keys.select, nil), (Keys.play, .play)], pinned: [(Keys.quit, .quit)])
keymap.action(for: key, where: isAvailable)
Help().view(keymap, where: isAvailable)
```

### Logs

For a log that keeps growing, ``ViewportState/append(_:)`` adds lines without re-splitting the
rest, and ``ViewportState/maximumLines`` drops the oldest. A viewport scrolled to the bottom follows
new lines.

### Building your own

``ListState`` is the selection and scrolling logic behind ``List``, for a list of your own or for
finding the item on a row when a list doesn't get mouse regions, as inline.

## Topics

### Components

- ``TextField``
- ``List``
- ``Viewport``

### State

- ``ViewportState``
- ``ListState``
- ``ListKeys``
- ``TextFieldStyle``

### Keys and help

- ``KeyBinding``
- ``Keymap``
- ``Help``
