# ``LibComponents``

Reusable pieces of interactive terminal programs.

## Overview

Components are values you keep in your program's model. Forward key presses to a component first;
it returns false for keys it doesn't use, so you handle the rest:

```swift
case .key(let key):
    if model.search.handle(key) { return nil }
    switch key {
    case Keys.submit: return search(model.search.text)
    case Keys.quit: return .quit
    default: return nil
    }
```

Components store only what the user changes: the text and cursor in a ``TextInput``, the selection
in a ``List``, the scroll position in a ``Viewport``. Each draws itself with a `view` method that
returns a LibTUI view, so it sits in stacks and takes modifiers like any other:

```swift
VStack(alignment: .leading) {
    model.search.view()
        .frame(width: 30, alignment: .leading)
    model.albums.view(height: height) { album, isSelected in
        Text(album.title).bold(isSelected)
    }
    .border(.rounded)
    Help().view([Keys.play, Keys.quit])
}
```

Width comes from the layout: a text field scrolls to the width it's offered, a viewport clips its
lines, and help drops entries that don't fit. Height decides which rows a list or viewport shows and
how far page keys move, so it's passed in both when handling keys and when drawing, from the same
place, so it can't fall out of step with the screen:

```swift
let height = ScreenLayout(model).listHeight
if model.albums.handle(key, pageSize: height) { return nil }
```

### Key bindings and help

A ``KeyBinding`` pairs keys with help text. Bindings match keys in `switch` statements, and
``Help`` turns a list of them into a hint bar that fits the window, so the keys a screen handles and
the keys it advertises come from the same place:

```swift
enum Keys {
    static let play = KeyBinding(.enter, help: "↵", "play")
    static let quit = KeyBinding(.character("q"), help: "q", "quit")
}

Help().view([Keys.play, model.albums.keys.up, model.albums.keys.down], pinned: [Keys.quit])
// ↵ play   ↑/k up   ↓/j down   q quit
```

Disable a binding with ``KeyBinding/enabled(_:)`` when its action isn't available; it stops matching
and disappears from help. Components expose their own bindings, such as ``List/keys``, which you can
change or disable.

## Topics

### Components

- ``TextInput``
- ``List``
- ``Viewport``

### Keys and help

- ``KeyBinding``
- ``Help``
