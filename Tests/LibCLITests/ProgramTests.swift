import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

private struct Counter: Program {
    func initialize() -> (Int, Command<Key>?) { (0, nil) }

    var subscriptions: [Subscription<Key>] { [.keys { $0 }] }

    func update(_ count: inout Int, _ key: Key) -> Command<Key>? {
        switch key {
        case .character("+"), .up: count += 1
        case .character("-"), .down: count -= 1
        case .character("q"), .ctrl("c"): return .quit
        default: break
        }
        return nil
    }

    func view(_ count: Int) -> String { "Count: \(count)\nq quits" }
}

/// Runs a script of commands from `initialize` and records every message.
private struct Recorder: Program {
    var start: Command<String>?
    var onMessage: @Sendable (String) -> Command<String>? = { _ in nil }
    var render: @Sendable ([String]) -> String = { $0.joined(separator: ",") }

    func initialize() -> ([String], Command<String>?) { ([], start) }

    func update(_ messages: inout [String], _ message: String) -> Command<String>? {
        messages.append(message)
        return onMessage(message)
    }

    func view(_ messages: [String]) -> String { render(messages) }
}

@Test func runsInRawModeAndRendersInline() async throws {
    let fake = TestTerminal(keys: "++\u{1B}[A-q")

    let count = try await Counter().run(fake.options)

    #expect(count == 2)
    let screen = fake.screen
    #expect(screen.visibleLines == ["Count: 2", "q quits"])
    #expect(screen.row == 2, "The cursor should end below the final frame")
    #expect(screen.isCursorVisible)
    #expect(!fake.isInKeyMode)
    #expect(!fake.isObservingSignals)
}

@Test func runsSequencesInOrderAndBatchesConcurrently() async throws {
    let fake = TestTerminal()
    let program = Recorder(start: .sequence(
        .message("a"),
        Command {
            try? await Task.sleep(for: .milliseconds(20))
            return "b"
        },
        .batch(.message("c"), nil),
        .message("d"),
        .quit
    ))

    let messages = try await program.run(fake.options)

    #expect(messages == ["a", "b", "c", "d"])
    #expect(fake.screen.visibleLines == ["a,b,c,d"])
}

@Test func mapsTicksFromChildCommands() async throws {
    let fake = TestTerminal()
    let child = Command<Int>.tick(.milliseconds(10)) { _ in 42 }
    let program = Recorder(start: child.map { "child \($0)" }, onMessage: { _ in .quit })

    let messages = try await program.run(fake.options)

    #expect(messages == ["child 42"])
}

@Test func printsAboveTheView() async throws {
    let fake = TestTerminal()
    let program = Recorder(
        start: .sequence(.message("one"), .println("log 1\nlog 2"), .message("two"), .quit),
        render: { "view: \($0.joined(separator: ","))\nfooter" }
    )

    try await program.run(fake.options)

    #expect(fake.screen.visibleLines == ["log 1", "log 2", "view: one,two", "footer"])
}

@Test func erasesLinesWhenTheViewShrinks() async throws {
    let fake = TestTerminal()
    let program = Recorder(
        start: .sequence(.message("4"), .message("1"), .message("3"), .quit),
        render: { messages in
            let count = Int(messages.last ?? "2") ?? 0
            return (1...count).map { "line \($0)" }.joined(separator: "\n")
        }
    )

    try await program.run(fake.options)

    #expect(fake.screen.visibleLines == ["line 1", "line 2", "line 3"])
}

@Test func restoresTheInlineFrameAfterTheAltScreen() async throws {
    let fake = TestTerminal()
    let program = Recorder(start: .sequence(
        .message("inline"),
        .enterAltScreen,
        .message("alt"),
        .exitAltScreen,
        .message("back"),
        .quit
    ), render: { "last: \($0.last ?? "")" })

    try await program.run(fake.options)

    let screen = fake.screen
    #expect(!screen.isAltScreen)
    #expect(screen.visibleLines == ["last: back"])
    #expect(fake.text.contains("last: alt"))
}

