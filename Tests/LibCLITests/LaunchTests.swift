import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

/// Quits right away, or ends another way depending on its arguments.
private struct Launched: App {
    @Argument var words: [String] = []
    @Flag var done = false
    @Flag var bad = false
    @Flag var interrupt = false

    var body: some Scene {
        Window { Ending(text: interrupt ? "interrupt" : words.joined(separator: " "), done: done, bad: bad, interrupt: interrupt) }
            .framesPerSecond(0)
            .handlesSignals(false)
    }
}

private struct Ending: View {
    let text: String
    let done: Bool
    let bad: Bool
    let interrupt: Bool
    @Environment(\.quit) private var quit
    @Environment(\.exit) private var exit
    @Environment(\.interrupt) private var interruptAction

    var body: some View {
        text.task {
            if done {
                exit(0, message: "nothing to do")
            } else if bad {
                exit(64, message: "bad option")
            } else if interrupt {
                interruptAction()
            } else {
                quit()
            }
        }
    }
}

private func launch(_ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
    await launch(Launched.self, arguments)
}

private func launch<A: App>(_ type: A.Type, _ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
    let fake = TestTerminal()
    let errors = Locked(Data())
    let terminal = Terminal(
        stdin: fake.terminal.stdin,
        stdout: fake.terminal.stdout,
        stderr: .init(isTTY: false) { data in errors.withLock { $0.append(data) } }
    )
    let status = await A.launch(arguments: arguments, terminal: terminal)
    return (status, fake.text, String(decoding: errors.current, as: UTF8.self))
}

@Test func launchRunsTheAppAndExitsZero() async {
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

@Test func exitActionsEndWithTheirStatusAndMessage() async {
    let done = await launch(["--done"])
    #expect(done.status == 0)
    #expect(done.stdout.hasSuffix("nothing to do\n"), "The message follows the final frame")
    #expect(done.stderr.isEmpty)

    let bad = await launch(["--bad"])
    #expect(bad.status == 64)
    #expect(!bad.stdout.contains("bad option"))
    #expect(bad.stderr == "bad option\n")
}

@Test func interruptsExitWith130() async {
    #expect(await launch(["--interrupt"]).status == 130)
}

// MARK: Commands

/// An app with a name, description, and subcommands: another app and a plain command.
private struct Tool: App {
    static let configuration = CommandConfiguration(
        commandName: "tool",
        abstract: "Does things interactively.",
        discussion: "Set TOOL_LOG to a file to log to it.",
        subcommands: [Child.self, Plain.self]
    )

    @Flag var verbose = false

    var body: some Scene {
        Window { Ending(text: verbose ? "tool, verbosely" : "tool", done: false, bad: false, interrupt: false) }
            .framesPerSecond(0)
            .handlesSignals(false)
    }
}

private struct Child: App {
    static let configuration = CommandConfiguration(abstract: "Another interface.")

    var body: some Scene {
        Window { Ending(text: "child", done: false, bad: false, interrupt: false) }
            .framesPerSecond(0)
            .handlesSignals(false)
    }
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

@Test func subcommandsRunTheAppOrCommandTheyName() async {
    let tool = await launch(Tool.self, ["--verbose"])
    #expect(tool.status == 0)
    #expect(Screen(tool.stdout).visibleLines == ["tool, verbosely"], "With no subcommand, the app itself runs")

    let child = await launch(Tool.self, ["child"])
    #expect(child.status == 0)
    #expect(Screen(child.stdout).visibleLines == ["child"], "An app subcommand runs on the same terminal")

    #expect(await launch(Tool.self, ["plain"]).status == 3, "A plain subcommand runs as a command")
}

/// Runs its scene twice, as an app with work around its scene might, counting the runs.
private struct Twice: App {
    nonisolated(unsafe) static var runs = 0

    var body: some Scene {
        Window { Ending(text: "run", done: false, bad: false, interrupt: false) }
            .framesPerSecond(0)
            .handlesSignals(false)
    }

    func runScene(on terminal: Terminal) async throws {
        try await body.run(on: terminal)
        Self.runs += 1
        try await body.run(on: terminal)
        Self.runs += 1
        throw Exit(3, message: "ran twice")
    }
}

@Test func appsCanRunTheirSceneTheirOwnWay() async {
    let result = await launch(Twice.self, [])
    #expect(Twice.runs == 2)
    #expect(result.status == 3)
    #expect(result.stderr == "ran twice\n")
}

@Test func reportingHowARunEndedMatchesMain() {
    let fake = TestTerminal()
    let errors = Locked(Data())
    let terminal = Terminal(
        stdin: fake.terminal.stdin,
        stdout: fake.terminal.stdout,
        stderr: .init(isTTY: false) { data in errors.withLock { $0.append(data) } }
    )
    #expect(Launched.reportEnd(Exit(0, message: "fine"), on: terminal) == 0)
    #expect(fake.text == "fine\n")
    #expect(Launched.reportEnd(AppError.interrupted, on: terminal) == 130)
    #expect(Launched.reportEnd(CocoaError(.fileNoSuchFile), on: terminal) == 1)
    #expect(String(decoding: errors.current, as: UTF8.self).hasPrefix("Error: "))
}
