import Foundation
public import LibTerminal
public import LibTUI

/// Ends the app after drawing its final frame, read with `@Environment(\.quit)`:
///
///     @Environment(\.quit) private var quit
///     ...
///     .onKeyPress(.character("q")) { quit() }
public struct QuitAction: Sendable {
    let action: @Sendable () -> Void

    public func callAsFunction() { action() }
}

/// Ends the app with an exit status and an optional message, read with `@Environment(\.exit)`.
/// The process exits with `status` once the terminal is restored, printing `message` to stdout for
/// status 0 and to stderr otherwise. Use it to end with an error found by a task:
///
///     .task {
///         do { text = try String(contentsOfFile: path, encoding: .utf8) }
///         catch { exit(1, message: "Can't read \(path): \(error.localizedDescription)") }
///     }
public struct ExitAction: Sendable {
    let action: @Sendable (Exit) -> Void

    public func callAsFunction(_ status: Int32 = 0, message: String? = nil) {
        action(Exit(status, message: message))
    }
}

/// Ends the app as Ctrl-C does, read with `@Environment(\.interrupt)`: the process exits with
/// status 130.
public struct InterruptAction: Sendable {
    let action: @Sendable () -> Void

    public func callAsFunction() { action() }
}

/// Things an app can ask of the terminal outside its view, read with `@Environment(\.terminal)`.
public struct TerminalActions: Sendable {
    let control: @Sendable (TerminalControl) -> Void
    let ask: @Sendable (TerminalQuery, Duration) async -> TerminalReply?
    /// Asks the runtime to hand over the terminal; nil outside a running app.
    var requestSuspension: (@Sendable (Suspension) -> Void)?
    /// Stops the process for job control; nil where the terminal can't.
    var stopProcess: (@Sendable () -> Void)?

    /// Prints text above the app's view, where it stays after the app ends. Ignored in the full
    /// screen presentation.
    public func println(_ text: String) { control(.println(text)) }
    public func setWindowTitle(_ title: String) { control(.setWindowTitle(title)) }
    public func enterFullScreen() { control(.enterAltScreen) }
    public func exitFullScreen() { control(.exitAltScreen) }
    public func clearScreen() { control(.clearScreen) }
    public func hideCursor() { control(.hideCursor) }
    public func showCursor() { control(.showCursor) }
    /// Turns mouse tracking on at a level, or off with nil.
    public func setMouseTracking(_ tracking: MouseTracking?) { control(.setMouseTracking(tracking)) }
    /// Writes an escape sequence straight to the terminal, outside the view, for things like
    /// uploading images. The sequence must not print text or move the cursor.
    public func writeControlSequence(_ sequence: String) { control(.writeControlSequence(sequence)) }

    /// Hands the terminal to `body`, such as an editor run in the foreground, and takes it back
    /// when `body` returns:
    ///
    ///     @Environment(\.terminal) private var terminal
    ///
    ///     .onKeyPress(Keys.edit) {
    ///         Task {
    ///             try await terminal.suspend {
    ///                 try await save(draft)
    ///                 _ = try await ForegroundProcess.run("hx", arguments: [path])
    ///             }
    ///             reload()
    ///         }
    ///     }
    ///
    /// Between frames, the app stops reading input, leaves the full screen presentation, turns off
    /// mouse tracking, bracketed paste, and focus reporting, and returns the terminal to its usual
    /// mode, as when it ends. Then `body` runs. Afterwards the app takes the terminal back, reads the
    /// window's size again, and draws its next frame in full. The views and their state stay as
    /// they were, and tasks keep running meanwhile.
    ///
    /// To run a program that reads the terminal, start it with ``ForegroundProcess``, or use
    /// ``runInForeground(_:arguments:environment:currentDirectory:)``, which does both. Foundation's
    /// `Process` puts its child in a background process group, where the terminal stops it as soon
    /// as it reads.
    ///
    /// Ctrl-C while `body` runs goes to the foreground processes it starts, not the app. A request to
    /// end the app, such as SIGTERM, ends it once `body` returns.
    ///
    /// Errors from `body` are rethrown once the terminal is back. If the app ends before it can hand
    /// over the terminal, this throws `CancellationError` without running `body`. Outside a running
    /// app, `body` simply runs.
    public func suspend<Result>(
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> Result
    ) async throws -> Result {
        guard let requestSuspension else { return try await body() }
        let suspension = Suspension()
        try await suspension.waitUntilReleased { requestSuspension(suspension) }
        let result: Result
        do {
            result = try await body()
        } catch {
            await suspension.finish()
            throw error
        }
        await suspension.finish()
        return result
    }

