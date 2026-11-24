import CLIKit

/// Pick one item from a list, filtering by typing. Runs inline below the prompt rather than taking
/// over the screen, prints the choice above itself, and leaves the final frame behind.
///
///     swift run Picker Swift Rust Go Zig Haskell
@main
struct Picker: App {
    static let configuration = CommandConfiguration(
        abstract: "Pick one item from a list, filtering by typing.",
        discussion: "Prints the item you pick. Press enter to pick and esc to cancel."
    )

    static let defaultItems = ["Swift", "Rust", "Go", "Zig", "Haskell", "OCaml", "Elixir", "Kotlin", "Python", "TypeScript"]

    @Argument(help: "The items to choose from.") var items: [String] = Picker.defaultItems

    var body: some Scene {
        Window { PickerView(items: items) }
            .mouseTracking(.clicks)
    }
}

struct PickerView: View {
    let items: [String]

    static let height = 6
    /// The row where the list starts, relative to the top of the view.
    static let firstListRow = 1

    @State private var filter = ""
    @State private var selection = 0
    @State private var choice: String?
    @Environment(\.quit) private var quit
    @Environment(\.terminal) private var terminal

    enum Keys {
        static let choose = KeyBinding(.enter, help: "↵", "choose")
        static let move = KeyBinding([], help: Help.Entry(key: "↑↓", description: "move"))
        static let cancel = KeyBinding(.escape, .ctrl("c"), help: "esc", "cancel")
    }

    private var matches: [String] {
        let filter = filter.lowercased()
        return filter.isEmpty ? items : items.filter { $0.lowercased().contains(filter) }
    }

    var body: some View {
        // Once a choice is printed, the view disappears and leaves just that line behind.
        if choice == nil {
            VStack(alignment: .leading) {
                TextField("Type to filter", text: $filter, prompt: "› ")
                    .frame(width: 32, alignment: .leading)
                Group {
                    if matches.isEmpty {
                        Text("  No matches").faint()
                    } else {
                        // The field has focus; the list moves with the arrow keys the field leaves.
                        List(matches, selection: $selection, height: Self.height) { item, isSelected in
                            if isSelected {
                                Text("› " + item).foregroundColor(.ansi256(204))
                            } else {
                                Text("  " + item)
                            }
                        }
                    }
                }
                .frame(width: 32, height: Self.height, alignment: .topLeading)
                Self.help.view([Keys.choose, Keys.move, Keys.cancel])
            }
            .textFieldStyle(TextFieldStyle(prompt: Style().foregroundColor(.ansi256(204))))
            .onChange(of: filter) { selection = 0 }
            .onKeyPress(Keys.choose) { choose() }
            .onKeyPress(Keys.cancel) { quit() }
            // Inline, views don't know which screen rows they're on, so clicks are matched to rows
            // here. The view starts at the top of the screen.
            .onMouse(.window) { event in
                guard event.action == .press, event.button == .left else { return }
                let visible = ListState(matches, height: Self.height, selection: selection).visibleRange
                let row = event.row - Self.firstListRow
                if (0..<visible.count).contains(row) { selection = visible.lowerBound + row }
            }
        }
    }

    private func choose() {
        guard matches.indices.contains(selection) else { return }
        let picked = matches[selection]
        choice = picked
        terminal.println("Picked \(picked)")
        quit()
    }

    static let help: Help = {
        var help = Help()
        help.keyStyle = Style().faint()
        help.descriptionStyle = Style().faint()
        return help
    }()
}
