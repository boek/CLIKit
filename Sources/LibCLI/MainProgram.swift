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
/// The default `main()` parses the command line, calls ``prepare(terminal:)``, runs the program on
/// the system terminal, and exits with 0 on quit, 130 on interrupt, or 1 after printing any other
/// error. Parsing errors exit with ArgumentParser's status, 64, after printing usage.
public protocol MainProgram: Program, ParsableArguments {
    /// Finishes setting up after the arguments are parsed and before the program starts, for work
    /// that can fail, such as reading a file. Throw ``Exit`` to stop without running the program,
    /// for example after doing a non-interactive task. Does nothing by default.
    mutating func prepare(terminal: Terminal) async throws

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
    mutating func prepare(terminal: Terminal) async throws {}

    func options(terminal: Terminal) -> ProgramOptions {
        ProgramOptions(terminal: terminal)
    }

    static func main() async {
        Foundation.exit(await launch(terminal: .system))
    }

    /// Parses `arguments`, then prepares and runs the program, returning the process exit status.
    /// - Parameter arguments: The arguments after the executable's name. Defaults to the process's.
    static func launch(arguments: [String]? = nil, terminal: Terminal) async -> Int32 {
        do {
            var program: Self
            do {
                program = try parse(arguments)
            } catch {
                throw Exit(exitCode(for: error).rawValue, message: fullMessage(for: error))
            }
            try await program.prepare(terminal: terminal)
            try await program.run(program.options(terminal: terminal))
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
