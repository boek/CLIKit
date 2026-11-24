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
        }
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
