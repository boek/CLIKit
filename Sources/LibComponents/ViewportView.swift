import LibTerminal
public import LibTUI

/// A window onto lines of text taller than the space for it, scrolled with arrow, page, and
/// vim-style keys and the mouse wheel:
///
///     @State private var lines: [String] = []
///     @State private var position = ViewportPosition()
///
///     Viewport(lines, position: $position)
///
/// Like SwiftUI's `ScrollView`, it takes all the space it's offered, and shows as many lines as
/// fit. Inline, where no height is offered, give it one with `frame(height:)`. Lines are drawn as
/// written, so they can carry their own styles, and lines wider than the view are clipped rather
/// than wrapped.
///
/// The viewport uses its keys whether or not it has focus, after the focused view has had a chance
/// at them. Disable bindings in `keys` to leave keys to other views.
///
/// For a log that keeps growing, append to the lines and start the position at
/// ``ViewportPosition/bottom``, so it follows new lines until it's scrolled up. To cap the log,
/// remove its oldest lines and tell the position with ``ViewportPosition/linesRemoved(_:)``.
public struct Viewport: View {
    let lines: [String]
    @Binding var position: ViewportPosition
    let keys: ViewportKeys
    let wheelLines: Int

    /// - Parameters:
    ///   - lines: The lines to show, drawn as written.
    ///   - position: Where the viewport is scrolled to.
    ///   - keys: The keys it scrolls with.
    ///   - wheelLines: How far one turn of the mouse wheel scrolls.
    public init(_ lines: [String], position: Binding<ViewportPosition>, keys: ViewportKeys = ViewportKeys(), wheelLines: Int = 3) {
        self.lines = lines
        _position = position
        self.keys = keys
        self.wheelLines = wheelLines
    }

    public var body: some View {
        GeometryReader { size in
            let height = max(0, size.height)
            let lineCount = lines.count
            let first = position.firstLine(lineCount: lineCount, height: height)
            Group {
                if height > 0 {
                    lines[first..<min(lineCount, first + height)].joined(separator: "\n")
                }
            }
            // Tells the position what's on screen, for its scroll fraction and page size.
            .onChange(of: Layout(lineCount: lineCount, height: height), initial: true) {
                let measured = position.measured(lineCount: lineCount, height: height)
                if measured != position { position = measured }
            }
            .onKeyPress { key in
                var scrolled = position.measured(lineCount: lineCount, height: height)
                guard scrolled.handle(key, keys: keys) else { return .ignored }
                position = scrolled
                return .handled
            }
            .onMouse { event in
                var scrolled = position.measured(lineCount: lineCount, height: height)
                switch event.button {
                case .wheelUp: scrolled.scroll(by: -wheelLines)
                case .wheelDown: scrolled.scroll(by: wheelLines)
                default: return
                }
                position = scrolled
            }
        }
    }

    private struct Layout: Hashable {
        var lineCount: Int
        var height: Int
    }
}
