public import LibCLI
public import LibTerminal

/// A command whose contents tests can inspect: ``LibCLI/Command``, or an optional one, as `update`
/// returns.
///
///     let command = program.update(&model, .key(.character("q")))
///     #expect(command.quits)
///     #expect(await command.messages() == [.saved])
public protocol InspectableCommand {
    associatedtype Message: Sendable
    /// The command, or nil for no command.
    var inspected: Command<Message>? { get }
}

extension Command: InspectableCommand {
    public var inspected: Command<Message>? { self }
}

extension Optional: InspectableCommand where Wrapped: InspectableCommand {
    public var inspected: Command<Wrapped.Message>? { self?.inspected }
}

public extension InspectableCommand {
    /// Every escape sequence the command writes with `Command.writeControlSequence`, in order,
    /// through batches and sequences.
    var controlSequences: [String] {
        commands.compactMap {
            if case .control(.writeControlSequence(let sequence)) = $0.operation { sequence } else { nil }
        }
    }

    /// Every question the command asks the terminal with `Command.query`, in order.
    var queries: [TerminalQuery] {
        commands.compactMap {
            if case .query(let query, _, _) = $0.operation { query } else { nil }
        }
    }

    /// Whether the command ends the program, possibly after other commands: `Command.quit`,
    /// `.interrupt`, or `.exit`.
    var quits: Bool {
        commands.contains {
            switch $0.operation {
            case .control(.quit), .control(.interrupt), .control(.exit): true
            default: false
            }
        }
    }

    /// The exit status and message, if the command ends the program with `Command.exit`.
    var exit: Exit? {
        commands.lazy.compactMap {
            if case .control(.exit(let exit)) = $0.operation { exit } else { nil }
        }.first
    }

    /// Runs every piece of asynchronous work in the command, one at a time in order, and returns
    /// the messages they produce. Commands the runtime handles itself, such as queries and
    /// `quit`, produce none.
    func messages() async -> [Message] {
        var messages: [Message] = []
        for command in commands {
            if case .perform(let perform) = command.operation, let message = await perform() {
                messages.append(message)
            }
        }
        return messages
    }

    /// The command's leaves in order, with batches and sequences flattened.
    private var commands: [Command<Message>] {
        guard let command = inspected else { return [] }
        switch command.operation {
        case .batch(let commands), .sequence(let commands): return commands.flatMap(\.commands)
        default: return [command]
        }
    }
}
