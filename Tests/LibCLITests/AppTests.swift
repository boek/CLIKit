import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Observation
import Testing

/// Things a test's views saw, in order.
@MainActor
final class Log {
    var entries: [String] = []
    func callAsFunction(_ entry: String) { entries.append(entry) }
}

private struct Counter: View {
    @State private var count = 0
    @Environment(\.quit) private var quit

    var body: some View {
        "Count: \(count)\nq quits"
            .onKeyPress(keys: [.character("+"), .up]) { _ in count += 1; return .handled }
            .onKeyPress(keys: [.character("-"), .down]) { _ in count -= 1; return .handled }
            .onKeyPress(.character("q")) { quit() }
    }
}

@Test func runsInRawModeAndRendersInline() async throws {
    let fake = TestTerminal(keys: "++\u{1B}[A-q")

    try await fake.run(Counter())

    let screen = fake.screen
    #expect(screen.visibleLines == ["Count: 2", "q quits"])
    #expect(screen.row == 2, "The cursor should end below the final frame")
    #expect(screen.isCursorVisible)
    #expect(!fake.isInKeyMode)
    #expect(!fake.isObservingSignals)
}

/// Runs `steps` in a task once the view appears, drawing `lines` after each change.
private struct Scripted: View {
    let steps: @MainActor (_ lines: Binding<[String]>, _ environment: Actions) async -> Void
    @State private var lines: [String] = []
    @Environment(\.quit) private var quit
    @Environment(\.exit) private var exit
    @Environment(\.interrupt) private var interrupt
    @Environment(\.terminal) private var terminal

    struct Actions {
        let quit: QuitAction
        let exit: ExitAction
        let interrupt: InterruptAction
        let terminal: TerminalActions
    }

    var body: some View {
        lines.joined(separator: "\n")
            .task { await steps($lines, Actions(quit: quit, exit: exit, interrupt: interrupt, terminal: terminal)) }
    }
}

/// Lets the runtime draw a frame.
private func settle() async {
    try? await Task.sleep(for: .milliseconds(20))
}

@Test func tasksChangeStateAndEachChangeDraws() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, actions in
        lines.wrappedValue.append("a")
        try? await Task.sleep(for: .milliseconds(20))
        lines.wrappedValue.append("b")
        actions.quit()
    })
    #expect(fake.screen.visibleLines == ["a", "b"])
}

@Test func printsAboveTheView() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, actions in
        lines.wrappedValue = ["view: one", "footer"]
        actions.terminal.println("log 1\nlog 2")
        lines.wrappedValue = ["view: one,two", "footer"]
        actions.quit()
    })
    #expect(fake.screen.visibleLines == ["log 1", "log 2", "view: one,two", "footer"])
}

@Test func erasesLinesWhenTheViewShrinks() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, actions in
        for count in [4, 1, 3] {
            lines.wrappedValue = (1...count).map { "line \($0)" }
            await settle()
        }
        actions.quit()
    })
    #expect(fake.screen.visibleLines == ["line 1", "line 2", "line 3"])
}

@Test func restoresTheInlineFrameAfterTheFullScreen() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, actions in
        lines.wrappedValue = ["last: inline"]
        await settle()
        actions.terminal.enterFullScreen()
        lines.wrappedValue = ["last: alt"]
        await settle()
        actions.terminal.exitFullScreen()
        lines.wrappedValue = ["last: back"]
        actions.quit()
    })
    let screen = fake.screen
    #expect(!screen.isAltScreen)
    #expect(screen.visibleLines == ["last: back"])
    #expect(fake.text.contains("last: alt"))
}

@Test func startsFullScreenAndRestoresOnExit() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, actions in
        lines.wrappedValue = ["x"]
        actions.quit()
    }, presentation: .fullScreen)
    #expect(fake.text.hasPrefix(ANSI.enterAltScreen))
    #expect(!fake.screen.isAltScreen)
    #expect(fake.screen.visibleLines == [])
}

private struct SizeWatcher: View {
    let fake: TestTerminal
    let log: Log
    @Environment(\.windowSize) private var size
    @Environment(\.quit) private var quit

