import LibTerminal
public import LibTUI

/// A scrolling list with one selected item, moved with arrow, page, and vim-style keys, the mouse
/// wheel, or a click:
///
///     @State private var selection = 0
///
///     List(albums, selection: $selection, height: 8) { album, isSelected in
///         Text((isSelected ? "› " : "  ") + album.title).bold(isSelected)
///     }
///
/// With a `height`, the list shows that many rows, keeping the selection near the middle, and page
/// keys move that far. Rows should be one line high, as the window of visible rows assumes.
///
/// The list uses its keys whether or not it has focus, after the focused view has had a chance at
/// them, so a list below a filter field moves while the field has focus. Disable bindings in
/// `keys` to leave keys to other views. The selection is kept within the items.
public struct List<Item, Row: View>: View {
    let items: [Item]
    @Binding var selection: Int
    let height: Int?
    let keys: ListKeys
    let row: (Item, Int, Bool) -> Row

    public init(
        _ items: [Item],
        selection: Binding<Int>,
        height: Int? = nil,
        keys: ListKeys = ListKeys(),
        @ViewBuilder row: @escaping (_ item: Item, _ isSelected: Bool) -> Row
    ) {
        self.init(items, selection: selection, height: height, keys: keys) { item, _, isSelected in row(item, isSelected) }
    }

    /// Like ``init(_:selection:height:keys:row:)``, also passing each item's index to `row`.
    public init(
        _ items: [Item],
        selection: Binding<Int>,
        height: Int? = nil,
        keys: ListKeys = ListKeys(),
        @ViewBuilder row: @escaping (_ item: Item, _ index: Int, _ isSelected: Bool) -> Row
    ) {
        self.items = items
        _selection = selection
        self.height = height
        self.keys = keys
        self.row = row
    }

    private var state: ListState<Item> {
        var state = ListState(items, height: height)
        state.keys = keys
        state.selection = selection
        return state
    }

    public var body: some View {
        let state = state
        let rows = state.visibleRange.map { (index: $0, item: items[$0]) }
        VStack(alignment: .leading) {
            ForEach(rows, id: \.index) { entry in
                row(entry.item, entry.index, entry.index == state.selection)
                    .frame(maxWidth: .max, alignment: .leading)
                    .onTapGesture { selection = entry.index }
            }
        }
        .onKeyPress { key in
            var moved = self.state
            guard moved.handle(key) else { return .ignored }
            if moved.selection != selection { selection = moved.selection }
            return .handled
        }
        .onMouse { event in
            switch event.button {
            case .wheelUp: selection = self.state.clampedSelection(selection - 1)
            case .wheelDown: selection = self.state.clampedSelection(selection + 1)
            default: break
            }
        }
    }
}

extension ListState {
    func clampedSelection(_ index: Int) -> Int {
        min(max(0, index), max(0, items.count - 1))
    }
}
