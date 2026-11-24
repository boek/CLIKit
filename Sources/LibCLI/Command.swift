import Foundation
public import LibTerminal

/// Requests the runtime handles itself rather than passing to `update`.
enum ProgramControl: Sendable, Equatable {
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
    case requestWindowSize
    case writeControlSequence(String)
    case setMouseTracking(MouseTracking?)
}

/// Work for the runtime to perform after an update, like Bubble Tea's `tea.Cmd`.
///
/// Commands run concurrently with the program and usually produce one message that is
/// delivered to `update`. Outstanding commands are cancelled when the program exits.
public struct Command<Message: Sendable>: Sendable {
    enum Operation: Sendable {
        case perform(@Sendable () async -> Message?)
        case batch([Command])
        case sequence([Command])
        case control(ProgramControl)
        case query(TerminalQuery, timeout: Duration, @Sendable (TerminalReply?) -> Message?)
    }

    let operation: Operation

    init(_ operation: Operation) {
        self.operation = operation
    }

    /// Runs asynchronous work and delivers its message, if any.
    public init(_ perform: @escaping @Sendable () async -> Message?) {
        operation = .perform(perform)
    }

    /// Delivers a message without doing any other work.
    public static func message(_ message: Message) -> Command {
        Command { message }
    }

    /// Runs commands concurrently with no ordering guarantees.
    public static func batch(_ commands: [Command?]) -> Command {
        Command(.batch(commands.compactMap { $0 }))
    }

    public static func batch(_ commands: Command?...) -> Command {
        batch(commands)
    }

    /// Runs commands one at a time. Each command's message is delivered before the next starts.
    public static func sequence(_ commands: [Command?]) -> Command {
        Command(.sequence(commands.compactMap { $0 }))
    }

    public static func sequence(_ commands: Command?...) -> Command {
        sequence(commands)
    }

    /// Delivers a message once after `duration`. Return another tick from `update` to repeat it.
    public static func tick(
        _ duration: Duration,
        _ message: @escaping @Sendable (Date) -> Message?
    ) -> Command {
        Command {
            do { try await Task.sleep(for: duration) } catch { return nil }
            return message(Date())
        }
    }

    /// Like `tick`, but fires at the next multiple of `interval` on the system clock, so
    /// repeated ticks stay aligned (for example, at the top of each second).
    public static func every(
        _ interval: Duration,
        _ message: @escaping @Sendable (Date) -> Message?
    ) -> Command {
        Command {
            let (seconds, attoseconds) = interval.components
            let length = Double(seconds) + Double(attoseconds) / 1e18
            guard length > 0 else { return message(Date()) }
            let now = Date().timeIntervalSince1970
            let next = ((now / length).rounded(.down) + 1) * length
            do { try await Task.sleep(for: .seconds(next - now)) } catch { return nil }
            return message(Date(timeIntervalSince1970: next))
        }
    }

    /// Stops the program after rendering its final view.
    public static var quit: Command { Command(.control(.quit)) }
    /// Stops the program, making `run` throw ``ProgramError/interrupted``.
    public static var interrupt: Command { Command(.control(.interrupt)) }
    /// Stops the program after rendering its final view, making `run` throw ``Exit`` once the terminal
    /// is restored. A ``MainProgram`` exits the process with `status`, printing `message` to stdout
    /// for status 0 and to stderr otherwise. Use it to end with an error found by a command:
    ///
    ///     case .loaded(.failure(let error)):
    ///         return .exit(1, message: "Can't read \(path): \(error.localizedDescription)")
    public static func exit(_ status: Int32 = 0, message: String? = nil) -> Command {
        Command(.control(.exit(Exit(status, message: message))))
    }
    public static var enterAltScreen: Command { Command(.control(.enterAltScreen)) }
    public static var exitAltScreen: Command { Command(.control(.exitAltScreen)) }
    public static var clearScreen: Command { Command(.control(.clearScreen)) }
    public static var hideCursor: Command { Command(.control(.hideCursor)) }
    public static var showCursor: Command { Command(.control(.showCursor)) }
    /// Delivers the current terminal size to `windowSize` subscriptions.
    public static var windowSize: Command { Command(.control(.requestWindowSize)) }

    public static func setWindowTitle(_ title: String) -> Command {
        Command(.control(.setWindowTitle(title)))
    }

    /// Asks the terminal a question and delivers the message made from its answer. The answer is
    /// nil if the terminal doesn't support the query or doesn't reply within `timeout`.
    ///
    ///     .query(.kittyGraphics) { reply in .graphicsSupport(reply == .kittyGraphics(imageID: 31, message: "OK")) }
    public static func query(
        _ query: TerminalQuery,
        timeout: Duration = .seconds(1),
        _ message: @escaping @Sendable (TerminalReply?) -> Message?
    ) -> Command {
        Command(.query(query, timeout: timeout, message))
    }

    /// Turns mouse tracking on at the given level, or off with nil.
    public static func setMouseTracking(_ tracking: MouseTracking?) -> Command {
        Command(.control(.setMouseTracking(tracking)))
    }

    /// Writes an escape sequence straight to the terminal, outside the view, for things like
    /// uploading images. The sequence must not print text or move the cursor.
    public static func writeControlSequence(_ sequence: String) -> Command {
        Command(.control(.writeControlSequence(sequence)))
    }

    /// Prints text above the program's view. Ignored while in the alternate screen.
    public static func println(_ text: String) -> Command {
        Command(.control(.println(text)))
    }

    /// Converts the messages this command produces, for embedding a child component's commands.
    public func map<Other: Sendable>(
        _ transform: @escaping @Sendable (Message) -> Other
    ) -> Command<Other> {
        switch operation {
        case .perform(let perform):
            Command<Other> { await perform().map(transform) }
        case .batch(let commands):
            Command<Other>(.batch(commands.map { $0.map(transform) }))
        case .sequence(let commands):
            Command<Other>(.sequence(commands.map { $0.map(transform) }))
        case .control(let control):
            Command<Other>(.control(control))
        case .query(let query, let timeout, let message):
            Command<Other>(.query(query, timeout: timeout, { message($0).map(transform) }))
        }
    }
}