@Test func startsInTheAltScreenAndRestoresOnExit() async throws {
    let fake = TestTerminal()
    var options = fake.options
    options.altScreen = true

    try await Recorder(start: .sequence(.message("x"), .quit)).run(options)

    #expect(fake.text.hasPrefix(ANSI.enterAltScreen))
    #expect(!fake.screen.isAltScreen)
    #expect(fake.screen.visibleLines == [])
}

private struct SizeWatcher: Program {
    let fake: TestTerminal

    func initialize() -> ([Terminal.Size], Command<Terminal.Size>?) { ([], nil) }

    var subscriptions: [Subscription<Terminal.Size>] { [.windowSize { $0 }] }

    func update(_ sizes: inout [Terminal.Size], _ size: Terminal.Size) -> Command<Terminal.Size>? {
        let fake = fake
        sizes.append(size)
        if sizes.count == 1 {
            return Command {
                fake.resize(rows: 2, columns: 4)
                return nil
            }
        }
        return .quit
    }

    func view(_ sizes: [Terminal.Size]) -> String { "abcdefgh\n1\n2\n3" }
}

@Test func deliversWindowSizesAndFitsTheViewToTheWindow() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 24, columns: 80))

    let sizes = try await SizeWatcher(fake: fake).run(fake.options)

    #expect(sizes == [Terminal.Size(rows: 24, columns: 80), Terminal.Size(rows: 2, columns: 4)])
    // The final 2×4 frame keeps the bottom two lines; earlier 80-column frames sit above it.
    #expect(Array(fake.screen.visibleLines.suffix(2)) == ["2", "3"])
}

@Test func interruptThrowsAndRestoresTheTerminal() async {
    let fake = TestTerminal()

    await #expect(throws: ProgramError.interrupted) {
        try await Recorder(start: .interrupt).run(fake.options)
    }
    #expect(!fake.isInKeyMode)
    #expect(fake.screen.isCursorVisible)
}

@Test func ctrlCInterruptsProgramsWithoutKeySubscriptions() async {
    let fake = TestTerminal(keys: "\u{3}")

    await #expect(throws: ProgramError.interrupted) {
        try await Recorder(start: nil).run(fake.options)
    }
}

@Test func terminateSignalQuits() async throws {
    let fake = TestTerminal()
    let program = Recorder(start: Command {
        fake.raise(.terminate)
        return "raised"
    })

    let messages = try await program.run(fake.options)

    #expect(messages.allSatisfy { $0 == "raised" })
}

@Test func endOfInputQuits() async throws {
    let fake = TestTerminal(keys: "+")
    fake.closeInput()

    let count = try await Counter().run(fake.options)

    #expect(count == 1, "Input before the end should still be delivered")
    #expect(!fake.isInKeyMode)
}

private struct Streaming: Program {
    struct Failure: Error {}
    let fails: Bool

    func initialize() -> (Int, Command<Int>?) { (0, nil) }

    var subscriptions: [Subscription<Int>] {
        let fails = fails
        return [Subscription<Int> { send in
            send(1)
            send(2)
            if fails { throw Failure() }
        }.map { $0 * 10 }]
    }

    func update(_ total: inout Int, _ value: Int) -> Command<Int>? {
        total += value
        return total == 30 && !fails ? .quit : nil
    }

    func view(_ total: Int) -> String { "\(total)" }
}

@Test func subscriptionsSendMessages() async throws {
    let fake = TestTerminal()
    #expect(try await Streaming(fails: false).run(fake.options) == 30)
}

@Test func subscriptionFailureStopsTheProgram() async {
    let fake = TestTerminal()
    await #expect(throws: Streaming.Failure.self) {
        try await Streaming(fails: true).run(fake.options)
    }
    #expect(!fake.isInKeyMode)
    #expect(fake.screen.isCursorVisible)
}

