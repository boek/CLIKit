# ``LibStyle``

Style and lay out text for terminal views.

## Overview

A ``Style`` describes how to draw a block of text: colors and attributes, padding, size and
alignment, a border, and a margin. Styles are values; each modifier returns a changed copy, and a
style can be called like a function to render text.

```swift
let title = Style().bold().foregroundColor(.ansi256(204))
let card = Style().border(.rounded, color: .brightBlack).padding(horizontal: 1).width(30)

card(Layout.vertical(title("In Rainbows"), "Radiohead · 2007"))
```

```
╭──────────────────────────────╮
│ In Rainbows                  │
│ Radiohead · 2007             │
╰──────────────────────────────╯
```

``Layout`` joins rendered blocks side by side or above one another, and places a block in a box.
``TextBlock`` measures and reshapes text, accounting for escape sequences and wide characters.

### Self-contained lines

Every line a style renders starts its own styling and resets at its end. Lines can be drawn,
joined, clipped, and redrawn independently, which is what LibCLI's line-by-line renderer needs. When
wrapping breaks styled text, each new line resumes the styles that were active.

### Nesting

Styled text can contain other styled text. When the inner text turns an attribute off, the outer
style restores it, so a highlighted row stays highlighted around a colored word inside it:

```swift
Style().reverse().render("Now playing: " + Style().foregroundColor(.red).render("Nude"))
```

### Colors

Write colors at full fidelity: the 16 standard colors, the 256-color palette, or RGB and hex values.
LibCLI's renderer converts them to what the terminal can show, using its `ColorProfile`, so views
don't need to know whether the terminal supports 24-bit color, 256 colors, or none.

### Width

``Style/width(_:)`` and ``Style/height(_:)`` include padding but not the border or margin. Text
narrower than the width is aligned with ``Style/align(_:)``; wider text wraps, or is truncated with
``Style/overflow(_:)``. ``Style/maxWidth(_:)`` and ``Style/maxHeight(_:)`` clip the finished block,
border and all.

## Topics

### Styling

- ``Style``
- ``Border``
- ``HorizontalAlignment``
- ``VerticalAlignment``

### Layout

- ``Layout``
- ``TextBlock``
