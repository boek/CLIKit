import Foundation
public import LibTerminal

/// A program that reads standard input a line at a time and writes output, without an interactive
/// interface, such as a filter in a shell pipeline. For interactive programs, use ``Program``.
///
/// Like a ``Program``, it's a pure function from a state and an event to the next state, plus actions
/// for the runtime to perform:
///
///     let status = try LineProgram.run(0) { count, event in
///         switch event {
///         case .started: LineProgram.Transition(count)
///         case .line(let text): LineProgram.Transition(count + 1, actions: [.writeStdout("\(count + 1): \(text)\n")])
///         case .endOfInput: LineProgram.Transition(count, actions: [.exit(0)])
///         }
///     }
public enum LineProgram {
    /// How the program was started.
    public struct Invocation: Equatable, Sendable {
        public let executable: String
        public let arguments: [String]
        public let environment: [String: String]
        public let workingDirectory: String
        public let terminal: Terminal.Capabilities

        public init(
            executable: String,
            arguments: [String],
            environment: [String: String],
            workingDirectory: String,
            terminal: Terminal.Capabilities
        ) {
            self.executable = executable
            self.arguments = arguments
            self.environment = environment
            self.workingDirectory = workingDirectory
            self.terminal = terminal
        }

        /// The current process's arguments, environment, and working directory.
        public static func process(terminal: Terminal) -> Invocation {
            Invocation(
                executable: CommandLine.arguments.first ?? "",
                arguments: Array(CommandLine.arguments.dropFirst()),
                environment: ProcessInfo.processInfo.environment,
                workingDirectory: FileManager.default.currentDirectoryPath,
                terminal: terminal.capabilities
            )
        }
    }

    public enum Event: Equatable, Sendable {
        /// The first event, before any input is read.
        case started(Invocation)
        /// A line of input, without its line ending.
        case line(String)
        /// Standard input closed. It's the last event.
        case endOfInput
    }

    public enum Action: Equatable, Sendable {
        case writeStdout(Data)
        case writeStderr(Data)
        /// Ends the program with a status, skipping any later actions.
        case exit(Int32)

        public static func writeStdout(_ text: String) -> Self {
            .writeStdout(Data(text.utf8))
        }

        public static func writeStderr(_ text: String) -> Self {
            .writeStderr(Data(text.utf8))
        }
    }

    /// The next state and the actions to perform, in order.
    public struct Transition<State> {
        public let state: State
        public let actions: [Action]

        public init(_ state: State, actions: [Action] = []) {
            self.state = state
            self.actions = actions
        }
    }

    /// Computes the next state and requested actions from the current state and an event.
    public typealias Update<State> = (State, Event) -> Transition<State>

    /// Delivers ``Event/started(_:)`` and then each line of input to `update`, performing the actions
    /// it returns, until an ``Action/exit(_:)``. When input ends, delivers ``Event/endOfInput`` and
    /// returns 0 unless that update exits.
    /// - Parameter invocation: How the program was started. Defaults to the current process.
    public static func run<State>(
        _ initialState: State,
        invocation: Invocation? = nil,
        terminal: Terminal = .system,
        update: Update<State>
    ) throws -> Int32 {
        var state = initialState
        var event = Event.started(invocation ?? .process(terminal: terminal))
        var input = LineInput()

        while true {
            let transition = update(state, event)
            state = transition.state
            for action in transition.actions {
                switch action {
                case .writeStdout(let bytes):
                    try terminal.stdout.write(bytes)
                case .writeStderr(let bytes):
                    try terminal.stderr.write(bytes)
                case .exit(let status):
                    return status
                }
            }

            if event == .endOfInput { return 0 }
            event = try input.nextLine(from: terminal.stdin).map(Event.line) ?? .endOfInput
        }
    }
}
