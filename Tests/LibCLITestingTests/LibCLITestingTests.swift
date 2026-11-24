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

private struct Counter: Program {
    var subscriptions: [Subscription<Key>] { [.keys { $0 }] }
    func initialize() -> (Int, Command<Key>?) { (0, nil) }
    func update(_ count: inout Int, _ key: Key) -> Command<Key>? {
        switch key {
        case .up: count += 1
        case .character("q"): return .quit
        default: break
        }
        return nil
    }
    func view(_ count: Int) -> String { "Count: \(count)" }
}

@Test func runDrivesAProgramWithAScript() async throws {
    let terminal = TestTerminal()

    let count = try await terminal.run(Counter()) { terminal in
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.up, .up)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("q"))
    }

    #expect(count == 2)
    #expect(terminal.screen.text == "Count: 2")
    #expect(!terminal.isInKeyMode, "Raw mode is restored")
}

@Test func failedWaitsStopTheProgramAndReportTheScreen() async {
    let terminal = TestTerminal()
    do {
        _ = try await terminal.run(Counter()) { terminal in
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

@Test func programsThatNeverExitAreStopped() async {
    let terminal = TestTerminal()
    await #expect(throws: TestTerminal.DidNotExit.self) {
        _ = try await terminal.run(Counter(), timeout: .milliseconds(100))
    }
}

@Test func answersQueriesLikeARealTerminal() async throws {
    struct Asker: Program {
        func initialize() -> ([String], Command<String>?) {
            ([], .sequence(
                .query(.kittyGraphics) { "kitty \($0 != nil)" },
                .query(.backgroundColor) { reply in
                    if case .color(_, let color) = reply { "background \(color)" } else { "background none" }
                },
                .quit
            ))
        }
        func update(_ model: inout [String], _ message: String) -> Command<String>? {
            model.append(message)
            return nil
        }
        func view(_ model: [String]) -> String { model.joined(separator: ", ") }
    }

    let supported = try await TestTerminal(answers: [.kittyGraphicsSupported, .backgroundColor("1e1e2e"), .deviceAttributes]).run(Asker())
    #expect(supported == ["kitty true", "background rgb(red: 30, green: 30, blue: 46)"])

    let plain = try await TestTerminal().run(Asker())
    #expect(plain == ["kitty false", "background none"], "Only device attributes: everything else is unsupported")
}

@Test func resizingTellsTheProgram() async throws {
    struct Sizes: Program {
        var subscriptions: [Subscription<Terminal.Size>] { [.windowSize { $0 }] }
        func initialize() -> ([Terminal.Size], Command<Terminal.Size>?) { ([], nil) }
        func update(_ sizes: inout [Terminal.Size], _ size: Terminal.Size) -> Command<Terminal.Size>? {
            sizes.append(size)
            return sizes.count == 2 ? .quit : nil
        }
        func view(_ sizes: [Terminal.Size]) -> String { sizes.last.map { "\($0.columns)x\($0.rows)" } ?? "" }
    }

    let terminal = TestTerminal(size: .init(rows: 10, columns: 40))
    let sizes = try await terminal.run(Sizes()) { terminal in
        try await terminal.waitFor(text: "40x10")
        terminal.resize(rows: 5, columns: 20)
    }
    #expect(sizes == [.init(rows: 10, columns: 40), .init(rows: 5, columns: 20)])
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
private struct Greeter: MainProgram {
    @Argument var name = "world"
    @Flag var loud = false

    var options: ProgramOptions { ProgramOptions(altScreen: true) }

    var subscriptions: [Subscription<Key>] { [.keys { $0 }] }
    func initialize() -> (String, Command<Key>?) { ("Hello, \(name)" + (loud ? "!" : "."), nil) }
    func update(_ model: inout String, _ key: Key) -> Command<Key>? { .quit }
    func view(_ model: String) -> String { model }
}

@Test func runsAMainProgramFromArguments() async throws {
    let terminal = TestTerminal()
    let greeting = try await terminal.run(Greeter.self, arguments: ["Ada", "--loud"]) { terminal in
        let screen = try await terminal.waitFor(text: "Hello, Ada!")
        #expect(screen.isAltScreen, "It runs with the options the program chooses")
        terminal.press(.enter)
    }
    #expect(greeting == "Hello, Ada!")

    let byDefault = try await TestTerminal().run(Greeter.self) { terminal in
        try await terminal.waitFor(text: "Hello, world.")
        terminal.press(.enter)
    }
    #expect(byDefault == "Hello, world.", "Defaults come from parsing no arguments")

    await #expect(throws: (any Error).self) {
        try await TestTerminal().run(Greeter.self, arguments: ["--nope"])
    }
}

// MARK: Inspecting commands

@Test func commandsListTheirControlSequencesAndQueriesInOrder() {
    let command: Command<String>? = .batch(
        .writeControlSequence("a"),
        .sequence(.query(.backgroundColor) { _ in nil }, .writeControlSequence("b")),
        .message("ignored"),
        .query(.kittyGraphics) { _ in nil }
    )
    #expect(command.controlSequences == ["a", "b"])
    #expect(command.queries == [.backgroundColor, .kittyGraphics])

    let none: Command<String>? = nil
    #expect(none.controlSequences.isEmpty && none.queries.isEmpty && !none.quits)
}

@Test func commandsTellWhetherTheyQuit() {
    #expect(Command<String>.quit.quits)
    #expect(Command<String>.sequence(.message("bye"), .quit).quits, "Quitting after other commands")
    #expect(Command<String>.exit(2, message: "no").exit == Exit(2, message: "no"))
    #expect(Command<String>.exit(2).quits)
    #expect(!Command<String>.message("stay").quits)
    #expect(Command<String>.quit.exit == nil)
}

@Test func commandsRunTheirWorkInOrder() async {
    let command: Command<String>? = .sequence(
        .message("one"),
        .batch(Command { "two" }, Command { nil }, .quit),
        Command { "three" }
    )
    #expect(await command.messages() == ["one", "two", "three"])
    #expect(await Command<String>.message("only").messages() == ["only"])
}
