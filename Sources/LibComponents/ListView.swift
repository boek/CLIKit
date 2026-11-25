import LibTerminal
public import LibTUI

/// A scrolling list with one selected item, moved with arrow, page, and vim-style keys, the mouse
/// wheel, or a click:
///
///     @State private var selection = 0
///
///     List(albums, selection: $selection) { album, isSelected in
///         Text((isSelected ? "› " : "  ") + album.title).bold(isSelected)
///     }
///
/// Like SwiftUI's `List`, it takes all the space it's offered. It shows as many rows as fit,
/// keeping the selection near the middle, and page keys move that far. Inline, where no height is
/// offered, give it one with `frame(height:)`. Rows should be one line high, as the window of
/// visible rows assumes.
///
/// The list uses its keys whether or not it has focus, after the focused view has had a chance at
/// them, so a list below a filter field moves while the field has focus. Disable bindings in
/// `keys` to leave keys to other views. The selection is kept within the items.
public struct List<Item, Row: View>: View {
    let items: [Item]
    @Binding var selection: Int
    let keys: ListKeys
    let row: (Item, Int, Bool) -> Row

    public init(
        _ items: [Item],
        selection: Binding<Int>,
        keys: ListKeys = ListKeys(),
        @ViewBuilder row: @escaping (_ item: Item, _ isSelected: Bool) -> Row
    ) {
        self.init(items, selection: selection, keys: keys) { item, _, isSelected in row(item, isSelected) }
    }

    /// Like ``init(_:selection:keys:row:)``, also passing each item's index to `row`.
    public init(
        _ items: [Item],
        selection: Binding<Int>,
        keys: ListKeys = ListKeys(),
        @ViewBuilder row: @escaping (_ item: Item, _ index: Int, _ isSelected: Bool) -> Row
    ) {
        self.items = items
        _selection = selection
        self.keys = keys
        self.row = row
    }

    /// The list's state when it's `height` rows tall.
    private func state(height: Int) -> ListState<Item> {
        var state = ListState(items, height: max(0, height), selection: selection)
        state.keys = keys
        return state
    }

    public var body: some View {
        GeometryReader { size in
            let state = state(height: size.height)
            let rows = state.visibleRange.map { (index: $0, item: items[$0]) }
            VStack(alignment: .leading) {
                ForEach(rows, id: \.index) { entry in
                    row(entry.item, entry.index, entry.index == state.selection)
                        .frame(maxWidth: .max, alignment: .leading)
                        .onTapGesture { selection = entry.index }
                }
            }
            .onKeyPress { key in
                var moved = self.state(height: size.height)
                guard moved.handle(key) else { return .ignored }
                if moved.selection != selection { selection = moved.selection }
                return .handled
            }
            .onMouse { event in
                var moved = self.state(height: size.height)
                switch event.button {
                case .wheelUp: moved.selection -= 1
                case .wheelDown: moved.selection += 1
                default: return
                }
                if moved.selection != selection { selection = moved.selection }
            }
        }
    }
}