@Test func throttlesRendersButShowsTheFinalFrame() async throws {
    let fake = TestTerminal(keys: String(repeating: "+", count: 200) + "q")
    var options = fake.options
    options.framesPerSecond = 60

    let count = try await Counter().run(options)

    #expect(count == 200)
    #expect(fake.screen.visibleLines == ["Count: 200", "q quits"])
    let frames = fake.text.components(separatedBy: "Count:").count - 1
    #expect(frames < 200)
}

@Test func writesControlSequencesOutsideTheView() async throws {
    let fake = TestTerminal()
    let upload = "\u{1B}_Ga=T,q=2;AAAA\u{1B}\\"
    let program = Recorder(start: .sequence(.message("a"), .writeControlSequence(upload), .message("b"), .quit))

    _ = try await program.run(fake.options)

    #expect(fake.text.components(separatedBy: upload).count == 2, "The sequence is written exactly once")
    #expect(fake.screen.visibleLines == ["a,b"])
}

@Test func convertsViewColorsToTheTerminalsProfile() async throws {
    let red = "\u{1B}[1;38;2;255;0;0mred\u{1B}[0m"
    for (profile, expected) in [
        (ColorProfile.trueColor, red),
        (.ansi256, "\u{1B}[1;38;5;196mred\u{1B}[0m"),
        (.ansi16, "\u{1B}[1;91mred\u{1B}[0m"),
        (.noColor, "\u{1B}[1mred\u{1B}[0m"),
    ] {
        let fake = TestTerminal()
        var options = fake.options
        options.colorProfile = profile
        _ = try await Recorder(start: .sequence(.message("x"), .quit), render: { _ in red }).run(options)

        #expect(fake.text.contains(expected), "\(profile)")
        #expect(fake.screen.visibleLines == ["red"])
    }
}

/// A view-based program: a title, a spacer, and a footer.
private struct Framed: Program {
    var altScreen: Bool
    func initialize() -> (Int, Command<Int>?) { (0, .sequence(.message(1), .quit)) }
    func update(_ model: inout Int, _ message: Int) -> Command<Int>? {
        model = message
        return nil
    }
    func view(_ model: Int) -> some View {
        VStack(alignment: .leading) {
            Text("Title \(model)").bold()
            Spacer()
            HStack {
                Text("left")
                Spacer()
                Text("right")
            }
        }
    }
}

@Test func viewsFillTheAlternateScreen() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 5, columns: 20))
    var options = fake.options
    options.altScreen = true

    _ = try await fake.run(Framed(altScreen: true), options: options)

    // The final frame is drawn before leaving the alternate screen.
    let output = fake.text
    var screen = Screen()
    screen.feed(String(output[..<output.range(of: "\u{1B}[?1049l")!.lowerBound]))
    #expect(screen.lines == ["Title 1             ", "                    ", "                    ", "                    ", "left           right"])
}

@Test func inlineViewsTakeOnlyTheHeightTheyNeed() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 24, columns: 20))
    _ = try await fake.run(Framed(altScreen: false))
    #expect(fake.screen.visibleLines == ["Title 1", "left           right"])
}

/// Records the size its model had each time it was drawn.
private struct FirstFrame: Program {
    let drawn: Locked<[Terminal.Size?]>

    func initialize() -> (Terminal.Size?, Command<Terminal.Size>?) { (nil, nil) }

    var subscriptions: [Subscription<Terminal.Size>] { [.windowSize { $0 }] }

    func update(_ size: inout Terminal.Size?, _ message: Terminal.Size) -> Command<Terminal.Size>? {
        size = message
        return .quit
    }

    func view(_ size: Terminal.Size?) -> String {
        drawn.withLock { $0.append(size) }
        return "frame"
    }
}

@Test func theStartingSizeArrivesBeforeTheFirstFrame() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 7, columns: 30))
    let drawn = Locked<[Terminal.Size?]>([])

    _ = try await FirstFrame(drawn: drawn).run(fake.options)

    #expect(drawn.current.first == Terminal.Size(rows: 7, columns: 30), "No frame is drawn without the window's size")
}
