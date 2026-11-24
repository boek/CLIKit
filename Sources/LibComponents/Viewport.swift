internal import LibStyle
public import LibTerminal
public import LibTUI

/// A window onto text that's taller than the space for it, scrolled with arrow, page, and vim-style keys.
///
/// Set ``height`` to the lines the viewport has on screen, for example when the window resizes:
///
///     case .resized(let size):
///         model.viewport.height = size.rows - 2
///     case .key(let key):
///         if model.viewport.handle(key) { return nil }
///
/// The scroll position always fits the content and height: growing the window shows more above
/// rather than leaving space below, and shrinking content never scrolls past the end.
public struct Viewport: Hashable, Sendable {
    public struct Keys: Hashable, Sendable {
        public var up = KeyBinding(.up, .character("k"), help: "↑/k", "up")
        public var down = KeyBinding(.down, .character("j"), help: "↓/j", "down")
        public var pageUp = KeyBinding(.pageUp, .character("b"), help: "b/pgup", "page up")
        public var pageDown = KeyBinding(.pageDown, .character("f"), .character(" "), help: "f/pgdn", "page down")
        public var halfPageUp = KeyBinding(.ctrl("u"), help: "ctrl+u", "½ page up")
        public var halfPageDown = KeyBinding(.ctrl("d"), help: "ctrl+d", "½ page down")
        public var top = KeyBinding(.home, .character("g"), help: "g/home", "top")
        public var bottom = KeyBinding(.end, .character("G"), help: "G/end", "bottom")

        public init() {}
    }

    public var content: String {
        didSet { lines = TextBlock.lines(content) }
    }

    public private(set) var lines: [String]
    /// The lines the viewport shows. Nil shows all the content.
    public var height: Int?
    /// The requested first line. Reads clamp it to what the height allows, so a viewport scrolled to
    /// the bottom stays there as the content or height changes.
    private var offset = 0
    public var keys = Keys()

    public init(_ content: String = "", height: Int? = nil) {
        self.content = content
        self.height = height
        lines = TextBlock.lines(content)
    }

    /// The first line shown.
    public var firstVisibleLine: Int {
        min(max(0, offset), maximumOffset)
    }

    public var isAtTop: Bool { firstVisibleLine == 0 }
    public var isAtBottom: Bool { firstVisibleLine >= maximumOffset }

    /// How far through the content the view is, from 0 at the top to 1 at the bottom.
    public var scrollFraction: Double {
        maximumOffset == 0 ? 1 : Double(firstVisibleLine) / Double(maximumOffset)
    }

    public mutating func scroll(by lines: Int) {
        offset = min(max(0, firstVisibleLine + lines), maximumOffset)
    }

    public mutating func scrollToTop() { offset = 0 }
    public mutating func scrollToBottom() { offset = .max }

    /// Applies a key press, returning false if it isn't a scroll key. Page keys move by ``height``.
    public mutating func handle(_ key: Key) -> Bool {
        let page = max(1, visibleHeight)
        switch key {
        case keys.up: scroll(by: -1)
        case keys.down: scroll(by: 1)
        case keys.pageUp: scroll(by: -page)
        case keys.pageDown: scroll(by: page)
        case keys.halfPageUp: scroll(by: -max(1, page / 2))
        case keys.halfPageDown: scroll(by: max(1, page / 2))
        case keys.top: scrollToTop()
        case keys.bottom: scrollToBottom()
        default: return false
        }
        return true
    }

    /// Exactly ``height`` lines, as written: lines wider than the view is offered are clipped, not wrapped.
    public func view() -> some View {
        var shown = Array(lines.dropFirst(firstVisibleLine).prefix(visibleHeight))
        shown += Array(repeating: "", count: max(0, visibleHeight - shown.count))
        return shown.joined(separator: "\n")
    }

    private var visibleHeight: Int { max(0, height ?? lines.count) }

    private var maximumOffset: Int {
        max(0, lines.count - visibleHeight)
    }
}
