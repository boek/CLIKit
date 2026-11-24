internal import LibStyle
public import LibTerminal

/// A window onto text that's taller than the space for it, scrolled with arrow, page, and vim-style keys.
///
/// The viewport holds the content and the scroll position. Its size comes from your layout, passed
/// in when handling keys and when drawing, so the scroll position always fits what's on screen.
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
    /// The requested first visible line. Drawing clamps it to what the height allows, so changing
    /// the content or the height never scrolls past the end.
    public private(set) var offset = 0
    public var keys = Keys()

    public init(_ content: String = "") {
        self.content = content
        lines = TextBlock.lines(content)
    }

    /// The first line shown at `height`.
    public func firstVisibleLine(height: Int) -> Int {
        min(max(0, offset), maximumOffset(height: height))
    }

    public func isAtTop(height: Int) -> Bool { firstVisibleLine(height: height) == 0 }
    public func isAtBottom(height: Int) -> Bool { firstVisibleLine(height: height) >= maximumOffset(height: height) }

    /// How far through the content the view is at `height`, from 0 at the top to 1 at the bottom.
    public func scrollFraction(height: Int) -> Double {
        let maximum = maximumOffset(height: height)
        return maximum == 0 ? 1 : Double(firstVisibleLine(height: height)) / Double(maximum)
    }

    public mutating func scroll(by lines: Int, height: Int) {
        offset = min(max(0, firstVisibleLine(height: height) + lines), maximumOffset(height: height))
    }

    public mutating func scrollToTop() { offset = 0 }
    public mutating func scrollToBottom() { offset = .max }

    /// Applies a key press for a viewport drawn at `height`, returning false if it isn't a scroll key.
    public mutating func handle(_ key: Key, height: Int) -> Bool {
        let page = max(1, height)
        switch key {
        case keys.up: scroll(by: -1, height: height)
        case keys.down: scroll(by: 1, height: height)
        case keys.pageUp: scroll(by: -page, height: height)
        case keys.pageDown: scroll(by: page, height: height)
        case keys.halfPageUp: scroll(by: -max(1, page / 2), height: height)
        case keys.halfPageDown: scroll(by: max(1, page / 2), height: height)
        case keys.top: scrollToTop()
        case keys.bottom: scrollToBottom()
        default: return false
        }
        return true
    }

    /// Exactly `height` lines. Lines longer than `width` are clipped; nil leaves them as they are.
    public func view(height: Int, width: Int? = nil) -> String {
        let visible = lines.dropFirst(firstVisibleLine(height: height)).prefix(max(0, height))
        var shown = visible.map { line in width.map { TextBlock.truncate(line, toWidth: $0, ellipsis: "") } ?? line }
        shown += Array(repeating: "", count: max(0, height - shown.count))
        return shown.joined(separator: "\n")
    }

    private func maximumOffset(height: Int) -> Int {
        max(0, lines.count - max(0, height))
    }
}