    var body: some View {
        "abcdefgh\n1\n2\n3"
            .onChange(of: size, initial: true) {
                log("\(size.columns)×\(size.rows)")
                if size.rows == 2 { quit() } else { fake.resize(rows: 2, columns: 4) }
            }
    }
}

@Test func viewsReadTheWindowSizeAndFitTheWindow() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 24, columns: 80))
    let log = Log()
    try await fake.run(SizeWatcher(fake: fake, log: log))
    #expect(log.entries == ["80×24", "4×2"])
    // The final 2×4 frame keeps the bottom two lines; earlier 80-column frames sit above it.
    // The fake terminal keeps what was past the new width, which a real one drops.
    let bottom = fake.screen.visibleLines.suffix(2).map { $0.prefix(4).trimmingCharacters(in: .whitespaces) }
    #expect(bottom == ["2", "3"])
}

private struct FirstFrame: View {
    let log: Log
    @Environment(\.windowSize) private var size
    @Environment(\.quit) private var quit

    var body: some View {
        log("\(size.columns)×\(size.rows)")
        return "frame".task { quit() }
    }
}

@Test func theStartingSizeArrivesBeforeTheFirstFrame() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 7, columns: 30))
    let log = Log()
    try await fake.run(FirstFrame(log: log))
    #expect(log.entries.first == "30×7", "No frame is drawn without the window's size")
}

@Test func windowSizesFallBackTo80By24() async throws {
    let fake = TestTerminal(size: .init(rows: 0, columns: 0))
    let log = Log()
    try await fake.run(FirstFrame(log: log))
    #expect(log.entries.first == "80×24", "A terminal that reports no size gets the usual default")
}

// MARK: Ending

@Test func interruptThrowsAndRestoresTheTerminal() async {
    let fake = TestTerminal()
    await #expect(throws: AppError.interrupted) {
        try await fake.run(Scripted { _, actions in actions.interrupt() })
    }
    #expect(!fake.isInKeyMode)
    #expect(fake.screen.isCursorVisible)
}

@Test func ctrlCThatNothingUsesInterrupts() async {
    let fake = TestTerminal(keys: "\u{3}")
    await #expect(throws: AppError.interrupted) {
        try await fake.run(Text("no keys"))
    }
}

@Test func ctrlCCanBeHandled() async throws {
    let fake = TestTerminal(keys: "\u{3}")
    try await fake.run(QuitOnCtrlC())
}

private struct QuitOnCtrlC: View {
    @Environment(\.quit) private var quit
    var body: some View {
        Text("handles ctrl-c").onKeyPress(.ctrl("c")) { quit() }
    }
}

@Test func exitEndsWithItsStatusAndMessage() async {
    let fake = TestTerminal()
    await #expect(throws: Exit(3, message: "bye")) {
        try await fake.run(Scripted { _, actions in actions.exit(3, message: "bye") })
    }
}

@Test func terminateSignalQuits() async throws {
    let fake = TestTerminal()
    try await fake.run(Scripted { lines, _ in
        lines.wrappedValue = ["raised"]
        fake.raise(.terminate)
    })
    #expect(fake.screen.visibleLines == ["raised"])
}

@Test func endOfInputQuits() async throws {
    let fake = TestTerminal(keys: "+")
    fake.closeInput()

    try await fake.run(Counter())

    #expect(fake.screen.visibleLines.first == "Count: 1", "Input before the end should still be delivered")
    #expect(!fake.isInKeyMode)
}

@Test func tasksAreCancelledWhenTheAppEnds() async throws {
    let fake = TestTerminal()
    let log = Log()
    try await fake.run(Scripted { _, actions in
        log("started")
        actions.quit()
        do {
            try await Task.sleep(for: .seconds(60))
        } catch {
            log("cancelled")
        }
    })
    for _ in 0..<100 where log.entries.count < 2 { await settle() }
    #expect(log.entries == ["started", "cancelled"])
}

// MARK: Drawing

@Test func throttlesRendersButShowsTheFinalFrame() async throws {
    let fake = TestTerminal(keys: String(repeating: "+", count: 200) + "q")

    try await Window { Counter() }.framesPerSecond(60).colorProfile(.trueColor).run(on: fake.terminal)

    #expect(fake.screen.visibleLines == ["Count: 200", "q quits"])
    let frames = fake.text.components(separatedBy: "Count:").count - 1
    #expect(frames < 200)
}

