# ``LibTUI``

Describe terminal interfaces declaratively, the way you would in SwiftUI.

## Overview

Build a view from smaller views with stacks, text, spacers, and modifiers:

```swift
struct NowPlaying: View {
    let album: Album
    let isPlaying: Bool

    var body: some View {
        VStack(alignment: .leading) {
            Text(album.title).bold()
            Text(album.artist).faint()
            Spacer()
            HStack {
                Text(isPlaying ? "▶ Playing" : "‖ Paused").foregroundColor(.ansi256(204))
                Spacer()
                Text("q quit").faint()
            }
        }
        .padding(.horizontal, 2)
        .border(.rounded)
    }
}
```

Return views from a LibCLI program's `view`, which is a ``ViewBuilder`` like a SwiftUI `body`, or
draw one to text yourself with ``View/render(width:height:)``.

### Layout

Views are measured in terminal cells and laid out the way SwiftUI lays them out. A parent proposes a
size; each child chooses its own size within it; the parent places the child.

- ``Text`` takes the width it needs and wraps when offered less. Offered too few lines, or limited
  with ``Text/lineLimit(_:)``, it ends with an ellipsis. It never shrinks below one line, so a
  stack that runs out of room overflows and is clipped rather than losing text.
- ``VStack`` and ``HStack`` share out their space. When there's room for every child's ideal size,
  children get it, and those that can grow share what's left. Short of room, the least flexible
  children are sized first. ``Spacer``s grow along their stack and keep only their minimum length
  when space is short.
- ``View/frame(width:height:alignment:)`` fixes a size; ``View/frame(minWidth:maxWidth:minHeight:maxHeight:alignment:)``
  sets limits, and `maxWidth: .max` fills whatever is offered.
- ``GeometryReader`` builds its content from the size it's offered, and takes all of it.
- ``WidthReader`` builds its content from the width it's offered, and takes only what the content needs.
- ``ZStack`` and ``View/overlay(alignment:content:)`` draw views on top of others. Each layer covers
  every cell in its frame, and styles on either side of it carry on. An overlay never changes the
  layout of the view beneath it.

A view chooses its own size within the space it's offered, so a short view in a tall window leaves
the rest empty. To fill the window, use a flexible frame or a ``Spacer``.

### Strings

A `String` is a view of its lines exactly as written: it doesn't wrap, and it's clipped if offered
less space. Strings let existing code join a layout, including text that already contains escape
sequences, such as LibComponents views, LibStyle output, or images drawn with characters.

### Mouse regions

Tag a view with ``View/mouseRegion(_:)`` and LibCLI tells you when the mouse is over it: mouse events
carry the tags under the pointer in the frame last drawn, innermost first. Layers hide the regions
beneath them, so a click on a popup never reaches the view underneath.

### Styling

Modifiers such as ``View/bold(_:)``, ``View/foregroundColor(_:)``, and ``View/background(_:)``
style everything inside a view; ``Text`` has its own versions that style just that text, and
``Text/+(_:_:)`` joins differently styled text. Styles nest: inner styles take precedence, and the
outer style resumes after them. For anything else LibStyle can do, use ``View/style(_:)``.

## Topics

### Views

- ``View``
- ``ViewBuilder``
- ``Text``
- ``Spacer``
- ``Divider``
- ``EmptyView``

### Arranging views

- ``VStack``
- ``HStack``
- ``ZStack``
- ``ForEach``
- ``Group``
- ``GeometryReader``
- ``WidthReader``
- ``AnyView``

### Sizes and positions

- ``CellSize``
- ``Alignment``
- ``Edge``

### Builder results

- ``TupleView``
- ``ConditionalContent``
- ``ViewArray``