    /// Hands the terminal to a program, such as an editor, and takes it back when the program exits,
    /// returning its exit status:
    ///
    ///     .onKeyPress(Keys.edit) {
    ///         Task {
    ///             let status = try await terminal.runInForeground("hx", arguments: [path])
    ///             reload()
    ///         }
    ///     }
    ///
    /// The program runs as ``ForegroundProcess`` runs it, in the terminal's foreground, while the
    /// app is suspended as by ``suspend(isolation:_:)``.
    ///
    /// - Parameter program: A path, or a name to find on `PATH`.
    /// - Returns: The exit status, or 128 plus the signal number if a signal ended the program.
    /// - Throws: `POSIXError` if the program can't be started, such as `ENOENT` when it isn't found.
    public func runInForeground(
        _ program: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil
    ) async throws -> Int32 {
        try await suspend {
            try await ForegroundProcess.run(program, arguments: arguments, environment: environment, currentDirectory: currentDirectory)
        }
    }

    /// Stops the app as Ctrl-Z does in a shell, returning when the shell continues it with `fg`. The
    /// terminal is handed back while it's stopped, as with ``suspend(isolation:_:)``. In raw mode
    /// Ctrl-Z arrives as a key, so bind it to this to support job control:
    ///
    ///     .onKeyPress(.ctrl("z")) { Task { try await terminal.suspendToShell() } }
    ///
    /// Returns false, without stopping, where the terminal can't stop the process.
    @discardableResult
    public func suspendToShell() async throws -> Bool {
        guard let stopProcess else { return false }
        try await suspend { stopProcess() }
        return true
    }

    /// Asks the terminal a question and returns its answer, or nil if it doesn't support the query
    /// or doesn't reply within `timeout`:
    ///
    ///     .task {
    ///         let reply = await terminal.query(.kittyGraphics)
    ///         supportsImages = reply == .kittyGraphics(imageID: 31, message: "OK")
    ///     }
    public func query(_ query: TerminalQuery, timeout: Duration = .seconds(1)) async -> TerminalReply? {
        await ask(query, timeout)
    }
}

/// Requests the runtime carries out between frames.
enum TerminalControl: Sendable, CustomStringConvertible {
    case quit
    case interrupt
    case exit(Exit)
    case enterAltScreen
    case exitAltScreen
    case clearScreen
    case hideCursor
    case showCursor
    case setWindowTitle(String)
    case println(String)
    case writeControlSequence(String)
    case setMouseTracking(MouseTracking?)
    case suspend(Suspension)

    var description: String {
        switch self {
        case .quit: "quit"
        case .interrupt: "interrupt"
        case .exit(let exit): "exit(\(exit.status)" + (exit.message.map { ", \($0.debugDescription)" } ?? "") + ")"
        case .enterAltScreen: "enterFullScreen"
        case .exitAltScreen: "exitFullScreen"
        case .clearScreen: "clearScreen"
        case .hideCursor: "hideCursor"
        case .showCursor: "showCursor"
        case .setWindowTitle(let title): "setWindowTitle(\(title.debugDescription))"
        case .println(let text): "println(\(text.debugDescription))"
        case .writeControlSequence(let sequence): "writeControlSequence(\(sequence.utf8.count) bytes)"
        case .setMouseTracking(let tracking): "setMouseTracking(\(tracking.map { "\($0)" } ?? "nil"))"
        case .suspend: "suspend"
        }
    }
}

