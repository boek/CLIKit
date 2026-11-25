public import Foundation
public import LibCLI
public import LibTerminal

/// A fake terminal for testing apps: you script its input, and it records everything the app
/// writes so you can check the screen.
///
/// Its input stays open, like a real terminal's, until you call ``closeInput()``. It can also answer
/// queries, the way a real terminal would:
///
///     let terminal = TestTerminal(answers: [.kittyGraphicsSupported])
///     try await terminal.run(CounterView()) { terminal in
///         try await terminal.waitFor(text: "Count: 0")
///         terminal.press(.up)
///         try await terminal.waitFor(text: "Count: 1")
///         terminal.press(.character("q"))
///     }
public final class TestTerminal: @unchecked Sendable {
    /// A reply the terminal sends when the program writes `request`.
    public struct Answer: Sendable {
        public var request: String
        public var reply: String

        public init(request: String, reply: String) {
            self.request = request
            self.reply = reply
        }

        public init(_ query: TerminalQuery, reply: String) {
            self.init(request: query.request, reply: reply)
        }

        /// Answers device attributes requests, which also tells the runtime that other queries the
        /// terminal didn't answer are unsupported.
        public static let deviceAttributes = Answer(.deviceAttributes, reply: "\u{1B}[?62;22c")
        public static let kittyGraphicsSupported = Answer(.kittyGraphics, reply: "\u{1B}_Gi=\(TerminalQuery.kittyQueryImageID);OK\u{1B}\\")

        public static func backgroundColor(_ hex: String) -> Answer {
            Answer(.backgroundColor, reply: "\u{1B}]11;rgb:\(hex.prefix(2))/\(hex.dropFirst(2).prefix(2))/\(hex.dropFirst(4).prefix(2))\u{07}")
        }
    }

    /// Waiting for the screen took too long. The description includes the screen at the time.
    public struct Timeout: Error, CustomStringConvertible {
        public var waitingFor: String
        public var screen: Screen

        public var description: String {
            "Timed out waiting for \(waitingFor). The screen shows:\n" + screen.text
        }
    }

    /// The program was still running when ``run(_:options:timeout:script:)``'s time ran out.
    public struct DidNotExit: Error, CustomStringConvertible {
        public var screen: Screen

        public var description: String {
            "The program didn't exit; make the script quit it. The screen shows:\n" + screen.text
        }
    }

    private let lock = NSLock()
    private var input = Data()
    private var inputClosed = false
    private var written = Data()
    private var currentSize: Terminal.Size
    private var inKeyMode = false
    private var hasEnteredKeyMode = false
    private var resumedCount = 0
    private var stoppedCount = 0
    private var signalHandlers: [Terminal.Signal: @Sendable () -> Void] = [:]
    private let answers: [Answer]

    public init(size: Terminal.Size = Terminal.Size(rows: 24, columns: 80), answers: [Answer] = [.deviceAttributes]) {
        currentSize = size
        self.answers = answers
    }

    /// A terminal whose input starts with `keys`, typed as is.
    public convenience init(keys: String, size: Terminal.Size = Terminal.Size(rows: 24, columns: 80)) {
        self.init(size: size)
        type(keys)
    }

    // MARK: Connecting a program

