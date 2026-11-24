public import LibTerminal
public import LibTUI

/// A scrolling list with one selected item, moved with arrow, page, and vim-style keys.
///
/// Set ``height`` to the rows the list has on screen, for example when the window resizes. Page keys
/// move that far, and the list draws only the rows that fit, keeping the selection near the middle.
/// Each row is left to the caller. Rows are tagged as mouse regions, so ``index(at:)`` finds the
/// item under the pointer:
///
///     case .resized(let size):
///         model.albums.height = size.rows - 2
///     case .key(let key):
///         if model.albums.handle(key) { return nil }
///     ...
///     case .mouse(let event) where event.action == .press:
///         if let index = model.albums.index(at: event) { model.albums.selection = index }
///     ...
///     model.albums.view { album, isSelected in
///         Text((isSelected ? "› " : "  ") + album.title).bold(isSelected)
///     }
public struct List<Item> {
    /// The keys a list responds to. Replace or disable bindings to change them.
    public struct Keys: Hashable, Sendable {
        public var up = KeyBinding(.up, .character("k"), help: "↑/k", "up")
        public var down = KeyBinding(.down, .character("j"), help: "↓/j", "down")
        public var pageUp = KeyBinding(.pageUp, help: "pgup", "page up")
        public var pageDown = KeyBinding(.pageDown, help: "pgdn", "page down")
        public var top = KeyBinding(.home, .character("g"), help: "g/home", "top")
        public var bottom = KeyBinding(.end, .character("G"), help: "G/end", "bottom")

        public init() {}
    }

    public var items: [Item] {
        didSet { selection = clamped(selection) }
    }

    /// The selected index. It's kept within the items, and is 0 when there are none.
    public var selection: Int {
        didSet { selection = clamped(selection) }
    }

    /// The rows the list shows, one per item. Nil shows every item.
    public var height: Int?

    public var keys = Keys()

    /// The identity the list's rows are tagged with. Unique to each new list unless you pass one.
    public var id: ComponentID

    public init(_ items: [Item] = [], height: Int? = nil) {
        self.init(items, height: height, id: .unique())
    }

    /// A list whose rows are tagged with `id`, for a list that's recreated but should keep claiming
    /// clicks the same way.
    public init(_ items: [Item] = [], height: Int? = nil, id: some Hashable & Sendable) {
        self.init(items, height: height, id: ComponentID(id))
    }

    private init(_ items: [Item], height: Int?, id: ComponentID) {
        self.items = items
        self.height = height
        self.id = id
        selection = 0
    }

    /// The index of the item whose row is under the pointer, in the frame last drawn, or nil. Rows
    /// are tagged with their item's index, so this accounts for scrolling.
    public func index(at event: MouseEvent) -> Int? {
        event.row(of: id).flatMap { items.indices.contains($0) ? $0 : nil }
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

    /// The visible items stacked from the top, each drawn by `row` with the item and whether it's
    /// selected. Rows should be one line high, as the window of visible items assumes: give wrapping
    /// text a `.lineLimit(1)`. Each row is a mouse region as wide as the list, for ``index(at:)``.
    public func view<Row: View>(@ViewBuilder _ row: @escaping (Item, Bool) -> Row) -> some View {
        view { item, _, isSelected in row(item, isSelected) }
    }

    /// Like `view(_:)` with an item and whether it's selected, also passing each item's index.
    public func view<Row: View>(@ViewBuilder _ row: @escaping (Item, Int, Bool) -> Row) -> some View {
        let rows = visibleRange.map { (index: $0, item: items[$0]) }
        let selection = selection
        return VStack(alignment: .leading) {
            ForEach(rows, id: \.index) { row($0.item, $0.index, $0.index == selection) }
        }
        .lineRegions(rowRegions(id, visibleRange))
    }

    private func clamped(_ index: Int) -> Int {
        min(max(0, index), max(0, items.count - 1))
    }
}

extension List: Equatable where Item: Equatable {}
extension List: Hashable where Item: Hashable {}
extension List: Sendable where Item: Sendable {}
