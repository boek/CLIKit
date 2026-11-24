import Foundation
import LibCLI
import LibCLITesting
@testable import LibTerminal
import Testing

// MARK: Encoding

@Test func keysRoundTripThroughTheDecoder() {
    let keys: [Key] = [
        .character("a"), .character("Z"), .character(" "), .character("é"), .character("🙂"),
        .ctrl("a"), .ctrl("c"), .ctrl("z"), .ctrl(" "), .alt("x"), Key(.character("q"), modifiers: [.alt, .control]),
        .enter, .tab, Key(.tab, modifiers: .shift), .backspace, Key(.backspace, modifiers: .alt), Key(.enter, modifiers: .alt),
        .up, .down, .left, .right, Key(.up, modifiers: .control), Key(.right, modifiers: [.shift, .alt]),
        .home, .end, .pageUp, .pageDown, .insert, .delete, Key(.delete, modifiers: .alt),
        .function(1), .function(4), .function(5), .function(12), Key(.function(3), modifiers: .shift),
        Key(.character("1"), modifiers: .control),
    ]
    for key in keys {
        var decoder = KeyDecoder()
        let decoded = decoder.decode(Array(key.inputSequence.utf8)) + decoder.flush()
        #expect(decoded == [key], "\(key)")
    }
}

@Test func mouseEventsRoundTripThroughTheDecoder() {
    let events = [
        MouseEvent(.press, .left, column: 0, row: 0),
        MouseEvent(.release, .right, column: 120, row: 40),
        MouseEvent(.motion, .none, column: 3, row: 4, modifiers: [.shift, .control]),
        MouseEvent(.press, .wheelDown, column: 9, row: 2, modifiers: .alt),
        MouseEvent(.press, .forward, column: 1, row: 1),
    ]
    for event in events {
        var decoder = InputDecoder()
        #expect(decoder.decode(Array(event.inputSequence.utf8)) == [.mouse(event)])
    }
}

// MARK: Screen

@Test func screenDrawsTextAndCursorMovement() {
    var screen = Screen("hello\r\nworld")
    #expect(screen.visibleLines == ["hello", "world"])
    #expect(screen.row == 1 && screen.column == 5)

    screen.feed("\u{1B}[1A\r\u{1B}[2CY\u{1B}[K")
    #expect(screen.visibleLines == ["heY", "world"])
    screen.feed("\u{1B}[2;3HZ")
    #expect(screen.visibleLines == ["heY", "woZld"])
    screen.feed("\u{1B}[2J\u{1B}[H")
    #expect(screen.visibleLines.isEmpty)
}

@Test func screenIgnoresStylesAndStrings() {
    let screen = Screen("\u{1B}[1;38;5;204mbold\u{1B}[0m \u{1B}]2;title\u{07}\u{1B}_Ga=T;AAAA\u{1B}\\\u{1B}P+q\u{1B}\\ok")
    #expect(screen.text == "bold ok")
}

@Test func screenHandlesWideCharactersAndCombiningMarks() {
    let screen = Screen("日本\r\u{1B}[2Cx\u{1B}[Ke\u{301}")
    #expect(screen.visibleLines == ["日xé"])
}

@Test func screenTracksTheAlternateScreenAndCursor() {
    var screen = Screen("main")
    screen.feed("\u{1B}[?1049h\u{1B}[?25lalt")
    #expect(screen.isAltScreen && !screen.isCursorVisible)
    #expect(screen.text == "alt")
    screen.feed("\u{1B}[?1049l\u{1B}[?25h")
    #expect(!screen.isAltScreen && screen.isCursorVisible)
    #expect(screen.text == "main")
}

// MARK: TestTerminal

private struct Counter: View {
    @State private var count = 0
    @Environment(\.quit) private var quit
    var body: some View {
        "Count: \(count)"
            .onKeyPress(.up) { count += 1 }
            .onKeyPress(.character("q")) { quit() }
    }
}

@Test func runDrivesAViewWithAScript() async throws {
    let terminal = TestTerminal()

    try await terminal.run(Counter()) { terminal in
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.up, .up)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("q"))
    }

    #expect(terminal.screen.text == "Count: 2")
    #expect(!terminal.isInKeyMode, "Raw mode is restored")
}