/// A request to hand the terminal to another process. The caller waits until the runtime has
/// released the terminal, runs its work, then waits until the runtime has taken it back.
final class Suspension: @unchecked Sendable {
    private let lock = NSLock()
    private var released: CheckedContinuation<Void, any Error>?
    private var finished: CheckedContinuation<Void, Never>?
    private var resumed: CheckedContinuation<Void, Never>?
    private var isFinished = false
    private var isResumed = false

    /// Sends the request with `request` and waits until the runtime releases the terminal.
    func waitUntilReleased(_ request: () -> Void) async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { released = continuation }
            request()
        }
    }

    /// Tells the runtime the work is done and waits until it has the terminal back.
    func finish() async {
        let waiting = lock.withLock {
            isFinished = true
            defer { finished = nil }
            return finished
        }
        waiting?.resume()
        await withCheckedContinuation { continuation in
            let done = lock.withLock {
                if !isResumed { resumed = continuation }
                return isResumed
            }
            if done { continuation.resume() }
        }
    }

    // The runtime's side.

    /// The terminal is free: the caller's work can start.
    func release() {
        let waiting = lock.withLock {
            defer { released = nil }
            return released
        }
        waiting?.resume()
    }

    /// The terminal couldn't be handed over, so the caller's work doesn't run.
    func fail(_ error: any Error) {
        let waiting = lock.withLock {
            defer { released = nil }
            return released
        }
        waiting?.resume(throwing: error)
    }

    /// Waits until the caller's work is done.
    func waitUntilFinished() async {
        await withCheckedContinuation { continuation in
            let done = lock.withLock {
                if !isFinished { finished = continuation }
                return isFinished
            }
            if done { continuation.resume() }
        }
    }

    /// The runtime has the terminal back, or has given up on it.
    func resume() {
        let waiting = lock.withLock {
            isResumed = true
            defer { resumed = nil }
            return resumed
        }
        waiting?.resume()
    }
}

private struct QuitKey: EnvironmentKey {
    static let defaultValue = QuitAction {}
}

private struct ExitKey: EnvironmentKey {
    static let defaultValue = ExitAction { _ in }
}

private struct InterruptKey: EnvironmentKey {
    static let defaultValue = InterruptAction {}
}

private struct TerminalKey: EnvironmentKey {
    static let defaultValue = TerminalActions(control: { _ in }, ask: { _, _ in nil })
}

private struct WindowSizeKey: EnvironmentKey {
    static let defaultValue = Terminal.Size(rows: 24, columns: 80)
}

private struct WindowFocusKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Ends the app.
    public var quit: QuitAction {
        get { self[QuitKey.self] }
        set { self[QuitKey.self] = newValue }
    }

    /// Ends the app with an exit status and message.
    public var exit: ExitAction {
        get { self[ExitKey.self] }
        set { self[ExitKey.self] = newValue }
    }

    /// Ends the app as Ctrl-C does.
    public var interrupt: InterruptAction {
        get { self[InterruptKey.self] }
        set { self[InterruptKey.self] = newValue }
    }

    /// Asks things of the terminal outside the view.
    public var terminal: TerminalActions {
        get { self[TerminalKey.self] }
        set { self[TerminalKey.self] = newValue }
    }

    /// The terminal window's size, 80×24 where the terminal doesn't say. Views redraw when it changes.
    public var windowSize: Terminal.Size {
        get { self[WindowSizeKey.self] }
        set { self[WindowSizeKey.self] = newValue }
    }

    /// Whether the terminal window has focus, while ``SceneConfiguration/reportsFocus`` is on.
    /// True otherwise.
    public var isWindowFocused: Bool {
        get { self[WindowFocusKey.self] }
        set { self[WindowFocusKey.self] = newValue }
    }
}