    public var terminal: Terminal {
        Terminal(
            stdin: .init(
                isTTY: true,
                beginKeyInput: { [self] in
                    lock.withLock {
                        // Entering key mode again in the same run means the app took the terminal back.
                        if hasEnteredKeyMode { resumedCount += 1 }
                        hasEnteredKeyMode = true
                        inKeyMode = true
                    }
                    return { [self] in lock.withLock { inKeyMode = false } }
                },
                waitForInput: { [self] timeout in
                    let deadline = ContinuousClock.now + timeout
                    repeat {
                        if lock.withLock({ !input.isEmpty || inputClosed }) { return true }
                        Thread.sleep(forTimeInterval: 0.002)
                    } while ContinuousClock.now < deadline
                    return false
                },
                read: { [self] count in
                    lock.withLock {
                        let chunk = input.prefix(count)
                        input.removeFirst(chunk.count)
                        return Data(chunk)
                    }
                }
            ),
            stdout: .init(isTTY: true, size: { [self] in lock.withLock { currentSize } }) { [self] data in
                let text = String(decoding: data, as: UTF8.self)
                lock.withLock {
                    written.append(data)
                    for answer in answers where text.contains(answer.request) {
                        input.append(Data(answer.reply.utf8))
                    }
                }
            },
            stderr: .init(isTTY: true) { _ in },
            observeSignal: { [self] signal, handler in
                lock.withLock { signalHandlers[signal] = handler }
                return { [self] in lock.withLock { signalHandlers[signal] = nil } }
            },
            stopProcess: { [self] in lock.withLock { stoppedCount += 1 } }
        )
    }

    // MARK: Input

    /// Types text, character by character as a terminal would send it.
    public func type(_ text: String) {
        write(Data(text.utf8))
    }

    public func press(_ keys: Key...) {
        type(keys.map(\.inputSequence).joined())
    }

    /// Pastes text as a terminal does with bracketed paste on.
    public func paste(_ text: String) {
        type("\u{1B}[200~" + text + "\u{1B}[201~")
    }

    public func send(_ mouse: MouseEvent...) {
        type(mouse.map(\.inputSequence).joined())
    }

    /// Clicks the left button at a cell, counting from 0.
    public func click(column: Int, row: Int) {
        send(MouseEvent(.press, .left, column: column, row: row), MouseEvent(.release, .left, column: column, row: row))
    }

    /// Sends raw input bytes.
    public func write(_ bytes: Data) {
        lock.withLock { input.append(bytes) }
    }

    /// Ends the input, as when stdin reaches end of file.
    public func closeInput() {
        lock.withLock { inputClosed = true }
    }

    // MARK: Window and signals

    public var size: Terminal.Size {
        lock.withLock { currentSize }
    }

    /// Changes the window size and tells the program, as a real resize does.
    public func resize(rows: Int, columns: Int) {
        lock.withLock { currentSize = Terminal.Size(rows: rows, columns: columns) }
        raise(.windowSizeChanged)
    }

    /// Delivers a signal to the program, if it's observing it.
    public func raise(_ signal: Terminal.Signal) {
        lock.withLock { signalHandlers[signal] }?()
    }

    public var isObservingSignals: Bool {
        lock.withLock { !signalHandlers.isEmpty }
    }

    /// Whether the program has the input in raw key mode. It's off while an app has suspended to
    /// hand the terminal to another process.
    public var isInKeyMode: Bool {
        lock.withLock { inKeyMode }
    }

    /// How many times the app running now, or last run with ``run(_:timeout:script:)-(Scene,_,_)``,
    /// has handed the terminal to another process and taken it back.
    public var suspensions: Int {
        lock.withLock { resumedCount }
    }

    /// How many times the app has stopped the process for job control. The test terminal records
    /// the stop and carries on, as if the shell continued it right away.
    public var processStops: Int {
        lock.withLock { stoppedCount }
    }

    /// Writes to the screen as another process would, such as one the app suspended for: an
    /// editor or a command's output.
    public func writeToScreen(_ text: String) {
        lock.withLock { written.append(Data(text.utf8)) }
    }

    // MARK: Output

    /// Everything the program has written.
    public var text: String {
        lock.withLock { String(decoding: written, as: UTF8.self) }
    }

    /// The screen after drawing everything written so far.
    public var screen: Screen {
        Screen(text)
    }

