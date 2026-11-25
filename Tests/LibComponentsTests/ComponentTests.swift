import LibComponents
import LibTerminal
import LibTUI
import Testing

private let esc = "\u{1B}"

private func type(_ text: String, into input: inout TextInput) {
    for scalar in text.unicodeScalars { _ = input.handle(.character(scalar)) }
}

// Each helper sends keys in order, returning whether the component used all of them.

@discardableResult
private func press(_ input: inout TextInput, _ keys: Key...) -> Bool {
    keys.reduce(true) { used, key in input.handle(key) && used }
}

@discardableResult
private func press<Item>(_ list: inout ListState<Item>, _ keys: Key...) -> Bool {
    keys.reduce(true) { used, key in list.handle(key) && used }
}

@discardableResult
private func press(_ position: inout ViewportPosition, _ keys: Key...) -> Bool {
    keys.reduce(true) { used, key in position.handle(key) && used }
}

private func plain(_ text: String) -> String {
    text.replacing(/\u{1B}\[[0-9;]*m/, with: "")
}

// MARK: KeyBinding

@Test func keyBindingsMatchInSwitches() {
    let quit = KeyBinding(.character("q"), .ctrl("c"), help: "q", "quit")
    func action(_ key: Key) -> String {
        switch key {
        case quit: "quit"
        default: "other"
        }
    }
    #expect(action(.character("q")) == "quit")
    #expect(action(.ctrl("c")) == "quit")
    #expect(action(.character("x")) == "other")
    #expect(!quit.enabled(false).matches(.character("q")))
}

// MARK: Help

@Test func helpListsEnabledBindings() {
    let help = Help()
    let bindings = [
        KeyBinding(.up, help: "↑", "up"),
        KeyBinding(.down, help: "↓", "down").enabled(false),
        KeyBinding([.enter]),
        KeyBinding(.enter, help: "↵", "play"),
    ]
    #expect(help.view(bindings).render() == "↑ up   ↵ play")
}

@Test func helpDropsBindingsToFitButKeepsPinnedOnes() {
    let help = Help()
    let bindings = ["one", "two", "three"].map { KeyBinding(.character("x"), help: "x", $0) }
    let quit = KeyBinding(.character("q"), help: "q", "quit")

    #expect(help.view(bindings, pinned: [quit]).render() == "x one   x two   x three   q quit")
    #expect(help.view(bindings, pinned: [quit]).render(width: 24) == "x one   x two   q quit")
    #expect(help.view(bindings, pinned: [quit]).render(width: 3) == "q …", "Pinned bindings stay, ending with an ellipsis, even when too wide")
}

@Test func helpStylesKeysAndDescriptions() {
    var help = Help()
    help.keyStyle = Style().bold()
    help.separator = " · "
    let line = help.view([KeyBinding(.up, help: "↑", "up"), KeyBinding(.down, help: "↓", "down")]).render()
    #expect(line == "\(esc)[1m↑\(esc)[0m up · \(esc)[1m↓\(esc)[0m down")
}

// MARK: TextInput

@Test func textInputTypesAndMovesTheCursor() {
    var input = TextInput()
    type("hello world", into: &input)
    #expect(input.text == "hello world")
    #expect(input.cursor == 11)

    #expect(press(&input, .left))
    #expect(press(&input, Key(.left, modifiers: .alt)))
    #expect(input.cursor == 6)
    #expect(press(&input, .home))
    #expect(input.cursor == 0)
    #expect(press(&input, .alt("f")))
    #expect(input.cursor == 5)
    #expect(press(&input, .end))
    #expect(input.cursor == 11)
    #expect(press(&input, .left, .left, .left, .left, .left))
    type("big ", into: &input)
    #expect(input.text == "hello big world")
}

@Test func textInputDeletes() {
    var input = TextInput(text: "one two  three")
    #expect(press(&input, .ctrl("w")))
    #expect(input.text == "one two  ")
    #expect(press(&input, Key(.backspace, modifiers: .alt)))
    #expect(input.text == "one ")
    #expect(press(&input, .backspace))
    #expect(input.text == "one")

    input.text = "abcdef"
    input.moveCursor(to: 3)
    #expect(press(&input, .delete))
    #expect(input.text == "abcef")
    #expect(press(&input, .ctrl("k")))
    #expect(input.text == "abc")
    #expect(press(&input, .ctrl("u")))
    #expect(input.text == "")
    #expect(press(&input, .backspace), "Deleting nothing still uses the key")
}

@Test func textInputLeavesOtherKeysToItsParent() {
    var input = TextInput()
    #expect(!press(&input, .enter))
    #expect(!press(&input, .escape))
    #expect(!press(&input, .tab))
    #expect(!press(&input, .up))
    #expect(press(&input, .character(" ")), "Spaces are typed")

    input.isFocused = false
    #expect(!press(&input, .character("a")))
    #expect(input.text == " ")
}

@Test func textInputRespectsTheCharacterLimit() {
    var input = TextInput()
    input.characterLimit = 3
    type("abcdef", into: &input)
    #expect(input.text == "abc")
    input.moveCursor(to: 0)
    input.insert("xyz\nw")
    #expect(input.text == "abc")
    input.text = "123456"
    #expect(input.text == "123")
}

@Test func textInputDrawsTheCursor() {
    var input = TextInput(text: "abc", prompt: "› ")
    #expect(input.view().render() == "› ab" + "c" + "\(esc)[7m \(esc)[0m")
    input.moveCursor(to: 1)
    #expect(input.view().render() == "› a\(esc)[7mb\(esc)[0mc")
    input.isFocused = false
    #expect(input.view().render() == "› abc")
}

@Test func textInputShowsThePlaceholderWhenEmpty() {
    var input = TextInput(placeholder: "Search")
    input.placeholderStyle = Style()
    #expect(input.view().render() == "\(esc)[7mS\(esc)[0mearch")
    input.isFocused = false
    #expect(input.view().render() == "Search")
}

@Test func textInputScrollsToKeepTheCursorVisible() {
    var input = TextInput(text: "abcdefghij")
    #expect(plain(input.view().render(width: 5)) == "ghij ", "The cursor sits past the end")
    #expect(plain(input.view().render()) == "abcdefghij ", "No width shows everything")
    input.moveCursor(to: 0)
    #expect(plain(input.view().render(width: 5)) == "abcde")
    input.moveCursor(to: 7)
    #expect(plain(input.view().render(width: 5)) == "defgh")
    #expect(input.view().render(width: 5).contains("\(esc)[7mh\(esc)[0m"))
}

// MARK: List

@Test func listMovesTheSelectionWithinItsItems() {
    var list = ListState(["a", "b", "c", "d", "e"], height: 2)
    #expect(list.selectedItem == "a")
    #expect(press(&list, .down, .character("j")))
    #expect(list.selection == 2)
    #expect(press(&list, .pageDown))
    #expect(list.selection == 4, "Page keys move by the height")
    #expect(press(&list, .down))
    #expect(list.selection == 4, "Clamped to the last item")
    #expect(press(&list, .character("g")))
    #expect(list.selection == 0)
    #expect(press(&list, .end))
    #expect(list.selectedItem == "e")
    #expect(!press(&list, .enter))

    list.items = ["x"]
    #expect(list.selection == 0, "Clamped when the items shrink")
    list.items = []
    #expect(list.selectedItem == nil)
}

@Test func listShowsAWindowAroundTheSelection() {
    var list = ListState(Array(0..<30), height: 10)
    #expect(list.visibleRange == 0..<10)
    list.selection = 15
    #expect(list.visibleRange == 10..<20)
    list.selection = 29
    #expect(list.visibleRange == 20..<30)
    list.height = 4
    #expect(list.visibleRange == 26..<30, "The window follows the height")
    list.height = 0
    #expect(list.visibleRange == 0..<0)
    list.height = nil
    #expect(list.visibleRange == 0..<30, "No height shows everything")

    let short = ["a", "b", "c"]
    #expect(List(short, selection: .constant(0)) { item, isSelected in (isSelected ? "> " : "  ") + item }.render(height: 4)
        == "> a\n  b\n  c\n   ", "A list takes the height it's offered")
    #expect(List(short, selection: .constant(0)) { item, index, _ in "\(index)\(item)" }.render(height: 2) == "0a\n1b",
            "It shows the rows that fit")
    #expect(List(short, selection: .constant(0)) { item, _ in item }.render() == "", "Offered no height, it shows nothing")
}

