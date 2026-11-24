import Foundation

/// Something the runtime did, reported to ``ProgramOptions/trace`` for logging or a debug console.
public enum TraceEvent: Sendable {
    /// A message, described with `String(describing:)`, about to be passed to `update`.
    case message(String)
    /// A command starting: one returned from `update` or `initialize`, or a command inside a batch
    /// or sequence. See ``Command/description``.
    case command(String)
    /// A frame drawn, with how long it took to build the view, lay it out, and write it.
    case rendered(Duration)
    /// A subscription stopped because its source threw. Errors from ``Subscription/stream(_:_:)``
    /// end that subscription only; errors from other subscriptions also stop the program.
    case subscriptionFailed(any Error)
}

/// Hands trace events to the program's hook in order, on a task of their own, so a slow hook never
/// holds up the update loop. Events are only built when there's a hook.
struct Tracer: Sendable {
    private let continuation: AsyncStream<TraceEvent>.Continuation?
    private let task: Task<Void, Never>?

    init(_ hook: (@Sendable (TraceEvent) -> Void)?) {
        guard let hook else {
            continuation = nil
            task = nil
            return
        }
        let (events, continuation) = AsyncStream<TraceEvent>.makeStream()
        self.continuation = continuation
        task = Task.detached {
            for await event in events { hook(event) }
        }
    }

    var isOn: Bool { continuation != nil }

    func callAsFunction(_ event: @autoclosure () -> TraceEvent) {
        continuation?.yield(event())
    }

    /// Stops accepting events and waits until the hook has seen every one already sent.
    func finish() async {
        continuation?.finish()
        await task?.value
    }
}
