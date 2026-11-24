import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

/// Counts messages from a stream and quits on "q".
private struct Traced: Program {
    var lines: AsyncThrowingStream<String, any Error>

    enum Message: Sendable, CustomStringConvertible {
        case line(String)
        case failed(String)
        case quit

        var description: String {
            switch self {
            case .line(let line): "line(\(line))"
            case .failed(let reason): "failed(\(reason))"
            case .quit: "quit"
            }
        }
    }

    struct Failure: Error {}

    func initialize() -> ([String], Command<Message>?) {
        ([], Command(catching: { throw Failure() }, failure: { _ in .failed("boom") }))
    }

    func update(_ lines: inout [String], _ message: Message) -> Command<Message>? {
        switch message {
        case .line(let line): lines.append(line)
        case .failed(let reason): lines.append("failed: \(reason)")
        case .quit: return .sequence(.message(.line("bye")), .quit)
        }
        return nil
    }

    func view(_ lines: [String]) -> String { lines.joined(separator: "\n") }

    var subscriptions: [Subscription<Message>] {
        [
            .stream(lines) { .line($0) },
            .keys { $0 == .character("q") ? .quit : nil },
        ]
    }
}

@Test func streamsDeliverEachElementAndTracedErrorsEndOnlyTheSubscription() async throws {
    let (lines, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
    let events = Locked<[String]>([])
    let terminal = TestTerminal()
    var options = terminal.options
    options.handlesSignals = false
    options.trace = { event in
        let text = switch event {
        case .message(let message): "message \(message)"
        case .command(let command): "command \(command)"
        case .rendered: "rendered"
        case .subscriptionFailed(let error): "subscriptionFailed \(type(of: error))"
        }
        events.withLock { $0.append(text) }
    }

    let model = try await terminal.run(Traced(lines: lines), options: options) { terminal in
        try await terminal.waitFor(text: "failed: boom")
        continuation.yield("one")
        try await terminal.waitFor(text: "one")
        continuation.finish(throwing: Traced.Failure())
        try await Task.sleep(for: .milliseconds(50))
        terminal.press(.character("q"))
    }

    #expect(model == ["failed: boom", "one", "bye"], "The program kept running after the stream failed")
    let traced = events.current
    #expect(traced.contains { $0.hasPrefix("command perform (LibCLITests/TraceTests.swift:") }, "Commands say where they were made")
    #expect(traced.contains("message failed(boom)"))
    #expect(traced.contains("message line(one)"))
    #expect(traced.contains("subscriptionFailed Failure"))
    #expect(traced.contains("rendered"))
    #expect(traced.contains("command quit"), "Commands inside sequences are traced as they start")
    let message = try #require(traced.firstIndex(of: "message line(one)"))
    #expect(traced[..<message].contains("message failed(boom)"), "Events arrive in order")
}

@Test func catchingCommandsDeliverResultsOrFailures() async {
    let success = Command<String>(catching: { "found" }, failure: { _ in "failed" })
    #expect(await success.messages() == ["found"])

    struct Failure: Error {}
    let failure = Command<String>(catching: { throw Failure() }, failure: { "failed: \(type(of: $0))" })
    #expect(await failure.messages() == ["failed: Failure"])

    let cancelled = Command<String>(catching: { throw CancellationError() }, failure: { _ in "failed" })
    #expect(await cancelled.messages().isEmpty, "Cancellation isn't a failure")
}

@Test func commandsDescribeThemselvesForTraces() {
    let command = Command<String>.sequence(.writeControlSequence("\u{1B}_Gabc\u{1B}\\"), .exit(1, message: "no"))
    #expect(command.description == "sequence(writeControlSequence(8 bytes), exit(1, \"no\"))")
    #expect(Command<String>.query(.backgroundColor) { _ in nil }.description == "query(backgroundColor)")
}
