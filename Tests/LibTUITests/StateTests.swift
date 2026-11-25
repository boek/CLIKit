import LibTerminal
import LibTUI
import Observation
import Testing

/// Draws frames of a view in one graph, as a running program does.
@MainActor
private final class Host {
    let graph = ViewGraph()
    var invalidations = 0

    init() {
        graph.onInvalidate = { [unowned self] in invalidations += 1 }
    }

    func draw(_ view: some View, width: Int = 20) -> String {
        graph.frame { view.renderInFrame(width: width) }
    }

    func press(_ key: Key) {
        graph.dispatch(key)
    }
}

private func trimmed(_ text: String) -> [String] {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0.reversed().drop { $0 == " " }.reversed()) }
}

// MARK: State

private struct Counter: View {
    @State private var count = 0
    var body: some View {
        Text("Count: \(count)")
            .onKeyPress(.up) { count += 1 }
            .onKeyPress(.down) { count -= 1 }
    }
}

@Test func stateLastsAcrossFramesAndChangesWithKeys() {
    let host = Host()
    #expect(trimmed(host.draw(Counter())) == ["Count: 0"])
    host.press(.up)
    host.press(.up)
    host.press(.down)
    #expect(host.invalidations == 3)
    #expect(trimmed(host.draw(Counter())) == ["Count: 1"])
}

@Test func drawingAViewOnItsOwnUsesInitialState() {
    #expect(trimmed(Counter().render()) == ["Count: 0"])
}

@Test func keysNoHandlerUsesAreReported() {
    let host = Host()
    _ = host.draw(Counter())
    #expect(!host.graph.dispatch(.character("x")))
    #expect(host.graph.dispatch(.up))
}

private struct Toggle: View {
    let showsFirst: Bool
    var body: some View {
        if showsFirst { Counter() } else { Counter() }
    }
}

@Test func stateResetsWhenAConditionSwitchesBranches() {
    let host = Host()
    _ = host.draw(Toggle(showsFirst: true))
    host.press(.up)
    #expect(trimmed(host.draw(Toggle(showsFirst: true))) == ["Count: 1"])
    #expect(trimmed(host.draw(Toggle(showsFirst: false))) == ["Count: 0"])
    // The first branch's state was dropped when it left.
    #expect(trimmed(host.draw(Toggle(showsFirst: true))) == ["Count: 0"])
}

private struct Row: View {
    let name: String
    @State private var marked = false
    var body: some View {
        Text((marked ? "* " : "  ") + name)
            .onKeyPress(.character(name.unicodeScalars.first!)) { marked.toggle() }
    }
}

private struct Rows: View {
    let names: [String]
    var body: some View {
        VStack(alignment: .leading) {
            ForEach(names, id: \.self) { Row(name: $0) }
        }
    }
}

@Test func forEachStateFollowsItsElement() {
    let host = Host()
    _ = host.draw(Rows(names: ["a", "b", "c"]))
    host.press(.character("b"))
    #expect(trimmed(host.draw(Rows(names: ["c", "b", "a"]))) == ["  c", "* b", "  a"])
}

private struct Keyed: View {
    let key: Int
    var body: some View { Counter().id(key) }
}

@Test func changingAnIDResetsState() {
    let host = Host()
    _ = host.draw(Keyed(key: 1))
    host.press(.up)
    #expect(trimmed(host.draw(Keyed(key: 1))) == ["Count: 1"])
    #expect(trimmed(host.draw(Keyed(key: 2))) == ["Count: 0"])
}

// MARK: Bindings and environment

private struct Stepper: View {
    @Binding var value: Int
    var body: some View {
        Text("\(value)").onKeyPress(.up) { value += 10 }
    }
}

private struct Parent: View {
    @State private var value = 1
    var body: some View {
        VStack(alignment: .leading) {
            Text("Parent \(value)")
            Stepper(value: $value)
        }
    }
}

@Test func bindingsChangeTheirOwnersState() {
    let host = Host()
    _ = host.draw(Parent())
    host.press(.up)
    #expect(trimmed(host.draw(Parent())) == ["Parent 11", "11"])
}

private struct AccentKey: EnvironmentKey {
    static let defaultValue = "none"
}

