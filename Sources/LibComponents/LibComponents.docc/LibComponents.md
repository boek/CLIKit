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
            List(matches, selection: $selection) { album, isSelected in
                Text(album.title).bold(isSelected)
            }
            .frame(height: 8)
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
  and clicks. It shows as many rows as fit, keeping the selection near the middle.
- ``Viewport`` shows lines you pass it and scrolls a `Binding<ViewportPosition>`.

Lists and viewports use their keys whether or not they have focus, after the focused view has had a
chance at them. A list below a filter field moves with the arrow keys the field leaves alone. Change
or disable their bindings, ``ListKeys`` and ``ViewportKeys``, to leave keys to other views.

Size comes from the layout: a text field scrolls to the width it's offered, and help drops entries
that don't fit. Lists and viewports take all the space they're offered, like SwiftUI's `List` and
`ScrollView`, and show as many rows or lines as fit, so in a full-screen stack they fill what the
views around them leave:

```swift
@State private var lines: [String] = []
@State private var position = ViewportPosition()

VStack(alignment: .leading) {
    Text("\(Int(position.scrollFraction * 100))%")
    Viewport(lines, position: $position)
    Help().view([ViewportKeys().down, ViewportKeys().up])
}
```

Inline, where no height is offered, give them one with `frame(height:)`. A viewport tells its
position how many lines it shows, so ``ViewportPosition/scrollFraction`` and page keys follow the
window's size; the position hears about a change a frame after it's drawn.

### Key bindings and help

A `KeyBinding`, from LibTUI, pairs keys with help text. `onKeyPress` takes bindings, and ``Help`` turns a list of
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

Disable a binding with `enabled(_:)` when its action isn't available; it stops matching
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

For a log that keeps growing, append to the lines and start the position at
``ViewportPosition/bottom``: a viewport at the bottom follows new lines, and one scrolled up stays
on the lines it shows. To cap the log, remove its oldest lines and call
``ViewportPosition/linesRemoved(_:)``:

```swift
log.append(line)
let excess = log.count - 1000
if excess > 0 {
    log.removeFirst(excess)
    position.linesRemoved(excess)
}
```

### Building your own

``ListState`` is the selection and scrolling logic behind ``List``, for a list of your own or for
finding the item on a row when a list doesn't get mouse regions, as inline.

## Topics

### Components

- ``TextField``
- ``List``
- ``Viewport``

### State

- ``ViewportPosition``
- ``ViewportKeys``
- ``ListState``
- ``ListKeys``
- ``TextFieldStyle``

### Keys and help

- ``Keymap``
- ``Help``
