public import LibTerminal
public import LibTUI

/// Where a ``Viewport`` is scrolled to. Keep it in `@State` and pass a binding to the viewport; the
/// viewport scrolls it with keys and the mouse wheel, and it can be scrolled from code:
///
///     @State private var position = ViewportPosition()
///
///     Viewport(lines, position: $position)
///     Text("\(Int(position.scrollFraction * 100))%")
///
/// The position always fits the content and the viewport's height: growing the window shows more
/// above rather than leaving space below, and shrinking content never scrolls past the end. A
/// position at the bottom stays there as lines are added, so a log follows its newest lines; start
/// one at ``bottom``.
public struct ViewportPosition: Hashable, Sendable {
    /// The requested first line, or `.max` to stay at the bottom. Reads clamp it to the content.
    private var offset: Int

    /// The lines the viewport showed in the last frame drawn. The viewport keeps it up to date from
    /// its layout; it's 0 until the viewport is drawn.
    public internal(set) var visibleLines = 0
    /// The lines of content in the last frame drawn, kept up to date by the viewport.
    public internal(set) var lineCount = 0

    /// A position showing `firstLine` at the top, as far as the content allows.
    public init(firstLine: Int = 0) {
        offset = max(0, firstLine)
    }

    /// A position at the top of the content.
    public static var top: ViewportPosition { ViewportPosition() }

    /// A position that stays at the bottom of the content as lines are added, until it's scrolled up.
    public static var bottom: ViewportPosition {
        var position = ViewportPosition()
        position.offset = .max
        return position
    }

    /// The first line shown.
    public var firstVisibleLine: Int { firstLine(lineCount: lineCount, height: visibleLines) }

    public var isAtTop: Bool { firstVisibleLine == 0 }
    public var isAtBottom: Bool { firstVisibleLine >= maximumOffset }

    /// How far through the content the viewport is, from 0 at the top to 1 at the bottom.
    public var scrollFraction: Double {
        maximumOffset == 0 ? 1 : Double(firstVisibleLine) / Double(maximumOffset)
    }

    /// Scrolls by `lines`, down for positive values, from what's on screen. Reaching the bottom
    /// keeps the viewport there as lines are added.
    public mutating func scroll(by lines: Int) {
        let target = firstVisibleLine + lines
        offset = target >= maximumOffset ? .max : max(0, target)
    }

    public mutating func scrollToTop() { offset = 0 }
    public mutating func scrollToBottom() { offset = .max }

    /// Keeps a viewport that's scrolled up on the same lines after `count` lines are removed from
    /// the start of its content, as when capping a log. One at the bottom stays at the bottom.
    public mutating func linesRemoved(_ count: Int) {
        guard offset != .max else { return }
        offset = max(0, offset - count)
        lineCount = max(0, lineCount - count)
    }

    /// Applies a key press, returning false if it isn't one of `keys`. Page keys move by
    /// ``visibleLines``.
    public mutating func handle(_ key: Key, keys: ViewportKeys = ViewportKeys()) -> Bool {
        let page = max(1, visibleLines)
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

    /// The first line shown for `lineCount` lines in a viewport `height` lines tall.
    func firstLine(lineCount: Int, height: Int) -> Int {
        min(max(0, offset), max(0, lineCount - max(0, height)))
    }

    /// This position as laid out: `lineCount` lines in a viewport `height` lines tall.
    package func measured(lineCount: Int, height: Int) -> ViewportPosition {
        var position = self
        position.lineCount = lineCount
        position.visibleLines = max(0, height)
        return position
    }

    private var maximumOffset: Int {
        max(0, lineCount - visibleLines)
    }
}

/// The keys a ``Viewport`` scrolls with. Replace or disable bindings to change them.
public struct ViewportKeys: Hashable, Sendable {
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
