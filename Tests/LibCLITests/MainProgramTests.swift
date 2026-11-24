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

    let text: String

    init(invocation: Invocation, terminal: Terminal) async throws {
        switch invocation.arguments.first {
        case "--help": throw Exit(0, message: "usage")
        case "--bad": throw Exit.usage("bad option")
        case "--fail": throw Failure()
        case "--interrupt": text = "interrupt"
        default: text = invocation.arguments.joined(separator: " ")
        }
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
    let invocation = Invocation(executable: "test", arguments: arguments, environment: [:],
                                workingDirectory: "/", terminal: terminal.capabilities)
    let status = await Launched.launch(invocation, terminal: terminal)
    return (status, fake.text, String(decoding: errors.current, as: UTF8.self))
}

@Test func launchRunsTheProgramAndExitsZero() async {
    let result = await launch(["hello", "world"])

    #expect(result.status == 0)
    #expect(Screen(result.stdout).visibleLines == ["hello world"])
    #expect(result.stderr.isEmpty)
}

@Test func exitDuringSetupPrintsItsMessage() async {
    let help = await launch(["--help"])
    #expect(help.status == 0)
    #expect(help.stdout == "usage\n")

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