@Test func listKeysCanBeChanged() {
    var list = ListState(["a", "b"])
    list.keys.down = KeyBinding(.tab, help: "tab", "next")
    #expect(!press(&list, .down))
    #expect(press(&list, .tab))
    #expect(list.selection == 1)
}

// MARK: Viewport

private let tenLines = (1...10).map(String.init)

/// A position as a viewport `height` lines tall with `lineCount` lines would leave it.
private func laidOut(_ position: ViewportPosition = ViewportPosition(), lines lineCount: Int = 10, height: Int) -> ViewportPosition {
    position.measured(lineCount: lineCount, height: height)
}

@Test func viewportPositionsScrollThroughContent() {
    var position = laidOut(height: 3)
    #expect(position.isAtTop && !position.isAtBottom)
    #expect(press(&position, .down))
    #expect(position.firstVisibleLine == 1)
    #expect(press(&position, .pageDown))
    #expect(position.firstVisibleLine == 4, "Page keys move by the visible lines")
    #expect(press(&position, .ctrl("d")))
    #expect(position.firstVisibleLine == 5)
    #expect(press(&position, .end))
    #expect(position.firstVisibleLine == 7)
    #expect(position.isAtBottom)
    #expect(position.scrollFraction == 1)
    #expect(press(&position, .down))
    #expect(position.firstVisibleLine == 7, "Can't scroll past the end")
    #expect(!press(&position, .enter))
}