@Test func writesControlSequencesOutsideTheView() async throws {
    let fake = TestTerminal()
    let upload = "\u{1B}_Ga=T,q=2;AAAA\u{1B}\\"
    try await fake.run(Scripted { lines, actions in
        lines.wrappedValue = ["a"]
        actions.terminal.writeControlSequence(upload)
        lines.wrappedValue = ["a,b"]
        actions.quit()
    })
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
        let scene = Window { Scripted { lines, actions in
            lines.wrappedValue = [red]
            actions.quit()
        } }
        try await scene.framesPerSecond(0).colorProfile(profile).run(on: fake.terminal)

        #expect(fake.text.contains(expected), "\(profile)")
        #expect(fake.screen.visibleLines == ["red"])
    }
}

/// A title, a spacer, and a footer.
private struct Framed: View {
    @Environment(\.quit) private var quit
    var body: some View {
        VStack(alignment: .leading) {
            Text("Title 1").bold()
            Spacer()
            HStack {
                Text("left")
                Spacer()
                Text("right")
            }
        }
        .task { quit() }
    }
}

@Test func viewsFillTheFullScreen() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 5, columns: 20))

    try await fake.run(Framed(), presentation: .fullScreen)

    // The final frame is drawn before leaving the alternate screen.
    let output = fake.text
    var screen = Screen()
    screen.feed(String(output[..<output.range(of: "\u{1B}[?1049l")!.lowerBound]))
    #expect(screen.lines == ["Title 1             ", "                    ", "                    ", "                    ", "left           right"])
}

@Test func inlineViewsTakeOnlyTheHeightTheyNeed() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 24, columns: 20))
    try await fake.run(Framed())
    #expect(fake.screen.visibleLines == ["Title 1", "left           right"])
}

@Observable
@MainActor
private final class Library {
    var albums = 1
}

private struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(\.quit) private var quit
    var body: some View {
        Text("albums: \(library.albums)").onKeyPress(.character("q")) { quit() }
    }
}

@Test func changesToObservableObjectsRedraw() async throws {
    let fake = TestTerminal()
    let library = Library()
    try await fake.run(LibraryView().environment(library)) { terminal in
        try await terminal.waitFor(text: "albums: 1")
        await MainActor.run { library.albums = 5 }
        try await terminal.waitFor(text: "albums: 5")
        terminal.press(.character("q"))
    }
}

// MARK: Pastes

private struct Probe: View {
    let log: Log
    var handlesPaste = true
    @Environment(\.quit) private var quit

    var body: some View {
        let view = Text("probe")
            .onKeyPress { key in
                log("key \(key)")
                if key == .character("q") { quit() }
                return .handled
            }
        if handlesPaste {
            view.onPaste { log("paste \($0)") }
        } else {
            view
        }
    }
}

@Test func pastesArriveWhole() async throws {
    let fake = TestTerminal(answers: [])
    fake.type("a\u{1B}[200~two\nlines\u{1B}[201~q")
    let log = Log()

    try await fake.run(Probe(log: log))

    #expect(log.entries == ["key a", "paste two\nlines", "key q"])
    let output = fake.text
    #expect(output.contains(ANSI.enableBracketedPaste))
    #expect(output.range(of: ANSI.disableBracketedPaste)!.lowerBound > output.range(of: ANSI.enableBracketedPaste)!.lowerBound,
            "Turned off again on exit")
}

@Test func pastesTypeKeysWithoutAPasteHandler() async throws {
    let fake = TestTerminal(answers: [])
    fake.type("\u{1B}[200~hi\nq\u{1B}[201~")
    let log = Log()

    try await fake.run(Probe(log: log, handlesPaste: false))

    #expect(log.entries == ["key h", "key i", "key enter", "key q"])
}

@Test func bracketedPasteCanBeTurnedOff() async throws {
    let fake = TestTerminal(answers: [])
    fake.type("q")
    try await Window { Probe(log: Log()) }.bracketedPaste(false).framesPerSecond(0).run(on: fake.terminal)
    #expect(!fake.text.contains(ANSI.enableBracketedPaste))
}