extension EnvironmentValues {
    fileprivate var accent: String {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

private struct AccentLabel: View {
    @Environment(\.accent) private var accent
    var body: some View { Text(accent) }
}

@Observable
private final class Library {
    var count = 3
}

private struct LibraryLabel: View {
    @Environment(Library.self) private var library
    var body: some View {
        Text("\(library.count) albums").onKeyPress(.up) { library.count += 1 }
    }
}

@Test func environmentValuesReachViewsInside() {
    let host = Host()
    let view = VStack(alignment: .leading) {
        AccentLabel()
        AccentLabel().environment(\.accent, "pink")
        GeometryReader { _ in AccentLabel() }.frame(height: 1)
    }
    .environment(\.accent, "blue")
    #expect(trimmed(host.draw(view)) == ["blue", "pink", "blue"])
}

@Test func observableObjectsComeFromTheEnvironment() {
    let host = Host()
    let library = Library()
    let view = LibraryLabel().environment(library)
    _ = host.draw(view)
    host.press(.up)
    #expect(library.count == 4)
    #expect(trimmed(host.draw(view)) == ["4 albums"])
}

// MARK: Focus

private struct Field: View {
    let name: String
    @Environment(\.isFocused) private var isFocused
    @State private var text = ""
    var body: some View {
        Text("\(isFocused ? ">" : " ") \(name): \(text)")
            .onKeyPress { key in
                guard let character = key.character else { return .ignored }
                text.unicodeScalars.append(character)
                return .handled
            }
    }
}

private struct Form: View {
    var body: some View {
        VStack(alignment: .leading) {
            Field(name: "a").focusable()
            Field(name: "b").focusable()
        }
    }
}

@Test func tabMovesFocusAndKeysGoToTheFocusedView() {
    let host = Host()
    // The first focusable view takes focus after the first frame.
    _ = host.draw(Form())
    host.press(.character("x"))
    host.press(.tab)
    host.press(.character("y"))
    #expect(trimmed(host.draw(Form())) == ["  a: x", "> b: y"])
    host.press(Key(.tab, modifiers: .shift))
    #expect(trimmed(host.draw(Form())) == ["> a: x", "  b: y"])
}

private enum FieldName: Hashable { case first, second }

private struct FocusForm: View {
    @FocusState private var focus: FieldName?
    var body: some View {
        VStack(alignment: .leading) {
            Field(name: "a").focused($focus, equals: .first)
            Field(name: "b").focused($focus, equals: .second)
            Text("focus: \(focus.map { "\($0)" } ?? "none")")
        }
        .onKeyPress(.enter) { focus = .second }
    }
}

@Test func focusStateFollowsAndMovesFocus() {
    let host = Host()
    _ = host.draw(FocusForm())
    #expect(trimmed(host.draw(FocusForm())).last == "focus: first")
    host.press(.enter)
    // The state reads the new value right away; the field draws as focused once focus has moved.
    #expect(trimmed(host.draw(FocusForm())) == ["> a:", "  b:", "focus: second"])
    #expect(trimmed(host.draw(FocusForm())) == ["  a:", "> b:", "focus: second"])
    host.press(.tab)
    #expect(trimmed(host.draw(FocusForm())).last == "focus: first", "Moving focus sets the state")
}

// MARK: Lifecycle

@MainActor
private final class Log {
    var entries: [String] = []
}

private struct Lifecycled: View {
    let log: Log
    let id: Int
    var body: some View {
        Text("view")
            .onAppear { log.entries.append("appear") }
            .onDisappear { log.entries.append("disappear") }
            .task(id: id) {
                log.entries.append("task \(id)")
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    log.entries.append("cancelled \(id)")
                }
            }
            .onChange(of: id) { old, new in log.entries.append("changed \(old)→\(new)") }
    }
}

private struct Optional: View {
    let log: Log
    let isShown: Bool
    let id: Int
    var body: some View {
        if isShown { Lifecycled(log: log, id: id) }
    }
}

@Test func lifecycleActionsAndTasksFollowTheView() async {
    let host = Host()
    let log = Log()
    _ = host.draw(Optional(log: log, isShown: true, id: 1))
    _ = host.draw(Optional(log: log, isShown: true, id: 1))
    await Task.yield()
    #expect(log.entries == ["appear", "task 1"])

    _ = host.draw(Optional(log: log, isShown: true, id: 2))
    await waitUntil { log.entries.count == 5 }
    // The first run notices its cancellation on its own time.
    #expect(Array(log.entries.prefix(3)) == ["appear", "task 1", "changed 1→2"])
    #expect(Set(log.entries.suffix(2)) == ["cancelled 1", "task 2"])

    _ = host.draw(Optional(log: log, isShown: false, id: 2))
    await waitUntil { log.entries.count == 7 }
    #expect(Array(log.entries.suffix(2)) == ["disappear", "cancelled 2"])
}

@Test func stoppingTheGraphCancelsTasks() async {
    let host = Host()
    let log = Log()
    _ = host.draw(Optional(log: log, isShown: true, id: 1))
    await waitUntil { log.entries.count == 2 }
    host.graph.stop()
    await waitUntil { log.entries.count == 4 }
    #expect(Set(log.entries.suffix(2)) == ["disappear", "cancelled 1"])
}

private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() {
        try? await Task.sleep(for: .milliseconds(5))
    }
}

// MARK: Mouse

private struct Tappable: View {
    @State private var taps = 0
    var body: some View {
        VStack(alignment: .leading) {
            Text("taps \(taps)")
            Text("[tap]").onTapGesture { taps += 1 }
        }
    }
}

@Test func tapsReachTheViewUnderThePointer() {
    let host = Host()
    let regions = host.graph.frame { Tappable().renderWithRegionsInFrame(width: 20).regions }
    let press = { (row: Int) in
        var event = MouseEvent(.press, .left, column: 1, row: row)
        event.regions = regions.ids(atColumn: 1, row: row)
        host.graph.dispatch(event)
    }
    press(0)
    press(1)
    press(1)
    #expect(trimmed(host.draw(Tappable())).first == "taps 2")
}

// MARK: Readers

@MainActor
private final class Recorder {
    var widths: [Int?] = []
}

@Test func readersKeepTheHandlersOfTheContentTheyDraw() {
    let host = Host()
    let recorder = Recorder()
    // The stack measures the reader at several widths before drawing it at one.
    let view = HStack {
        WidthReader { width in
            Text(width.map { $0 < 10 ? "narrow" : "wide enough" } ?? "wide enough")
                .onKeyPress(.up) { recorder.widths.append(width) }
        }
        Spacer()
    }
    #expect(trimmed(host.draw(view, width: 8)) == ["narrow"])
    host.press(.up)
    #expect(recorder.widths.count == 1)
    #expect(recorder.widths.first.flatMap { $0 }.map { $0 < 10 } == true, "The handler is the drawn content's")
}
