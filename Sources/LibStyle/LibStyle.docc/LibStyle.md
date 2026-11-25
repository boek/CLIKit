# ``LibStyle``

Color text, and measure text that contains escape sequences.

## Overview

LibStyle is what LibTUI draws with. A ``Style`` holds colors and attributes, and can be called
like a function to style text:

```swift
let title = Style().bold().foregroundColor(.ansi256(204))
title("In Rainbows")
```

Styles only color text. Size, padding, borders, and alignment belong to views, through LibTUI's
`padding`, `frame`, and `border` modifiers, so there's one way to lay things out. A `Style` value is
useful where a component takes one, such as LibComponents' `Help` and `TextFieldStyle`, and with
LibTUI's `style(_:)` modifiers on views and `Text`.

``TextBlock`` measures and reshapes text, accounting for escape sequences and wide characters.
``Border`` and ``EdgeInsets`` describe borders and padding for LibTUI's modifiers.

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

## Topics

### Styling

- ``Style``

### Shapes

- ``Border``
- ``EdgeInsets``
- ``HorizontalAlignment``
- ``VerticalAlignment``

### Measuring

- ``TextBlock``
