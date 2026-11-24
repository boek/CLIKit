public import ArgumentParser
import Foundation
public import LibTerminal

/// A ``Program`` that's also a command: an executable's entry point, or one of its subcommands. Mark
/// the type, or an extension of it in the executable target, with `@main`:
///
///     @main extension MyProgram {}
///
/// A main program is an ArgumentParser `AsyncParsableCommand`. It declares its arguments with
/// `@Argument`, `@Option`, and `@Flag`, and describes itself with `configuration`, so `--help`,
/// usage errors, and subcommands come from ArgumentParser:
///
///     @main
///     struct Greeter: MainProgram {
///         static let configuration = CommandConfiguration(
///             commandName: "greet",
///             abstract: "Greets someone, interactively.",
///             discussion: "Set GREET_COLOR to change the color.",
///             subcommands: [Farewell.self] // `greet farewell`: another program, or a plain command
///         )
///
///         @Option(help: "Who to greet.") var name = "world"
///         @Flag(help: "Shout.") var loud = false
///         // initialize, update, and view
///     }
///
/// Without a subcommand, `greet` runs this program. A command with subcommands takes options and
/// flags rather than positional arguments, which would be mistaken for subcommand names.
///
/// CLIKit supplies `main()` and the command's `run()`: they run the program on the system terminal and exit with
/// 0 on quit, 130 on interrupt, the status given to ``Command/exit(_:message:)``, or 1 after printing
/// any other error. Parsing errors exit with ArgumentParser's status, 64, after printing usage.
///
/// Work with side effects, such as reading a file the arguments name, belongs in commands like any
/// other: start it from `initialize`, and end with ``Command/exit(_:message:)`` if it fails.
public protocol MainProgram: Program, AsyncParsableCommand {
    /// How to run the program, such as in the alternate screen or with the mouse. Defaults to
    /// ``ProgramOptions``' defaults. The program runs on the terminal it's launched on, whatever
    /// `terminal` this holds.
    var options: ProgramOptions { get }

    /// Called once when the executable starts, before the command line is parsed, for work that must
    /// happen before anything else, such as re-executing the process. Does nothing by default.
    /// Program work, including anything that can fail, belongs in commands instead.
    static func willLaunch()
}

/// Ends a program with an exit status and an optional message, thrown by `run` after
/// ``Command/exit(_:message:)``. A ``MainProgram`` exits with the status, printing the message to
/// stdout for status 0 and to stderr otherwise.
public struct Exit: Error, Equatable, Sendable {
    public var status: Int32
    public var message: String?

    public init(_ status: Int32 = 0, message: String? = nil) {
        self.status = status
        self.message = message
    }
}

public extension MainProgram {
    var options: ProgramOptions { ProgramOptions() }

    static func willLaunch() {}

    /// The executable's entry point: calls ``willLaunch()``, then parses the process's arguments
    /// and runs the command they choose on the system terminal, exiting with its status.
    static func main() async {
        willLaunch()
        let status = await launch(terminal: .system)
        Foundation.exit(status)
    }

    /// Runs the program on the system terminal. ArgumentParser calls this after parsing the command
    /// line; it reports how the program ended and throws `ExitCode` for a nonzero status.
    mutating func run() async throws {
        let status = await launch(on: .system)
        if status != 0 { throw ExitCode(status) }
    }

    /// Runs the parsed program on `terminal`, reports how it ended, and returns the exit status.
    func launch(on terminal: Terminal) async -> Int32 {
        var options = options
        options.terminal = terminal
        do {
            try await run(options)
            return 0
        } catch {
            return Self.report(error, on: terminal)
        }
    }

    /// Parses `arguments` as `main()` would, including any subcommand, and runs the command they
    /// choose on `terminal`, returning the process exit status. Subcommands that aren't programs run
    /// as plain commands.
    /// - Parameter arguments: The arguments after the executable's name. Defaults to the process's.
    static func launch(arguments: [String]? = nil, terminal: Terminal) async -> Int32 {
        do {
            switch try parseAsRoot(arguments) {
            case let program as any MainProgram:
                return await program.launch(on: terminal)
            case var command as any AsyncParsableCommand:
                try await command.run()
            case var command:
                try command.run()
            }
            return 0
        } catch {
            return report(error, on: terminal)
        }
    }

    /// Prints how a command ended and returns its exit status: an ``Exit``'s own status and message,
    /// 130 for an interrupt, or ArgumentParser's status and message for anything else, such as a
    /// parsing error or help.
    private static func report(_ error: any Error, on terminal: Terminal) -> Int32 {
        let status: Int32
        let message: String
        switch error {
        case let request as Exit:
            status = request.status
            message = request.message ?? ""
        case ProgramError.interrupted:
            return 130
        default:
            status = exitCode(for: error).rawValue
            message = fullMessage(for: error)
        }
        if !message.isEmpty {
            let output = status == 0 ? terminal.stdout : terminal.stderr
            try? output.write(message.hasSuffix("\n") ? message : message + "\n")
        }
        return status
    }
}
