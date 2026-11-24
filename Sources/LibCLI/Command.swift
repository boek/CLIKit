import Foundation
public import LibTerminal

/// Requests the runtime handles itself rather than passing to `update`.
package enum ProgramControl: Sendable, Equatable {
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
    package enum Operation: Sendable {
        case perform(@Sendable () async -> Message?)
        case batch([Command])
        case sequence([Command])
        case control(ProgramControl)
        case query(TerminalQuery, timeout: Duration, @Sendable (TerminalReply?) -> Message?)
    }

    package let operation: Operation
    /// Where the work was created, so traces can say which command it is.
    let origin: SourceLocation?

    init(_ operation: Operation, origin: SourceLocation? = nil) {
        self.operation = operation
        self.origin = origin
    }

    /// Runs asynchronous work and delivers its message, if any.
    public init(
        _ perform: @escaping @Sendable () async -> Message?,
        fileID: StaticString = #fileID,
        line: UInt = #line
    ) {
        self.init(.perform(perform), origin: SourceLocation(fileID: fileID, line: line))
    }

    /// Runs work that can fail, delivering the message it returns or, if it throws, the message
    /// `failure` makes from the error:
    ///
    ///     Command(catching: { .searched(try await music.search(term)) },
    ///             failure: { error in .searchFailed(describe(error)) })
    ///
    /// Like other commands, it's cancelled when the program exits: a `CancellationError` then
    /// delivers nothing, and no message is delivered after cancellation either way.
    public init(
        catching perform: @escaping @Sendable () async throws -> Message?,
        failure: @escaping @Sendable (any Error) -> Message?,
        fileID: StaticString = #fileID,
        line: UInt = #line
    ) {
        self.init({
            do {
                return try await perform()
            } catch is CancellationError {
                return nil
            } catch {
                return Task.isCancelled ? nil : failure(error)
            }
        }, fileID: fileID, line: line)
    }

    /// Delivers a message without doing any other work.
    public static func message(_ message: Message, fileID: StaticString = #fileID, line: UInt = #line) -> Command {
        Command({ message }, fileID: fileID, line: line)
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
        fileID: StaticString = #fileID,
        line: UInt = #line,
        _ message: @escaping @Sendable (Date) -> Message?
    ) -> Command {
        Command({
            do { try await Task.sleep(for: duration) } catch { return nil }
            return message(Date())
        }, fileID: fileID, line: line)
    }

    /// Like `tick`, but fires at the next multiple of `interval` on the system clock, so
    /// repeated ticks stay aligned (for example, at the top of each second).
    public static func every(
        _ interval: Duration,
        fileID: StaticString = #fileID,
        line: UInt = #line,
        _ message: @escaping @Sendable (Date) -> Message?
    ) -> Command {
        Command({
            let (seconds, attoseconds) = interval.components
            let length = Double(seconds) + Double(attoseconds) / 1e18
            guard length > 0 else { return message(Date()) }
            let now = Date().timeIntervalSince1970
            let next = ((now / length).rounded(.down) + 1) * length
            do { try await Task.sleep(for: .seconds(next - now)) } catch { return nil }
            return message(Date(timeIntervalSince1970: next))
        }, fileID: fileID, line: line)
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
            Command<Other>(.perform { await perform().map(transform) }, origin: origin)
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

/// Where a command was created in the program's source.
struct SourceLocation: Sendable {
    let fileID: StaticString
    let line: UInt
}

extension Command: CustomStringConvertible {
    /// A summary for traces: the kind of command, where closures were created, and for batches and
    /// sequences, what they contain. Control sequences are summarized by length.
    public var description: String {
        switch operation {
        case .perform:
            origin.map { "perform (\($0.fileID):\($0.line))" } ?? "perform"
        case .batch(let commands):
            "batch(" + commands.map(\.description).joined(separator: ", ") + ")"
        case .sequence(let commands):
            "sequence(" + commands.map(\.description).joined(separator: ", ") + ")"
        case .query(let query, _, _):
            "query(\(query))"
        case .control(let control):
            control.description
        }
    }
}

extension ProgramControl: CustomStringConvertible {
    package var description: String {
        switch self {
        case .quit: "quit"
        case .interrupt: "interrupt"
        case .exit(let exit): "exit(\(exit.status)" + (exit.message.map { ", \($0.debugDescription)" } ?? "") + ")"
        case .enterAltScreen: "enterAltScreen"
        case .exitAltScreen: "exitAltScreen"
        case .clearScreen: "clearScreen"
        case .hideCursor: "hideCursor"
        case .showCursor: "showCursor"
        case .setWindowTitle(let title): "setWindowTitle(\(title.debugDescription))"
        case .println(let text): "println(\(text.debugDescription))"
        case .requestWindowSize: "windowSize"
        case .writeControlSequence(let sequence): "writeControlSequence(\(sequence.utf8.count) bytes)"
        case .setMouseTracking(let tracking): "setMouseTracking(\(tracking.map { "\($0)" } ?? "nil"))"
        }
    }
}
