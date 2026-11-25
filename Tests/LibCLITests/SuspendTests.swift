import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

/// A counter that hands the terminal to `work` on `e`, standing in for an editor, and to the shell on
/// `z`. Its status says how the last suspension went.
private struct Editing: View {
    let fake: TestTerminal
    var work: @MainActor (TestTerminal) async throws -> Void = { _ in }
    @State private var count = 0
    @State private var status = "ready"
    @Environment(\.terminal) private var terminal
    @Environment(\.quit) private var quit

    var body: some View {
        "Count: \(count) \(status)"
            .onKeyPress(.character("+")) { count += 1 }
            .onKeyPress(.character("e")) {
                status = "editing"
                Task {
                    do {
                        try await terminal.suspend { try await work(fake) }
                        status = "back"
                    } catch {
                        status = "failed: \(error)"
                    }
                }
            }
            .onKeyPress(.character("z")) {
                Task {
                    let stopped = try await terminal.suspendToShell()
                    status = stopped ? "continued" : "can't stop"
                }
            }
            .onKeyPress(.character("q")) { quit() }
    }
}

private struct Failure: Error, CustomStringConvertible {
    var description: String { "editor crashed" }
}

@Test func suspendingHandsOverTheTerminalAndKeepsState() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 5, columns: 30))
    let seen = Locked<[String]>([])
    let view = Editing(fake: fake) { fake in
        seen.withLock { $0.append("key mode \(fake.isInKeyMode), alt \(fake.screen.isAltScreen), cursor \(fake.screen.isCursorVisible)") }
        // An editor takes the alternate screen, draws, and leaves it.
        fake.writeToScreen("\u{1B}[?1049h\u{1B}[2J\u{1B}[HEDITOR\u{1B}[?1049l")
    }
    try await fake.run(view, presentation: .fullScreen) { fake in
        try await fake.waitFor(text: "Count: 0 ready")
        fake.press(.character("+"), .character("e"))
        let screen = try await fake.waitFor(text: "Count: 1 back")
        #expect(screen.isAltScreen, "The app takes the full screen back")
        #expect(!screen.isCursorVisible)
        #expect(fake.isInKeyMode)
        #expect(fake.suspensions == 1)
        fake.press(.character("+"))
        try await fake.waitFor(text: "Count: 2 back")
        fake.press(.character("q"))
    }
    #expect(seen.current == ["key mode false, alt false, cursor true"], "The other process gets the terminal as the shell had it")
}

@Test func inlineAppsRedrawBelowWhatTheOtherProcessPrinted() async throws {
    let fake = TestTerminal(size: Terminal.Size(rows: 10, columns: 30))
    let view = Editing(fake: fake) { fake in fake.writeToScreen("$ git log\r\nabc123 Fix it\r\n") }
    try await fake.run(view) { fake in
        try await fake.waitFor(text: "Count: 0 ready")
        fake.press(.character("e"))
        try await fake.waitFor(text: "Count: 0 back")
        fake.press(.character("q"))
    }
    #expect(fake.screen.visibleLines == ["Count: 0 editing", "$ git log", "abc123 Fix it", "Count: 0 back"])
}

@Test func keysAndInterruptsWhileSuspendedDontReachTheApp() async throws {
    let fake = TestTerminal()
    let writtenWhileAway = Locked<Bool>(false)
    let view = Editing(fake: fake) { fake in
        let before = fake.text
        // The other process would read this key; here it waits for the app.
        fake.press(.character("+"))
        fake.raise(.interrupt)
        try await Task.sleep(for: .milliseconds(100))
        writtenWhileAway.withLock { $0 = fake.text != before }
    }
    try await fake.run(view) { fake in
        try await fake.waitFor(text: "Count: 0 ready")
        fake.press(.character("e"))
        try await fake.waitFor(text: "Count: 1 back")
        fake.press(.character("q"))
    }
    #expect(!writtenWhileAway.current, "The app neither reads input nor draws while suspended")
}

@Test func errorsFromTheWorkReachTheCallerAndTheAppCarriesOn() async throws {
    let fake = TestTerminal()
    let view = Editing(fake: fake) { _ in throw Failure() }
    try await fake.run(view) { fake in
        try await fake.waitFor(text: "Count: 0 ready")
        fake.press(.character("e"))
        try await fake.waitFor(text: "failed: editor crashed")
        #expect(fake.isInKeyMode)
        fake.press(.character("+"))
        try await fake.waitFor(text: "Count: 1")
        fake.press(.character("q"))
    }
}

@Test func suspendingAfterTheAppEndsFailsWithoutRunningTheWork() async throws {
    let fake = TestTerminal()
    let outcome = Locked<String?>(nil)
    struct QuitsThenSuspends: View {
        let outcome: Locked<String?>
        @Environment(\.terminal) private var terminal
        @Environment(\.quit) private var quit
        var body: some View {
            "running".onKeyPress(.character("e")) {
                quit()
                Task {
                    do {
                        try await terminal.suspend { outcome.withLock { $0 = "ran" } }
                    } catch {
                        outcome.withLock { $0 = error is CancellationError ? "cancelled" : "\(error)" }
                    }
                }
            }
        }
    }
    try await fake.run(QuitsThenSuspends(outcome: outcome)) { fake in
        try await fake.waitFor(text: "running")
        fake.press(.character("e"))
    }
    for _ in 0..<100 where outcome.current == nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(outcome.current == "cancelled")
}

@Test func suspendingToTheShellStopsTheProcess() async throws {
    let fake = TestTerminal()
    try await fake.run(Editing(fake: fake)) { fake in
        try await fake.waitFor(text: "Count: 0 ready")
        fake.press(.character("z"))
        try await fake.waitFor(text: "continued")
        #expect(fake.processStops == 1)
        #expect(fake.suspensions == 1)
        fake.press(.character("q"))
    }
}

@Test func outsideAnAppTheWorkJustRuns() async throws {
    let answer = try await EnvironmentValues().terminal.suspend { 42 }
    #expect(answer == 42)
    #expect(try await EnvironmentValues().terminal.suspendToShell() == false)
}

@Test func runningAProgramInTheForegroundSuspendsAroundIt() async throws {
    let fake = TestTerminal()
    struct Runs: View {
        @State private var status = "ready"
        @Environment(\.terminal) private var terminal
        @Environment(\.quit) private var quit
        var body: some View {
            "status \(status)"
                .onKeyPress(.character("e")) {
                    Task {
                        do {
                            status = "exited \(try await terminal.runInForeground("/bin/sh", arguments: ["-c", "exit 3"]))"
                        } catch {
                            status = "\(error)"
                        }
                    }
                }
                .onKeyPress(.character("q")) { quit() }
        }
    }
    try await fake.run(Runs()) { fake in
        try await fake.waitFor(text: "status ready")
        fake.press(.character("e"))
        try await fake.waitFor(text: "status exited 3")
        #expect(fake.suspensions == 1)
        fake.press(.character("q"))
    }
}
