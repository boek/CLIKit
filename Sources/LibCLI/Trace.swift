/// Something the runtime did, for ``SceneConfiguration/trace``.
public enum TraceEvent: Sendable {
    /// Input from the terminal, as decoded: a key, paste, mouse event, focus change, or reply.
    case input(String)
    /// A request from the app, such as quit or println, as the runtime carries it out.
    case action(String)
    /// A frame drawn, with how long it took to build the views, lay them out, and write them.
    case rendered(Duration)
}

/// Hands trace events to the app's hook in order, on a task of their own, so a slow hook never
/// holds up the app. Events are only built when there's a hook.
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