@Test func viewportsShowStyledText() {
    let lines = (Text("bold").bold() + Text(" plain")).wrapped(toWidth: 5) + [Text("last")]
    let view = Viewport(lines, position: .constant(.top))
    #expect(lines.count == 3)
    #expect(view.render(height: 2) == "\(esc)[1mbold\(esc)[0m \nplain")
    #expect(plain(Viewport(lines, position: .constant(.bottom)).render(height: 2)) == "plain\nlast ")
}

@Test func viewportsShowTheLinesThatFit() {
    let bound = Bound(ViewportPosition.bottom)
    let view = Viewport(tenLines, position: bound.binding)
    #expect(view.render(height: 3) == "8 \n9 \n10")
    #expect(view.render(height: 5) == "6 \n7 \n8 \n9 \n10", "Growing the window shows more above")
    bound.value = ViewportPosition(firstLine: 4)
    #expect(view.render(height: 3) == "5\n6\n7")
    #expect(view.render(height: 8) == "3 \n4 \n5 \n6 \n7 \n8 \n9 \n10", "Shrinking room never scrolls past the end")
    #expect(Viewport(["short"], position: bound.binding).render(height: 2) == "short\n     ")
    #expect(Viewport(["a long line", "b"], position: .constant(.top)).render(width: 4, height: 3) == "a lo\nb   \n    ",
            "Long lines are clipped, not wrapped")
    #expect(view.render() == "", "Offered no height, it shows nothing")
}

@Test func componentsTakeTheirWidthFromLayout() {
    var input = TextInput(text: "abcdefghij", prompt: "> ")
    input.textStyle = Style()
    #expect(plain(input.view().frame(width: 7).render()) == "> ghij ", "The prompt counts toward the width")

    let help = Help().view(["one", "two", "three"].map { KeyBinding(.character("x"), help: "x", $0) })
    let row = HStack(spacing: 1) {
        Text("[menu]")
        help
    }
    #expect(row.render(width: 20) == "[menu] x one   x two", "Help fits the room its stack leaves it")

    let bordered = List(["a", "b"], selection: .constant(0)) { item, isSelected in Text(item).bold(isSelected) }.border(.ascii)
    #expect(plain(bordered.render(height: 4)) == "+-+\n|a|\n|b|\n+-+", "Lists take view modifiers")
}

// MARK: Component views

/// Draws frames of a view in one graph and delivers input to it, as a running app does.
@MainActor
private final class Host {
    let graph = ViewGraph()
    var regions: [Region] = []

    func draw(_ view: some View, width: Int? = nil, height: Int? = nil) -> String {
        let frame = graph.frame { view.renderWithRegionsInFrame(width: width, height: height) }
        regions = frame.regions
        return frame.text
    }

    func press(_ keys: Key...) {
        for key in keys { graph.dispatch(key) }
    }

    func click(column: Int, row: Int) {
        graph.dispatch(MouseEvent(.press, .left, column: column, row: row, regions: regions.ids(atColumn: column, row: row)))
    }
}

/// Owns a binding's value for a test.
@MainActor
private final class Bound<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
    var binding: Binding<Value> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

@Test func textFieldsEditTheirBindingWhileFocused() {
    let host = Host()
    let text = Bound("ab")
    let view = TextField("Name", text: text.binding, prompt: "> ").textFieldStyle(TextFieldStyle(cursor: Style()))
    _ = host.draw(view)
    host.press(.character("c"), .left, .character("x"))
    #expect(text.value == "abxc")
    host.press(.enter)
    #expect(text.value == "abxc", "Keys the field doesn't use go on")
    #expect(plain(host.draw(view)) == "> abxc")

    text.value = "new"
    host.press(.character("!"))
    #expect(text.value == "new!", "Text changed from outside moves the cursor to the end")
}

