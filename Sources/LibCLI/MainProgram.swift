public import ArgumentParser
import Foundation
public import LibTerminal

/// A ``Program`` that can be an executable's entry point. Mark the type, or an extension of it in
/// the executable target, with `@main`:
///
///     @main extension MyProgram {}
///
/// A main program declares its command-line arguments with ArgumentParser's `@Argument`, `@Option`,
/// and `@Flag`, so `--help` and usage errors come for free:
///
///     @main
///     struct Greeter: MainProgram {
///         @Argument(help: "Who to greet.") var name = "world"
///         @Flag(help: "Shout.") var loud = false
///         // initialize, update, and view
///     }
///
/// The default `main()` parses the command line, runs the program on the system terminal, and exits
/// with 0 on quit, 130 on interrupt, the status given to ``Command/exit(_:message:)``, or 1 after
/// printing any other error. Parsing errors exit with ArgumentParser's status, 64, after printing
/// usage.
///
/// Work with side effects, such as reading a file the arguments name, belongs in commands like any
/// other: start it from `initialize`, and end with ``Command/exit(_:message:)`` if it fails.
public protocol MainProgram: Program, ParsableArguments {
    /// How to run the program, such as in the alternate screen or with the mouse. Defaults to
    /// ``ProgramOptions``' defaults. The program runs on the terminal it's launched on, whatever
    /// `terminal` this holds.
    var options: ProgramOptions { get }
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

    static func main() async {
        Foundation.exit(await launch(terminal: .system))
    }

    /// Parses `arguments` and runs the program, returning the process exit status.
    /// - Parameter arguments: The arguments after the executable's name. Defaults to the process's.
    static func launch(arguments: [String]? = nil, terminal: Terminal) async -> Int32 {
        do {
            let program: Self
            do {
                program = try parse(arguments)
            } catch {
                throw Exit(exitCode(for: error).rawValue, message: fullMessage(for: error))
            }
            var options = program.options
            options.terminal = terminal
            try await program.run(options)
            return 0
        } catch let request as Exit {
            if let message = request.message, !message.isEmpty {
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