// MARK: Mouse

private struct MouseProbe: View {
    let log: Log
    @Environment(\.quit) private var quit
    @Environment(\.terminal) private var terminal

    var body: some View {
        Text("mouse")
            .onMouse(.window) { event in
                log("\(event.action) \(event.button) \(event.column),\(event.row)")
                if event.button == .wheelDown { quit() }
            }
    }
}

@Test func mouseTrackingIsEnabledReportedAndRestored() async throws {
    let fake = TestTerminal(answers: [])
    fake.type("\u{1B}[<0;5;3M\u{1B}[<65;5;3M")
    let log = Log()

    try await fake.run(MouseProbe(log: log), mouse: .clicks)

    #expect(log.entries == ["press left 4,2", "press wheelDown 4,2"])
    let output = fake.text
    #expect(output.contains("\u{1B}[?1000h\u{1B}[?1006h"))
    #expect(output.contains(ANSI.disableMouse), "Tracking is turned off on exit")
    #expect(output.range(of: ANSI.disableMouse)!.lowerBound > output.range(of: "\u{1B}[?1000h")!.lowerBound)
}

@Test func mouseTrackingCanChangeWhileRunning() async throws {
    let fake = TestTerminal(answers: [])
    try await fake.run(Scripted { _, actions in
        actions.terminal.setMouseTracking(.allMotion)
        actions.quit()
    })
    #expect(fake.text.contains(ANSI.disableMouse + "\u{1B}[?1003h\u{1B}[?1006h"))
}

/// Records the regions under each click and which tap handlers ran. A popup covers the right half
/// of the first row.
private struct Clicker: View {
    let log: Log
    @State private var clicks = 0
    @Environment(\.quit) private var quit

    var body: some View {
        VStack(alignment: .leading) {
            Text("left right").mouseRegion("first")
            Text("second").onTapGesture { log("tapped second") }.padding(.leading, 2)
            Text("clicks: \(clicks)")
        }
        .overlay(alignment: .topTrailing) { Text("POP").onTapGesture { log("tapped popup") } }
        .mouseRegion("screen")
        .onMouse(.window) { event in
            guard event.action == .press else { return }
            log(event.regions.compactMap { $0.value as? String }.joined(separator: ","))
            clicks += 1
        }
        .onKeyPress(.character("q")) { quit() }
    }
}

@Test func mouseEventsReachTheViewsDrawnUnderThem() async throws {
    let fake = TestTerminal(size: .init(rows: 5, columns: 20), answers: [])
    let log = Log()
    try await fake.run(Clicker(log: log), presentation: .fullScreen, mouse: .clicks) { terminal in
        try await terminal.waitFor(text: "clicks: 0")
        terminal.click(column: 0, row: 0)
        terminal.click(column: 3, row: 1)
        terminal.click(column: 0, row: 1)
        terminal.click(column: 9, row: 0)
        terminal.click(column: 15, row: 4)
        try await terminal.waitFor(text: "clicks: 5")
        terminal.press(.character("q"))
    }
    #expect(log.entries == [
        "first,screen",
        "tapped second", "screen",
        "screen",
        "tapped popup", "screen",
        "",
    ])
}

// MARK: Focus

private struct FocusProbe: View {
    let log: Log
    @Environment(\.isWindowFocused) private var isFocused
    @Environment(\.quit) private var quit

    var body: some View {
        Text(isFocused ? "focused" : "unfocused")
            .onChange(of: isFocused) { log("focused \(isFocused)") }
            .onKeyPress(.character("q")) { quit() }
    }
}

@Test func windowFocusIsReported() async throws {
    let fake = TestTerminal(answers: [])
    let log = Log()
    try await fake.run(Window { FocusProbe(log: log) }.reportsFocus()) { terminal in
        try await terminal.waitFor(text: "focused")
        terminal.type("\u{1B}[O")
        try await terminal.waitFor(text: "unfocused")
        terminal.type("\u{1B}[I")
        try await terminal.waitFor("focused again") { !$0.contains("unfocused") }
        terminal.press(.character("q"))
    }
    #expect(log.entries == ["focused false", "focused true"])
    #expect(fake.text.contains("\u{1B}[?1004h"))
}