@Test func onlyTheFocusedTextFieldTypes() {
    let host = Host()
    let first = Bound("")
    let second = Bound("")
    let view = VStack {
        TextField(text: first.binding)
        TextField(text: second.binding)
    }
    _ = host.draw(view)
    host.press(.character("a"), .tab, .character("b"))
    #expect(first.value == "a")
    #expect(second.value == "b")
}

@Test func listsMoveTheirSelectionWithKeysAndClicks() {
    let host = Host()
    let selection = Bound(0)
    let view = VStack(alignment: .leading) {
        Text("heading")
        List((0..<10).map { "item \($0)" }, selection: selection.binding) { item, _ in Text(item) }
            .frame(height: 3)
    }
    _ = host.draw(view)
    host.press(.down, .down, .down, .down, .down)
    #expect(selection.value == 5)
    _ = host.draw(view)
    host.click(column: 0, row: 3)
    #expect(selection.value == 6, "Rows stay matched to their items after scrolling")
    host.click(column: 0, row: 0)
    #expect(selection.value == 6, "The heading isn't a row")
}

@Test func viewportsScrollTheirPositionAndLearnTheirHeight() {
    let host = Host()
    let position = Bound(ViewportPosition())
    let view = Viewport(tenLines, position: position.binding)
    #expect(host.draw(view, height: 3) == "1\n2\n3")
    #expect(position.value.visibleLines == 3 && position.value.lineCount == 10, "Drawing tells the position what's on screen")
    #expect(position.value.scrollFraction == 0)
    host.press(.down)
    #expect(position.value.firstVisibleLine == 1)
    host.press(.pageDown)
    #expect(position.value.firstVisibleLine == 4, "Page keys move by the height drawn")
    _ = host.draw(view, height: 3)
    host.graph.dispatch(MouseEvent(.press, .wheelDown, column: 0, row: 0, regions: host.regions.ids(atColumn: 0, row: 0)))
    #expect(position.value.firstVisibleLine == 7)
    #expect(position.value.isAtBottom)
}

// MARK: Growing viewports

@Test func positionsAtTheBottomFollowNewLines() {
    let host = Host()
    let lines = Bound(["one", "two"])
    let position = Bound(ViewportPosition.bottom)
    func draw() -> String { host.draw(Viewport(lines.value, position: position.binding), height: 2) }
    #expect(draw() == "one\ntwo")
    lines.value += ["three", "four"]
    #expect(draw() == "three\nfour ", "At the bottom, it follows what's added")

    host.press(.up)
    lines.value.append("five")
    #expect(draw() == "two  \nthree", "Scrolled up, it stays put")

    host.press(.end)
    lines.value.append("six")
    #expect(draw() == "five\nsix ", "Scrolling back to the bottom follows again")
}

@Test func removingOldLinesKeepsTheViewSteady() {
    var position = laidOut(ViewportPosition(firstLine: 3), lines: 6, height: 2)
    position.linesRemoved(2)
    #expect(position.firstVisibleLine == 1, "Scrolled up, the same lines stay in view")

    var bottom = laidOut(.bottom, lines: 6, height: 2)
    bottom.linesRemoved(2)
    #expect(bottom.isAtBottom)
}

// MARK: Keymaps

private enum Action: Hashable { case play, pause, search, quit }

private let keymap = Keymap<Action>(
    [
        (KeyBinding(help: "↑↓", "select"), nil),
        (KeyBinding(.character(" "), help: "space", "play"), .play),
        (KeyBinding(.character(" "), help: "space", "pause"), .pause),
        (KeyBinding(.character("/"), help: "/", "search"), .search),
    ],
    pinned: [(KeyBinding(.character("q"), help: "q", "quit"), .quit)]
)

@Test func keymapsFindTheFirstAvailableAction() {
    #expect(keymap.action(for: .character(" ")) == .play)
    #expect(keymap.action(for: .character(" "), where: { $0 != .play }) == .pause, "Unavailable actions are skipped")
    #expect(keymap.action(for: .character("q")) == .quit, "Pinned entries count")
    #expect(keymap.action(for: .character("x")) == nil)
}

@Test func keymapsHideUnavailableEntriesInHelp() {
    let playing = Help().view(keymap, where: { $0 != .play }).render()
    #expect(playing == "↑↓ select   space pause   / search   q quit", "Help-only entries always show")
    #expect(Help().view(keymap, where: { $0 != .play }).render(width: 22) == "↑↓ select   q quit")
}
