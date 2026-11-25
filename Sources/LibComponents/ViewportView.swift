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
/// given, as styled ``Text`` or as strings that carry their own escape sequences, and lines wider
/// than the view are clipped rather than wrapped: wrap them first with ``Text/wrapped(toWidth:)``.
///
/// The viewport uses its keys whether or not it has focus, after the focused view has had a chance
/// at them. Disable bindings in `keys` to leave keys to other views.
///
/// For a log that keeps growing, append to the lines and start the position at
/// ``ViewportPosition/bottom``, so it follows new lines until it's scrolled up. To cap the log,
/// remove its oldest lines and tell the position with ``ViewportPosition/linesRemoved(_:)``.
public struct Viewport: View {
    let lines: Lines
    @Binding var position: ViewportPosition
    let keys: ViewportKeys
    let wheelLines: Int

    /// - Parameters:
    ///   - lines: The lines to show, drawn as written.
    ///   - position: Where the viewport is scrolled to.
    ///   - keys: The keys it scrolls with.
    ///   - wheelLines: How far one turn of the mouse wheel scrolls.
    public init(_ lines: [String], position: Binding<ViewportPosition>, keys: ViewportKeys = ViewportKeys(), wheelLines: Int = 3) {
        self.lines = .strings(lines)
        _position = position
        self.keys = keys
        self.wheelLines = wheelLines
    }

    /// A viewport onto lines of styled text, each one line high.
    ///
    /// - Parameters:
    ///   - lines: The lines to show. Wrap text to the viewport's width first with
    ///     ``Text/wrapped(toWidth:)``.
    ///   - position: Where the viewport is scrolled to.
    ///   - keys: The keys it scrolls with.
    ///   - wheelLines: How far one turn of the mouse wheel scrolls.
    public init(_ lines: [Text], position: Binding<ViewportPosition>, keys: ViewportKeys = ViewportKeys(), wheelLines: Int = 3) {
        self.lines = .texts(lines)
        _position = position
        self.keys = keys
        self.wheelLines = wheelLines
    }

    /// The lines as given; only those on screen are turned into strings.
    @MainActor
    enum Lines {
        case strings([String])
        case texts([Text])

        var count: Int {
            switch self {
            case .strings(let lines): lines.count
            case .texts(let lines): lines.count
            }
        }

        func joined(_ range: Range<Int>) -> String {
            switch self {
            case .strings(let lines): lines[range].joined(separator: "\n")
            case .texts(let lines): lines[range].map(\.styledString).joined(separator: "\n")
            }
        }
    }

    public var body: some View {
        GeometryReader { size in
            let height = max(0, size.height)
            let lineCount = lines.count
            let first = position.firstLine(lineCount: lineCount, height: height)
            Group {
                if height > 0 {
                    lines.joined(first..<min(lineCount, first + height))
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
