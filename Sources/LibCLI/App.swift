public import ArgumentParser
import Foundation
public import LibTerminal

/// A terminal app's entry point, like SwiftUI's `App`. Mark it with `@main` and describe its
/// interface in `body`:
///
///     @main
///     struct Greeter: App {
///         static let configuration = CommandConfiguration(
///             commandName: "greet",
///             abstract: "Greets someone, interactively.",
///             subcommands: [Farewell.self] // `greet farewell`: another app, or a plain command
///         )
///
///         @Option(help: "Who to greet.") var name = "world"
///         @Flag(help: "Shout.") var loud = false
///
///         var body: some Scene {
///             Window { GreetingView(name: name, loud: loud) }
///         }
///     }
///
/// An app is an ArgumentParser `AsyncParsableCommand`: it declares its arguments with `@Argument`,
/// `@Option`, and `@Flag`, and describes itself with `configuration`, so `--help`, usage errors, and
/// subcommands come from ArgumentParser. Pass the arguments to the views that need them.
///
/// CLIKit supplies `main()` and the command's `run()`: they run the scene on the system terminal and
/// exit with 0 on quit, 130 on interrupt, the status given to ``ExitAction``, or 1 after printing any
/// other error. Parsing errors exit with ArgumentParser's status, 64, after printing usage.
///
/// Work with side effects, such as reading a file the arguments name, belongs in a view's
/// ``LibTUI/View/task(_:)``, which can end the app with ``ExitAction`` if it fails.
public protocol App: AsyncParsableCommand {
    associatedtype Body: Scene
    @MainActor @SceneBuilder var body: Body { get }

    /// Called once when the executable starts, before the command line is parsed, for work that must
    /// happen before anything else, such as re-executing the process. Does nothing by default.
    /// App work, including anything that can fail, belongs in tasks instead.
    static func willLaunch()

    /// Runs the app's scene on `terminal`, throwing how it ended: ``Exit``, ``AppError/interrupted``,
    /// or an error from the terminal. The default runs `body`. Implement it to do work around the
    /// scene, such as running it more than once; `main()` reports what it throws with
    /// ``reportEnd(_:on:)``.
    @MainActor func runScene(on terminal: Terminal) async throws
}

/// Ends an app with an exit status and an optional message, thrown by ``Scene/run(on:)`` after
/// ``ExitAction``. An ``App`` exits with the status, printing the message to stdout for status 0
/// and to stderr otherwise.
public struct Exit: Error, Equatable, Sendable {
    public var status: Int32
    public var message: String?

    public init(_ status: Int32 = 0, message: String? = nil) {
        self.status = status
        self.message = message
    }
}

public extension App {
    static func willLaunch() {}

    /// The executable's entry point: calls ``willLaunch()``, then parses the process's arguments
    /// and runs the command they choose on the system terminal, exiting with its status.
    @MainActor
    static func main() async {
        willLaunch()
        let status = await launch(terminal: .system)
        Foundation.exit(status)
    }

    /// Runs the app on the system terminal. ArgumentParser calls this after parsing the command
    /// line; it reports how the app ended and throws `ExitCode` for a nonzero status.
    mutating func run() async throws {
        let status = await Self.launch(Unchecked(value: self))
        if status != 0 { throw ExitCode(status) }
    }

    @MainActor
    private static func launch(_ app: Unchecked<Self>) async -> Int32 {
        await app.value.launch(on: .system)
    }

    /// Runs the parsed app on `terminal`, reports how it ended, and returns the exit status.
    @MainActor
    func launch(on terminal: Terminal) async -> Int32 {
        do {
            try await runScene(on: terminal)
            return 0
        } catch {
            return reportEnd(error, on: terminal)
        }
    }

    /// Parses `arguments` as `main()` would, including any subcommand, and runs the command they
    /// choose on `terminal`, returning the process exit status. Subcommands that aren't apps run as
    /// plain commands.
    /// - Parameter arguments: The arguments after the executable's name. Defaults to the process's.
    @MainActor
    static func launch(arguments: [String]? = nil, terminal: Terminal) async -> Int32 {
        do {
            switch try parseAsRoot(arguments) {
            case let app as any App:
                return await app.launch(on: terminal)
            case var command as any AsyncParsableCommand:
                try await command.run()
            case var command:
                try command.run()
            }
            return 0
        } catch {
            return reportEnd(error, on: terminal)
        }
    }

    /// Runs the app's scene on `terminal`, throwing how it ended: ``Exit``, ``AppError/interrupted``,
    /// or an error from the terminal.
    @MainActor
    func runScene(on terminal: Terminal) async throws {
        try await body.run(on: terminal)
    }

    private func reportEnd(_ error: any Error, on terminal: Terminal) -> Int32 {
        Self.reportEnd(error, on: terminal)
    }

    /// Prints how a command ended and returns its exit status, as `main()` does: an ``Exit``'s own
    /// status and message, 130 for an interrupt, or ArgumentParser's status and message for anything
    /// else, such as a parsing error, help, or an error from the terminal. An ``Exit``'s message goes
    /// to stdout for status 0 and to stderr otherwise.
    static func reportEnd(_ error: any Error, on terminal: Terminal) -> Int32 {
        let status: Int32
        let message: String
        switch error {
        case let request as Exit:
            status = request.status
            message = request.message ?? ""
        case AppError.interrupted:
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

/// Carries the parsed app to the main actor from ArgumentParser's `run()`, where it's the only
/// reference to it.
private struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}