@Test func failedWaitsStopTheAppAndReportTheScreen() async {
    let terminal = TestTerminal()
    do {
        try await terminal.run(Counter()) { terminal in
            try await terminal.waitFor(text: "Count: 5", timeout: .milliseconds(50))
        }
        Issue.record("Expected a timeout")
    } catch let timeout as TestTerminal.Timeout {
        #expect(timeout.description.contains("“Count: 5”"))
        #expect(timeout.description.hasSuffix("Count: 0"))
    } catch {
        Issue.record("Unexpected error \(error)")
    }
}

@Test func appsThatNeverExitAreStopped() async {
    let terminal = TestTerminal()
    await #expect(throws: TestTerminal.DidNotExit.self) {
        try await terminal.run(Counter(), timeout: .milliseconds(100))
    }
}

private struct Asker: View {
    @State private var answers: [String] = []
    @Environment(\.terminal) private var terminal
    @Environment(\.quit) private var quit

    var body: some View {
        answers.joined(separator: ", ")
            .task {
                answers.append("kitty \(await terminal.query(.kittyGraphics) != nil)")
                if case .color(_, let color) = await terminal.query(.backgroundColor) {
                    answers.append("background \(color)")
                } else {
                    answers.append("background none")
                }
                quit()
            }
    }
}

@Test func answersQueriesLikeARealTerminal() async throws {
    let supported = TestTerminal(answers: [.kittyGraphicsSupported, .backgroundColor("1e1e2e"), .deviceAttributes])
    try await supported.run(Asker())
    #expect(supported.screen.text == "kitty true, background rgb(red: 30, green: 30, blue: 46)")

    let plain = TestTerminal()
    try await plain.run(Asker())
    #expect(plain.screen.text == "kitty false, background none", "Only device attributes: everything else is unsupported")
}

private struct Sizes: View {
    @Environment(\.windowSize) private var size
    @Environment(\.quit) private var quit
    var body: some View {
        "\(size.columns)x\(size.rows)"
            .onChange(of: size) { quit() }
    }
}

@Test func resizingTellsTheViews() async throws {
    let terminal = TestTerminal(size: .init(rows: 10, columns: 40))
    try await terminal.run(Sizes()) { terminal in
        try await terminal.waitFor(text: "40x10")
        terminal.resize(rows: 5, columns: 20)
    }
    #expect(terminal.screen.text == "20x5")
}

// MARK: Snapshots

@Test func snapshotsRecordThenCompare() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("snapshots-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    var snapshots = Snapshots(directory: directory)
    snapshots.isRecording = false

    guard case .recorded(let path) = try snapshots.verify("one\ntwo", named: "screen") else {
        Issue.record("Expected the first run to record")
        return
    }
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "one\ntwo\n")
    #expect(try snapshots.verify("one\ntwo", named: "screen") == .matched)

    let mismatch = try snapshots.verify("one\nthree", named: "screen")
    #expect(mismatch == .mismatched(path: path, expected: "one\ntwo", actual: "one\nthree"))
    #expect(mismatch.description.hasSuffix("  one\n- two\n+ three"))

    snapshots.isRecording = true
    #expect(try snapshots.verify("one\nthree", named: "screen") == .recorded(path))
    snapshots.isRecording = false
    #expect(try snapshots.verify("one\nthree", named: "screen") == .matched)
}

@Test func snapshotsLiveBesideTheTestFile() {
    let snapshots = Snapshots(file: "/project/Tests/AppTests/ScreenTests.swift")
    #expect(snapshots.directory.path == "/project/Tests/AppTests/__Snapshots__/ScreenTests")
}

/// Greets a name from the command line.
private struct Greeter: App {
    @Argument var name = "world"
    @Flag var loud = false

    var body: some Scene {
        Window { Greeting(text: "Hello, \(name)" + (loud ? "!" : ".")) }
            .presentation(.fullScreen)
    }
}

private struct Greeting: View {
    let text: String
    @Environment(\.quit) private var quit
    var body: some View {
        text.onKeyPress { _ in
            quit()
            return .handled
        }
    }
}

@Test func runsAnAppFromArguments() async throws {
    let terminal = TestTerminal()
    try await terminal.run(Greeter.self, arguments: ["Ada", "--loud"]) { terminal in
        let screen = try await terminal.waitFor(text: "Hello, Ada!")
        #expect(screen.isAltScreen, "It runs the scene the app describes")
        terminal.press(.enter)
    }

    try await TestTerminal().run(Greeter.self) { terminal in
        try await terminal.waitFor(text: "Hello, world.")
        terminal.press(.enter)
    }

    await #expect(throws: (any Error).self) {
        try await TestTerminal().run(Greeter.self, arguments: ["--nope"])
    }
}
