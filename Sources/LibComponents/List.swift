public import LibTerminal
public import LibTUI

/// The selection and scrolling behind a ``List``: which item is selected, which rows show, and how
/// keys move the selection. Use it to build a list of your own, or to find the item on a row when
/// the list doesn't get mouse regions, as inline:
///
///     let state = ListState(matches, height: 6, selection: selection)
///     if state.visibleRange.indices.contains(row) { selection = state.visibleRange.lowerBound + row }
public struct ListState<Item> {
    public var items: [Item] {
        didSet { selection = clamped(selection) }
    }

    /// The selected index. It's kept within the items, and is 0 when there are none.
    public var selection: Int {
        didSet { selection = clamped(selection) }
    }

    /// The rows the list shows, one per item. Nil shows every item.
    public var height: Int?

    public var keys = ListKeys()

    public init(_ items: [Item] = [], height: Int? = nil, selection: Int = 0) {
        self.items = items
        self.height = height
        self.selection = 0
        self.selection = clamped(selection)
    }

    public var selectedItem: Item? {
        items.indices.contains(selection) ? items[selection] : nil
    }

    public var isEmpty: Bool { items.isEmpty }

    /// Applies a key press, returning false if the list doesn't use it. Page keys move by ``height``.
    public mutating func handle(_ key: Key) -> Bool {
        let page = max(1, height ?? items.count)
        switch key {
        case keys.up: selection -= 1
        case keys.down: selection += 1
        case keys.pageUp: selection -= page
        case keys.pageDown: selection += page
        case keys.top: selection = 0
        case keys.bottom: selection = items.count - 1
        default: return false
        }
        return true
    }

    /// The indices of the rows shown: all of them if they fit in ``height``, otherwise a window that
    /// keeps the selection near the middle.
    public var visibleRange: Range<Int> {
        let height = height ?? items.count
        guard height > 0, !items.isEmpty else { return 0..<0 }
        guard items.count > height else { return 0..<items.count }
        let start = min(max(0, selection - height / 2), items.count - height)
        return start..<(start + height)
    }

    private func clamped(_ index: Int) -> Int {
        min(max(0, index), max(0, items.count - 1))
    }
}

extension ListState: Equatable where Item: Equatable {}
extension ListState: Hashable where Item: Hashable {}
extension ListState: Sendable where Item: Sendable {}

/// The keys a ``List`` responds to. Replace or disable bindings to change them.
public struct ListKeys: Hashable, Sendable {
    public var up = KeyBinding(.up, .character("k"), help: "↑/k", "up")
    public var down = KeyBinding(.down, .character("j"), help: "↓/j", "down")
    public var pageUp = KeyBinding(.pageUp, help: "pgup", "page up")
    public var pageDown = KeyBinding(.pageDown, help: "pgdn", "page down")
    public var top = KeyBinding(.home, .character("g"), help: "g/home", "top")
    public var bottom = KeyBinding(.end, .character("G"), help: "G/end", "bottom")

    public init() {}
}
