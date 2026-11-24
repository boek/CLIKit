import CLIKit

/// Pick one item from a list, filtering by typing. Runs inline below the prompt rather than taking
/// over the screen, prints the choice above itself, and leaves the final frame behind.
///
///     swift run Picker Swift Rust Go Zig Haskell
@main
struct Picker: MainProgram {
    static let configuration = CommandConfiguration(
        abstract: "Pick one item from a list, filtering by typing.",
        discussion: "Prints the item you pick. Press enter to pick and esc to cancel."
    )

    static let defaultItems = ["Swift", "Rust", "Go", "Zig", "Haskell", "OCaml", "Elixir", "Kotlin", "Python", "TypeScript"]
    static let height = 6

    @Argument(help: "The items to choose from.") var items: [String] = Picker.defaultItems

    struct Model {
        var filter = TextInput(placeholder: "Type to filter", prompt: "› ")
        var list: List<String>
        var choice: String?
    }

    enum Message: Sendable {
        case key(Key)
        case paste(String)
        case mouse(MouseEvent)
    }

    enum Keys {
        static let choose = KeyBinding(.enter, help: "↵", "choose")
        static let move = KeyBinding([], help: Help.Entry(key: "↑↓", description: "move"))
        static let cancel = KeyBinding(.escape, .ctrl("c"), help: "esc", "cancel")
    }

    var options: ProgramOptions { ProgramOptions(mouse: .clicks) }

    var subscriptions: [Subscription<Message>] {
        [.keys(Message.key), .paste(Message.paste), .mouse(Message.mouse)]
    }

    func initialize() -> (Model, Command<Message>?) {
        var model = Model(list: List(items, height: Self.height))
        model.filter.promptStyle = Style().foregroundColor(.ansi256(204))
        return (model, nil)
    }

    func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
        switch message {
        case .key(Keys.choose):
            guard let choice = model.list.selectedItem else { return nil }
            model.choice = choice
            return .sequence(.println("Picked \(choice)"), .quit)
        case .key(Keys.cancel):
            return .quit
        case .key(let key):
            // The list gets movement keys first; everything else edits the filter.
            if model.list.handle(key) { return nil }
            if model.filter.handle(key) { applyFilter(&model) }
        case .paste(let text):
            model.filter.insert(text)
            applyFilter(&model)
        case .mouse(let event):
            // Rows start below the filter line.
            let row = event.row - (Self.firstListRow)
            if event.button == .wheelUp { model.list.selection -= 1 }
            if event.button == .wheelDown { model.list.selection += 1 }
            if event.action == .press, event.button == .left, model.list.visibleRange.indices.contains(row) {
                model.list.selection = model.list.visibleRange.lowerBound + row
            }
        }
        return nil
    }

    func view(_ model: Model) -> some View {
        // Once a choice is printed, the view disappears and leaves just that line behind.
        if model.choice == nil {
            VStack(alignment: .leading) {
                model.filter.view()
                    .frame(width: 32, alignment: .leading)
                Group {
                    if model.list.isEmpty {
                        Text("  No matches").faint()
                    } else {
                        model.list.view { item, isSelected in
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
        }
    }

    static let help: Help = {
        var help = Help()
        help.keyStyle = Style().faint()
        help.descriptionStyle = Style().faint()
        return help
    }()

    /// The row where the list starts, relative to the top of the view.
    static let firstListRow = 1

    private func applyFilter(_ model: inout Model) {
        let filter = model.filter.text.lowercased()
        model.list.items = filter.isEmpty ? items : items.filter { $0.lowercased().contains(filter) }
        model.list.selection = 0
    }
}
