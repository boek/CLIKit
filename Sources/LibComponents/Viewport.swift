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
///
/// For a log that keeps growing, ``append(_:)`` lines rather than setting ``content``, and cap it with
/// ``maximumLines``. A viewport scrolled to the bottom follows new lines; one scrolled up stays on
/// the lines it shows.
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

    /// The text shown, as lines joined with `"\n"`. Setting it replaces every line; to add lines,
    /// use ``append(_:)``, which doesn't re-split what's already there.
    public var content: String {
        get { lines.joined(separator: "\n") }
        set {
            lines = newValue.isEmpty ? [] : TextBlock.lines(newValue)
            trim()
        }
    }

    public private(set) var lines: [String]
    /// The most lines to keep: appending past it drops the oldest. Nil, the default, keeps every line.
    public var maximumLines: Int? {
        didSet { trim() }
    }
    /// The lines the viewport shows. Nil shows all the content.
    public var height: Int?
    /// The requested first line. Reads clamp it to what the height allows, so a viewport scrolled to
    /// the bottom stays there as the content or height changes.
    private var offset = 0
    public var keys = Keys()
    /// The identity the viewport's lines are tagged with. Unique to each new viewport unless you
    /// pass one.
    public var id: ComponentID

    public init(_ content: String = "", height: Int? = nil) {
        self.init(content, height: height, id: .unique())
    }

    /// A viewport whose lines are tagged with `id`, for one that's recreated but should keep
    /// claiming clicks the same way.
    public init(_ content: String = "", height: Int? = nil, id: some Hashable & Sendable) {
        self.init(content, height: height, id: ComponentID(id))
    }

    private init(_ content: String, height: Int?, id: ComponentID) {
        self.height = height
        self.id = id
        lines = content.isEmpty ? [] : TextBlock.lines(content)
    }

    /// Adds a line, or several if `line` contains line breaks, after the last. Costs time in
    /// proportion to the lines added, not the lines already there.
    public mutating func append(_ line: String) {
        append(contentsOf: [line])
    }

    /// Adds lines after the last. A viewport scrolled to the bottom stays there, showing the new
    /// lines.
    public mutating func append(contentsOf newLines: some Sequence<String>) {
        let follows = isAtBottom
        for line in newLines {
            lines += TextBlock.lines(line)
        }
        if follows { scrollToBottom() }
        trim()
    }

    /// The index in ``lines`` of the line under the pointer, in the frame last drawn, or nil.
    public func line(at event: MouseEvent) -> Int? {
        event.row(of: id).flatMap { lines.indices.contains($0) ? $0 : nil }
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

    /// Scrolls by `lines`, down for positive values. Reaching the bottom keeps the viewport there as
    /// lines are appended.
    public mutating func scroll(by lines: Int) {
        let target = firstVisibleLine + lines
        offset = target >= maximumOffset ? .max : max(0, target)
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

    /// Exactly ``height`` lines, as written: lines wider than the view is offered are clipped, not
    /// wrapped. Each line is a mouse region, for ``line(at:)``.
    public func view() -> some View {
        var shown = Array(lines.dropFirst(firstVisibleLine).prefix(visibleHeight))
        let count = shown.count
        shown += Array(repeating: "", count: max(0, visibleHeight - shown.count))
        return shown.joined(separator: "\n")
            .lineRegions(rowRegions(id, firstVisibleLine..<(firstVisibleLine + count)))
    }

    private var visibleHeight: Int { max(0, height ?? lines.count) }

    /// Drops the oldest lines past ``maximumLines``, keeping a viewport scrolled up on the same lines.
    private mutating func trim() {
        guard let maximumLines, lines.count > max(0, maximumLines) else { return }
        let dropped = lines.count - max(0, maximumLines)
        lines.removeFirst(dropped)
        if offset != .max { offset = max(0, offset - dropped) }
    }

    private var maximumOffset: Int {
        max(0, lines.count - visibleHeight)
    }
}
