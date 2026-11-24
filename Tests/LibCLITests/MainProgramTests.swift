import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

/// Quits right away, or stops during setup depending on its arguments.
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

    func prepare(terminal: Terminal) async throws {
        if done { throw Exit(0, message: "nothing to do") }
        if bad { throw Exit.usage("bad option") }
        if fail { throw Failure() }
    }

    func initialize() -> (String, Command<Never>?) {
        (text, text == "interrupt" ? .interrupt : .quit)
    }

    func update(_ model: inout String, _ message: Never) -> Command<Never>? {}
    func view(_ model: String) -> String { model }

    func options(terminal: Terminal) -> ProgramOptions {
        ProgramOptions(terminal: terminal, framesPerSecond: 0, handlesSignals: false)
    }
}

private func launch(_ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
    let fake = TestTerminal()
    let errors = Locked(Data())
    let terminal = Terminal(
        stdin: fake.terminal.stdin,
        stdout: fake.terminal.stdout,
        stderr: .init(isTTY: false) { data in errors.withLock { $0.append(data) } }
    )
    let status = await Launched.launch(arguments: arguments, terminal: terminal)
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

@Test func exitDuringSetupPrintsItsMessage() async {
    let done = await launch(["--done"])
    #expect(done.status == 0)
    #expect(done.stdout == "nothing to do\n")

    let bad = await launch(["--bad"])
    #expect(bad.status == 2)
    #expect(bad.stdout.isEmpty)
    #expect(bad.stderr == "bad option\n")
}

@Test func launchReportsErrorsAndInterrupts() async {
    let failure = await launch(["--fail"])
    #expect(failure.status == 1)
    #expect(failure.stderr == "setup failed\n")

    #expect(await launch(["--interrupt"]).status == 130)
}
