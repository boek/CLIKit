import Foundation
public import LibTerminal

/// A source of messages that runs for the lifetime of a program.
public struct Subscription<Message: Sendable>: Sendable {
    enum Source: Sendable {
        case keys(@Sendable (Key) -> Message?)
        case paste(@Sendable (String) -> Message?)
        case mouse(@Sendable (MouseEvent) -> Message?)
        case focus(@Sendable (Bool) -> Message?)
        case windowSize(@Sendable (Terminal.Size) -> Message?)
        /// A task that sends messages. An error it throws is traced and, if `stopsProgramOnError`,
        /// stops the program.
        case stream(@Sendable (@escaping @Sendable (Message) -> Void) async throws -> Void, stopsProgramOnError: Bool)
    }

    let source: Source

    init(_ source: Source) {
        self.source = source
    }

    /// Sends messages from an asynchronous source. Return when the source ends and cooperate
    /// with task cancellation. A thrown error stops the program and is rethrown from `run`.
    public init(_ operation: @escaping @Sendable (_ send: @escaping @Sendable (Message) -> Void) async throws -> Void) {
        source = .stream(operation, stopsProgramOnError: true)
    }

    /// Delivers a message for each element of an asynchronous sequence, such as log lines or
    /// player updates, until the sequence ends. Return nil to skip an element:
    ///
    ///     .stream(Log.updates) { .logged($0) }
    ///
    /// An error thrown by the sequence ends the subscription, but not the program: it's reported
    /// to ``ProgramOptions/trace`` as ``TraceEvent/subscriptionFailed(_:)``.
    public static func stream<Elements: AsyncSequence & Sendable>(
        _ elements: Elements,
        _ transform: @escaping @Sendable (Elements.Element) -> Message?
    ) -> Subscription {
        Subscription(.stream({ send in
            for try await element in elements {
                if let message = transform(element) { send(message) }
            }
        }, stopsProgramOnError: false))
    }

    /// Delivers key presses. Return nil to ignore a key.
    public static func keys(_ transform: @escaping @Sendable (Key) -> Message?) -> Subscription {
        Subscription(.keys(transform))
    }

    /// Delivers pasted text whole, while ``ProgramOptions/bracketedPaste`` is on. Without a paste
    /// subscription, pastes arrive as key presses, one per character.
    public static func paste(_ transform: @escaping @Sendable (String) -> Message?) -> Subscription {
        Subscription(.paste(transform))
    }

    /// Delivers mouse events, while ``ProgramOptions/mouse`` or ``Command/setMouseTracking(_:)`` turns
    /// tracking on.
    public static func mouse(_ transform: @escaping @Sendable (MouseEvent) -> Message?) -> Subscription {
        Subscription(.mouse(transform))
    }

    /// Delivers true when the terminal window gains focus and false when it loses it, while
    /// ``ProgramOptions/reportsFocus`` is on.
    public static func focus(_ transform: @escaping @Sendable (Bool) -> Message?) -> Subscription {
        Subscription(.focus(transform))
    }

    /// Delivers the terminal size at startup, before the first frame is drawn, when the window
    /// resizes, and on `Command.windowSize`.
    public static func windowSize(_ transform: @escaping @Sendable (Terminal.Size) -> Message?) -> Subscription {
        Subscription(.windowSize(transform))
    }

    /// Delivers a message every `interval` until the program exits.
    public static func every(_ interval: Duration, _ message: @escaping @Sendable (Date) -> Message?) -> Subscription {
        Subscription { send in
            let clock = ContinuousClock()
            var deadline = clock.now + interval
            while true {
                try await clock.sleep(until: deadline)
                if let value = message(Date()) { send(value) }
                deadline += interval
            }
        }
    }

    public func map<Other: Sendable>(_ transform: @escaping @Sendable (Message) -> Other) -> Subscription<Other> {
        compactMap { transform($0) }
    }

    public func compactMap<Other: Sendable>(_ transform: @escaping @Sendable (Message) -> Other?) -> Subscription<Other> {
        switch source {
        case .keys(let keys):
            .keys { keys($0).flatMap(transform) }
        case .paste(let paste):
            .paste { paste($0).flatMap(transform) }
        case .mouse(let mouse):
            .mouse { mouse($0).flatMap(transform) }
        case .focus(let focus):
            .focus { focus($0).flatMap(transform) }
        case .windowSize(let size):
            .windowSize { size($0).flatMap(transform) }
        case .stream(let operation, let stopsProgramOnError):
            Subscription<Other>(.stream({ send in
                try await operation { message in
                    if let other = transform(message) { send(other) }
                }
            }, stopsProgramOnError: stopsProgramOnError))
        }
    }
}
