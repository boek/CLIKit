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

Put views in a LibCLI app's `Window`, or draw one to text yourself with
``View/render(width:height:)``.

### State and events

Views keep data across frames as in SwiftUI. ``State`` is storage that belongs to the view's place
in the tree, ``Binding`` shares it with a child, ``Environment`` reads values passed down from the
views around this one, and ``FocusState`` tracks which view has focus. Changing any of them, or an
`@Observable` object a view read, draws a new frame.

Behavior attaches with modifiers: ``View/onKeyPress(_:action:)`` and ``View/onPaste(perform:)`` for
input, ``View/focusable(_:)`` and ``View/focused(_:)`` for focus, ``View/onTapGesture(perform:)``
and ``View/onMouse(_:perform:)`` for the mouse, and ``View/task(_:)``, ``View/onAppear(perform:)``,
``View/onDisappear(perform:)``, and ``View/onChange(of:initial:_:)-(Value,_,(Value,Value)->Void)``
for lifecycle. ``View/id(_:)`` gives a view an explicit identity.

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
sequences, such as text styled with a ``Style`` or images drawn with characters.

### Mouse regions

``View/onTapGesture(perform:)`` and ``View/onMouse(_:perform:)`` get the mouse events over their
view, found from the frame last drawn, innermost first. Tag a view with ``View/mouseRegion(_:)`` to
recognize it in a window-wide handler: mouse events carry the tags under the pointer. Layers hide
the views beneath them, so a click on a popup never reaches the view underneath.

### Styling

Modifiers such as ``View/bold(_:)``, ``View/foregroundColor(_:)``, and ``View/background(_:)``
style everything inside a view; ``Text`` has its own versions that style just that text, and
``Text/+(_:_:)`` joins differently styled text. Styles nest: inner styles take precedence, and the
outer style resumes after them.

A ``Style`` is a value holding colors and attributes, for components that take one and for
``View/style(_:)`` and ``Text/style(_:)``. Called like a function, it styles a string, for text drawn
as written:

```swift
let title = Style().bold().foregroundColor(.ansi256(204))
title("In Rainbows")
```

Every styled line starts its own styling and resets at its end, so lines can be drawn, joined,
clipped, and redrawn independently, and wrapped text resumes the styles active where it broke.
Styled text can contain other styled text: when the inner text turns an attribute off, the outer
style restores it.

Write colors at full fidelity: the 16 standard colors, the 256-color palette, or RGB and hex values.
LibCLI's renderer converts them to what the terminal can show, so views don't need to know whether
the terminal supports 24-bit color, 256 colors, or none.

To build lines of styled text yourself, such as a document for LibComponents' `Viewport`, join
``Text`` with `+` and lay it out with ``Text/wrapped(toWidth:)``, ``Text/truncated(toWidth:ellipsis:)``,
and ``Text/width``, which keep each part's style without writing escape sequences.

``TextBlock`` measures and reshapes strings, accounting for escape sequences and wide characters.

## Topics

### Views

- ``View``
- ``ViewBuilder``
- ``Text``
- ``Spacer``
- ``Divider``
- ``EmptyView``

### State and data flow

- ``State``
- ``Binding``
- ``Environment``
- ``EnvironmentValues``
- ``EnvironmentKey``
- ``FocusState``
- ``KeyPress``
- ``KeyBinding``
- ``MouseScope``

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
- ``HorizontalAlignment``
- ``VerticalAlignment``
- ``Edge``
- ``EdgeInsets``

### Styling

- ``Style``
- ``Border``
- ``TextBlock``

### Builder results

- ``TupleView``
- ``ConditionalContent``
- ``ViewArray``
