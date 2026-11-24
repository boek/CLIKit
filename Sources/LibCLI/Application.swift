import Foundation
public import LibTerminal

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
}

public enum Event: Equatable, Sendable {
    case started(Invocation)
    case line(String)
    case endOfInput
}

public enum Action: Equatable, Sendable {
    case writeStdout(Data)
    case writeStderr(Data)
    case exit(Int32)

    public static func writeStdout(_ text: String) -> Self {
        .writeStdout(Data(text.utf8))
    }

    public static func writeStderr(_ text: String) -> Self {
        .writeStderr(Data(text.utf8))
    }
}

public struct Transition<State> {
    public let state: State
    public let actions: [Action]

    public init(_ state: State, actions: [Action] = []) {
        self.state = state
        self.actions = actions
    }
}

/// Computes the next state and requested effects from explicit inputs.
public typealias Application<State> = (State, Event) -> Transition<State>