    /// Waits until the screen satisfies `condition`, returning it, or throws ``Timeout``.
    @discardableResult
    public func waitFor(
        _ description: String = "the screen to match",
        timeout: Duration = .seconds(2),
        _ condition: (Screen) -> Bool
    ) async throws -> Screen {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while true {
            let screen = screen
            if condition(screen) { return screen }
            guard clock.now < deadline else { throw Timeout(waitingFor: description, screen: screen) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Waits until `text` appears on screen.
    @discardableResult
    public func waitFor(text: String, timeout: Duration = .seconds(2)) async throws -> Screen {
        try await waitFor("“\(text)”", timeout: timeout) { $0.contains(text) }
    }

    // MARK: Running

    /// Runs a scene on this terminal while `script` drives it, the way a user would.
    ///
    /// Every change draws a frame right away and colors are 24-bit, so output doesn't depend on
    /// timing or the environment. The script runs alongside the app; it should end by making the
    /// app quit. If the script throws, the app is interrupted and the script's error is rethrown. If
    /// the app is still running after `timeout`, it's interrupted and ``DidNotExit`` is thrown.
    /// Both rely on the scene handling signals, as it does by default.
    ///
    /// - Throws: How the app ended, if not by quitting: ``Exit``, ``AppError/interrupted``, or the
    ///   script's error.
    @MainActor
    public func run(
        _ scene: some Scene,
        timeout: Duration = .seconds(5),
        script: @escaping @Sendable (TestTerminal) async throws -> Void = { _ in }
    ) async throws {
        let scene = scene.configuration { configuration in
            configuration.framesPerSecond = 0
            configuration.colorProfile = .trueColor
        }
        lock.withLock {
            hasEnteredKeyMode = false
            resumedCount = 0
        }
        let failure = LockedBox<(any Error)?>(nil)
        let scriptTask = Task.detached { [self] in
            do {
                try await script(self)
            } catch is CancellationError {
            } catch {
                failure.value = error
                raise(.interrupt)
            }
        }
        let watchdog = Task.detached { [self] in
            try await Task.sleep(for: timeout)
            if failure.value == nil { failure.value = DidNotExit(screen: screen) }
            raise(.interrupt)
        }
        defer {
            scriptTask.cancel()
            watchdog.cancel()
        }
        do {
            try await scene.run(on: terminal)
            if let error = failure.value { throw error }
        } catch {
            throw failure.value ?? error
        }
    }

    /// Runs a view in a ``Window`` on this terminal while `script` drives it, like
    /// ``run(_:timeout:script:)-(Scene,_,_)``:
    ///
    ///     try await TestTerminal().run(CounterView()) { terminal in
    ///         try await terminal.waitFor(text: "Count: 0")
    ///         terminal.press(.up)
    ///         try await terminal.waitFor(text: "Count: 1")
    ///         terminal.press(.character("q"))
    ///     }
    @MainActor
    public func run(
        _ view: some View,
        presentation: SceneConfiguration.Presentation = .inline,
        mouse: MouseTracking? = nil,
        timeout: Duration = .seconds(5),
        script: @escaping @Sendable (TestTerminal) async throws -> Void = { _ in }
    ) async throws {
        try await run(
            Window { view }.presentation(presentation).mouseTracking(mouse),
            timeout: timeout,
            script: script
        )
    }
}

extension TestTerminal {
    /// Starts an ``App`` as `main()` would, from command-line arguments: parses them and runs its
    /// scene, like ``run(_:timeout:script:)-(Scene,_,_)``.
    ///
    ///     try await TestTerminal().run(Picker.self, arguments: ["one", "two"]) { terminal in
    ///         try await terminal.waitFor(text: "one")
    ///         terminal.press(.enter)
    ///     }
    ///
    /// Invalid arguments throw ArgumentParser's error. Build the app this way rather than with
    /// `init()`: an argument's default value is only applied when parsing.
    @MainActor
    public func run<A: App>(
        _ type: A.Type,
        arguments: [String] = [],
        timeout: Duration = .seconds(5),
        script: @escaping @Sendable (TestTerminal) async throws -> Void = { _ in }
    ) async throws {
        try await run(A.parse(arguments).body, timeout: timeout, script: script)
    }
}

/// A value shared between tasks.
private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