// MARK: Queries

private let kittyOK = "\u{1B}_Gi=31;OK\u{1B}\\"
private let attributes = "\u{1B}[?62;22c"

private func ask(_ query: TerminalQuery, timeout: Duration = .seconds(1), on fake: TestTerminal) async throws -> String {
    let log = Log()
    try await fake.run(Scripted { _, actions in
        let reply = await actions.terminal.query(query, timeout: timeout)
        log("answer \(String(describing: reply))")
        actions.quit()
    })
    return log.entries.joined()
}

@Test func queriesReturnTheTerminalsAnswer() async throws {
    let fake = TestTerminal(answers: [.init(request: TerminalQuery.kittyGraphics.request, reply: kittyOK + attributes)])
    let answer = try await ask(.kittyGraphics, on: fake)
    #expect(answer == "answer Optional(LibTerminal.TerminalReply.kittyGraphics(imageID: Optional(31), message: \"OK\"))")
    #expect(fake.text.contains(TerminalQuery.kittyGraphics.request + ANSI.requestDeviceAttributes),
            "Each query is followed by the device attributes sentinel")
}

@Test func unsupportedQueriesResolveAtTheSentinelNotTheTimeout() async throws {
    // This terminal ignores the kitty query and answers only device attributes.
    let fake = TestTerminal(answers: [.init(request: ANSI.requestDeviceAttributes, reply: attributes)])
    let clock = ContinuousClock()
    let started = clock.now
    let answer = try await ask(.kittyGraphics, timeout: .seconds(30), on: fake)
    #expect(answer == "answer nil")
    #expect(clock.now - started < .seconds(5))
}

@Test func queriesTimeOutWhenTheTerminalIsSilent() async throws {
    let answer = try await ask(.backgroundColor, timeout: .milliseconds(100), on: TestTerminal(answers: []))
    #expect(answer == "answer nil")
}

@Test func deviceAttributesAreTheirOwnAnswer() async throws {
    let fake = TestTerminal(answers: [.init(request: ANSI.requestDeviceAttributes, reply: attributes)])
    let answer = try await ask(.deviceAttributes, on: fake)
    #expect(answer == "answer Optional(LibTerminal.TerminalReply.deviceAttributes([62, 22]))")
    #expect(!fake.text.contains(ANSI.requestDeviceAttributes + ANSI.requestDeviceAttributes), "No extra sentinel")
}

@Test func queriesInFlightDontKeepTheAppRunning() async throws {
    let fake = TestTerminal(answers: [])
    let clock = ContinuousClock()
    let started = clock.now
    try await fake.run(Scripted { _, actions in
        actions.quit()
        _ = await actions.terminal.query(.backgroundColor, timeout: .seconds(60))
    })
    #expect(clock.now - started < .seconds(5))
}

// MARK: Tracing

@Test func traceReportsInputActionsAndFrames() async throws {
    let fake = TestTerminal(keys: "+q")
    let events = Locked<[String]>([])
    let scene = Window { Counter() }.trace { event in
        let text = switch event {
        case .input(let input): "input \(input)"
        case .action(let action): "action \(action)"
        case .rendered: "rendered"
        }
        events.withLock { $0.append(text) }
    }
    try await fake.run(scene)
    let traced = events.current
    #expect(traced.contains { $0.hasPrefix("input key(") })
    #expect(traced.contains("action quit"))
    #expect(traced.contains("rendered"))
}

private struct PrintAndQuit: View {
    @Environment(\.quit) private var quit
    @Environment(\.terminal) private var terminal
    var body: some View {
        Text("waiting").onKeyPress(.enter) {
            terminal.println("done")
            quit()
        }
    }
}

@Test func requestsFromAKeyComeBeforeLaterInput() async throws {
    // The end of input arrives right behind the key, before the key's requests are carried out.
    let fake = TestTerminal(keys: "\r")
    fake.closeInput()
    try await fake.run(PrintAndQuit())
    #expect(fake.screen.visibleLines.first == "done")
}
