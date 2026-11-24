import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

/// Quits right away, or ends another way depending on its arguments.
private struct Launched: MainProgram {
    struct Failure: Error, CustomStringConvertible {
        var description: String { "setup failed" }
    }

    @Argument var words: [String] = []
    @Flag var done = false
    @Flag var bad = false
    @Flag var fail = false
    @Flag var interrupt = false

    var text: String { interrupt ? "interrupt" : words.joined(separator: " ") }

    func initialize() -> (String, Command<Never>?) {
        if done { return (text, .exit(0, message: "nothing to do")) }
        if bad { return (text, .exit(64, message: "bad option")) }
        if fail { return (text, nil) }
        return (text, interrupt ? .interrupt : .quit)
    }

    /// With `--fail`, a source of messages fails, as a runtime error.
    var subscriptions: [Subscription<Never>] {
        fail ? [Subscription { _ in throw Failure() }] : []
    }

    func update(_ model: inout String, _ message: Never) -> Command<Never>? {}
    func view(_ model: String) -> String { model }

    var options: ProgramOptions { ProgramOptions(framesPerSecond: 0, handlesSignals: false) }
}

private func launch(_ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
    await launch(Launched.self, arguments)
}

private func launch<P: MainProgram>(_ type: P.Type, _ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
    let fake = TestTerminal()
    let errors = Locked(Data())
    let terminal = Terminal(
        stdin: fake.terminal.stdin,
        stdout: fake.terminal.stdout,
        stderr: .init(isTTY: false) { data in errors.withLock { $0.append(data) } }
    )
    let status = await P.launch(arguments: arguments, terminal: terminal)
    return (status, fake.text, String(decoding: errors.current, as: UTF8.self))
}

@Test func launchRunsTheProgramAndExitsZero() async {
    let result = await launch(["hello", "world"])

    #expect(result.status == 0)
    #expect(Screen(result.stdout).visibleLines == ["hello world"])
    #expect(result.stderr.isEmpty)
}

@Test func helpPrintsUsageAndExitsZero() async {
    let help = await launch(["--help"])
    #expect(help.status == 0)
    #expect(help.stdout.contains("USAGE:"))
    #expect(help.stdout.contains("--interrupt"))
    #expect(help.stderr.isEmpty)
}

@Test func invalidArgumentsPrintUsageToStderr() async {
    let result = await launch(["--nope"])
    #expect(result.status == 64)
    #expect(result.stdout.isEmpty)
    #expect(result.stderr.contains("Unknown option '--nope'"))
}

@Test func exitCommandsEndWithTheirStatusAndMessage() async {
    let done = await launch(["--done"])
    #expect(done.status == 0)
    #expect(done.stdout.hasSuffix("nothing to do\n"), "The message follows the final frame")
    #expect(done.stderr.isEmpty)

    let bad = await launch(["--bad"])
    #expect(bad.status == 64)
    #expect(!bad.stdout.contains("bad option"))
    #expect(bad.stderr == "bad option\n")
}

@Test func launchReportsErrorsAndInterrupts() async {
    let failure = await launch(["--fail"])
    #expect(failure.status == 1)
    #expect(failure.stderr == "Error: setup failed\n", "Other errors are printed as ArgumentParser does and exit with 1")

    #expect(await launch(["--interrupt"]).status == 130)
}

// MARK: Commands

/// A program with a name, description, and subcommands: another program and a plain command.
private struct Tool: MainProgram {
    static let configuration = CommandConfiguration(
        commandName: "tool",
        abstract: "Does things interactively.",
        discussion: "Set TOOL_LOG to a file to log to it.",
        subcommands: [Child.self, Plain.self]
    )

    @Flag var verbose = false

    func initialize() -> (String, Command<Never>?) { (verbose ? "tool, verbosely" : "tool", .quit) }
    func update(_ model: inout String, _ message: Never) -> Command<Never>? {}
    func view(_ model: String) -> String { model }
    var options: ProgramOptions { ProgramOptions(framesPerSecond: 0, handlesSignals: false) }
}

private struct Child: MainProgram {
    static let configuration = CommandConfiguration(abstract: "Another interface.")

    func initialize() -> (String, Command<Never>?) { ("child", .quit) }
    func update(_ model: inout String, _ message: Never) -> Command<Never>? {}
    func view(_ model: String) -> String { model }
    var options: ProgramOptions { ProgramOptions(framesPerSecond: 0, handlesSignals: false) }
}

private struct Plain: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "A task with no interface.")

    func run() async throws { throw ExitCode(3) }
}

@Test func helpShowsTheCommandsConfiguration() async {
    let help = await launch(Tool.self, ["--help"])
    #expect(help.status == 0)
    #expect(help.stdout.contains("USAGE: tool"))
    #expect(help.stdout.contains("Does things interactively."))
    #expect(help.stdout.contains("TOOL_LOG"))
    #expect(help.stdout.contains("child") && help.stdout.contains("plain"), "Subcommands are listed")
}

@Test func subcommandsRunTheProgramOrCommandTheyName() async {
    let tool = await launch(Tool.self, ["--verbose"])
    #expect(tool.status == 0)
    #expect(Screen(tool.stdout).visibleLines == ["tool, verbosely"], "With no subcommand, the program itself runs")

    let child = await launch(Tool.self, ["child"])
    #expect(child.status == 0)
    #expect(Screen(child.stdout).visibleLines == ["child"], "A program subcommand runs on the same terminal")

    #expect(await launch(Tool.self, ["plain"]).status == 3, "A plain subcommand runs as a command")
}
