import Foundation
public import LibTerminal

public struct Runtime {
    private let terminal: Terminal
    private let invocation: Invocation

    public init(
        terminal: Terminal,
        executable: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: String
    ) {
        self.terminal = terminal
        invocation = Invocation(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory,
            terminal: terminal.capabilities
        )
    }

    public init(terminal: Terminal, invocation: Invocation) {
        self.terminal = terminal
        self.invocation = invocation
    }

    public static func process(terminal: Terminal = .standard) -> Runtime {
        Runtime(terminal: terminal, invocation: .process(terminal: terminal))
    }

    /// Runs actions in order until the first exit action. If stdin closes, delivers
    /// one end-of-input event and returns zero unless that update requests an exit.
    /// For interactive terminal UIs, use ``Program`` instead.
    public func run<State>(initialState: State, update: Application<State>) throws -> Int32 {
        var state = initialState
        var event = Event.started(invocation)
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
