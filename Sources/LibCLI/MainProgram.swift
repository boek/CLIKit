import Foundation
public import LibTerminal

/// A ``Program`` that can be an executable's entry point. Mark the type, or an extension of it in
/// the executable target, with `@main`:
///
///     @main extension MyProgram {}
///
/// The default `main()` builds the program from the command line, runs it on the system terminal,
/// and exits with 0 on quit, 130 on interrupt, or 1 after printing any other error.
public protocol MainProgram: Program {
    /// Configures the program from the command line before it starts. Throw ``Exit`` to stop without
    /// running the program, for example after printing help or doing a non-interactive task.
    init(invocation: Invocation, terminal: Terminal) async throws

    /// How to run the program. Defaults to ``ProgramOptions`` on `terminal`.
    func options(terminal: Terminal) -> ProgramOptions
}

/// Ends a ``MainProgram`` before it runs, with an exit status and an optional message.
/// The message goes to stdout for status 0 and to stderr otherwise.
public struct Exit: Error, Equatable, Sendable {
    public var status: Int32
    public var message: String?

    public init(_ status: Int32 = 0, message: String? = nil) {
        self.status = status
        self.message = message
    }

    /// Exits with status 2, the convention for invalid arguments.
    public static func usage(_ message: String) -> Exit {
        Exit(2, message: message)
    }
}

public extension MainProgram {
    func options(terminal: Terminal) -> ProgramOptions {
        ProgramOptions(terminal: terminal)
    }

    static func main() async {
        let terminal = Terminal.system
        exit(await launch(Invocation.process(terminal: terminal), terminal: terminal))
    }

    /// Creates and runs the program, returning the process exit status.
    static func launch(_ invocation: Invocation, terminal: Terminal) async -> Int32 {
        do {
            let program = try await Self(invocation: invocation, terminal: terminal)
            try await program.run(program.options(terminal: terminal))
            return 0
        } catch let request as Exit {
            if let message = request.message {
                let output = request.status == 0 ? terminal.stdout : terminal.stderr
                try? output.write(message.hasSuffix("\n") ? message : message + "\n")
            }
            return request.status
        } catch ProgramError.interrupted {
            return 130
        } catch {
            try? terminal.stderr.write("\(error)\n")
            return 1
        }
    }
}

public extension Invocation {
    /// The current process's arguments, environment, and working directory.
    static func process(terminal: Terminal) -> Invocation {
        Invocation(
            executable: CommandLine.arguments.first ?? "",
            arguments: Array(CommandLine.arguments.dropFirst()),
            environment: ProcessInfo.processInfo.environment,
            workingDirectory: FileManager.default.currentDirectoryPath,
            terminal: terminal.capabilities
        )
    }
}
