import Foundation
public import LibTerminal

/// An interactive terminal program in the style of Bubble Tea (The Elm Architecture).
///
/// The runtime calls `initialize` once, then feeds each message to `update`, which changes the
/// model in place, and draws the result of `view`. Keep these functions free of side effects:
/// return a ``Command`` to do work such as I/O or timers, and use ``subscriptions`` to receive
/// keys and window sizes. The program itself holds configuration and dependencies; everything
/// that changes belongs in the model.
public protocol Program {
    associatedtype Model
    associatedtype Message: Sendable
    /// What ``view(_:)`` returns: any ``View``, or a `String` drawn exactly as written.
    associatedtype Content: View

    /// The starting model and an optional command to run at launch.
    func initialize() -> (Model, Command<Message>?)
    /// Applies a message to the model and returns any work to do next.
    func update(_ model: inout Model, _ message: Message) -> Command<Message>?
    /// Draws the model. Build it from views, like a SwiftUI `body`:
    ///
    ///     func view(_ model: Model) -> some View {
    ///         VStack(alignment: .leading) {
    ///             Text("Count: \(model.count)").bold()
    ///             Spacer()
    ///             Text("q quits").faint()
    ///         }
    ///     }
    ///
    /// Views are offered the window's width, and in the alternate screen its height too, so a
    /// `Spacer` can push content to the bottom. Inline, views take only the height they need.
    @ViewBuilder func view(_ model: Model) -> Content
    /// Sources of messages that run until the program exits.
    var subscriptions: [Subscription<Message>] { get }
}

public extension Program {
    var subscriptions: [Subscription<Message>] { [] }
}

public struct ProgramOptions {
    public var terminal: Terminal
    /// Starts in the alternate screen, which is restored on exit. Otherwise renders inline.
    public var altScreen: Bool
    /// The maximum render rate, capped at 120. Zero or less renders after every update.
    public var framesPerSecond: Int
    /// Handles window resizes, SIGINT (interrupt), and SIGTERM or SIGHUP (quit).
    public var handlesSignals: Bool
    /// Delivers pastes whole to ``Subscription/paste(_:)`` instead of as one key per character.
    public var bracketedPaste: Bool
    /// Mouse events to report to ``Subscription/mouse(_:)``. Nil leaves the mouse to the terminal,
    /// so text can be selected as usual.
    public var mouse: MouseTracking?
    /// Reports focus changes to ``Subscription/focus(_:)``.
    public var reportsFocus: Bool
    /// The colors the terminal can show. Views can use any colors; the renderer converts them to
    /// this profile. When nil, it's detected from the environment and whether stdout is a terminal.
    public var colorProfile: ColorProfile?
    /// Called with each message, command, frame, and subscription failure, for logging or a debug
    /// console. It's called in order on a task of its own, so it never holds up the program; `run`
    /// returns once it has seen every event. When nil, the default, nothing is traced, and no
    /// descriptions are built.
    ///
    ///     ProgramOptions(trace: { event in Log.write("\(event)") })
    public var trace: (@Sendable (TraceEvent) -> Void)?

    public init(
        terminal: Terminal = .system,
        altScreen: Bool = false,
        framesPerSecond: Int = 60,
        handlesSignals: Bool = true,
        bracketedPaste: Bool = true,
        mouse: MouseTracking? = nil,
        reportsFocus: Bool = false,
        colorProfile: ColorProfile? = nil,
        trace: (@Sendable (TraceEvent) -> Void)? = nil
    ) {
        self.terminal = terminal
        self.altScreen = altScreen
        self.framesPerSecond = framesPerSecond
        self.handlesSignals = handlesSignals
        self.bracketedPaste = bracketedPaste
        self.mouse = mouse
        self.reportsFocus = reportsFocus
        self.colorProfile = colorProfile
        self.trace = trace
    }
}

/// Which mouse events the terminal reports. Every level includes presses, releases, and the wheel.
public enum MouseTracking: Hashable, Sendable {
    /// Presses, releases, and wheel turns.
    case clicks
    /// Also motion while a button is held.
    case drags
    /// Also motion with no button held.
    case allMotion

    /// The sequence that turns this level on, with SGR encoding for coordinates past column 223.
    var enable: String {
        let mode = switch self {
        case .clicks: 1000
        case .drags: 1002
        case .allMotion: 1003
        }
        return "\u{1B}[?\(mode)h\u{1B}[?1006h"
    }
}

public enum ProgramError: Error, Equatable {
    /// The program ended because of `Command.interrupt` or SIGINT.
    case interrupted
}

public extension Program {
    /// Runs the program until a `Command.quit`, then returns the final model.
    ///
    /// When stdin and stdout are terminals, input is read in raw mode, so Ctrl-C arrives as
    /// the key `.ctrl("c")` rather than a signal. Programs without a key subscription are
    /// interrupted by Ctrl-C so they can't trap the user.
    @discardableResult
    func run(
        _ options: ProgramOptions = ProgramOptions(),
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> Model {
        var loop = ProgramLoop(program: self, options: options)
        let trace = loop.trace
        do {
            let model = if options.terminal.stdout.isTTY {
                try await options.terminal.stdin.withKeyInput { _ in try await loop.run() }
            } else {
                try await loop.run()
            }
            await trace.finish()
            return model
        } catch {
            await trace.finish()
            throw error
        }
    }
}

private enum LoopEvent<Message: Sendable>: Sendable {
    case message(Message)
    case input([InputEvent])
    case resize
    case control(ProgramControl)
    case flush
    case failed(any Error)
}

private struct ProgramLoop<P: Program> {
    typealias Message = P.Message
    typealias Event = LoopEvent<Message>

    let program: P
    let options: ProgramOptions

    private let send: @Sendable (Event) -> Void
    private let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let tasks = TaskSet()
    private let reader: InputReader
    private let frameInterval: Duration?
    private let clock = ContinuousClock()
    let trace: Tracer

    private var renderer: Renderer
    private let queries = QueryRegistry()
    private var keyHandlers: [@Sendable (Key) -> Message?] = []
    private var pasteHandlers: [@Sendable (String) -> Message?] = []
    private var mouseHandlers: [@Sendable (MouseEvent) -> Message?] = []
    private var focusHandlers: [@Sendable (Bool) -> Message?] = []
    private var sizeHandlers: [@Sendable (Terminal.Size) -> Message?] = []
    private var stopObservingSignals: [() -> Void] = []
    private var lastRender: ContinuousClock.Instant?
    private var flushScheduled = false
    private var needsRender = false
    /// Where the mouse regions were in the frame last drawn, for filling in mouse events.
    private var regions: [Region] = []

    init(program: P, options: ProgramOptions) {
        self.program = program
        self.options = options
        (events, continuation) = AsyncStream<Event>.makeStream()
        send = { [continuation] in continuation.yield($0) }
        reader = InputReader(input: options.terminal.stdin)
        let stdout = options.terminal.stdout
        let profile = options.colorProfile
            ?? ColorProfile.detect(environment: ProcessInfo.processInfo.environment, isTTY: stdout.isTTY)
        renderer = Renderer(output: stdout, size: stdout.size, colorProfile: profile)
        frameInterval = options.framesPerSecond > 0 ? .seconds(1) / min(options.framesPerSecond, 120) : nil
        trace = Tracer(options.trace)
    }

    mutating func run(isolation: isolated (any Actor)? = #isolation) async throws -> P.Model {
        do {
            let model = try await loop()
            tearDown()
            return model
        } catch {
            try? renderer.stop()
            tearDown()
            throw error
        }
    }

    private mutating func loop(isolation: isolated (any Actor)? = #isolation) async throws -> P.Model {
        let terminal = options.terminal
        let send = send
        try renderer.start(
            altScreen: options.altScreen,
            bracketedPaste: options.bracketedPaste,
            mouse: options.mouse,
            reportsFocus: options.reportsFocus
        )

        for subscription in program.subscriptions {
            switch subscription.source {
            case .keys(let handler):
                keyHandlers.append(handler)
            case .paste(let handler):
                pasteHandlers.append(handler)
            case .mouse(let handler):
                mouseHandlers.append(handler)
            case .focus(let handler):
                focusHandlers.append(handler)
            case .windowSize(let handler):
                sizeHandlers.append(handler)
            case .stream(let operation, let stopsProgramOnError):
                let trace = trace
                tasks.spawn {
                    do {
                        try await operation { send(.message($0)) }
                    } catch is CancellationError {
                    } catch {
                        trace(.subscriptionFailed(error))
                        if stopsProgramOnError { send(.failed(error)) }
                    }
                }
            }
        }

        if options.handlesSignals {
            stopObservingSignals = [
                terminal.observe(.windowSizeChanged) { send(.resize) },
                terminal.observe(.interrupt) { send(.control(.interrupt)) },
                terminal.observe(.terminate) { send(.control(.quit)) },
            ]
        }
        if !keyHandlers.isEmpty || terminal.stdin.isTTY {
            reader.start(
                deliver: { send(.input($0)) },
                end: { send(.control(.quit)) },
                fail: { send(.failed($0)) }
            )
        }

        var (model, command) = program.initialize()
        execute(command)
        // The starting size reaches the model before the first frame, so anything sized from the
        // window, such as a viewport's height, is right from the start.
        if terminal.stdout.isTTY { resize(&model) }
        try render(model)

        var interrupted = false
        var exitRequest: Exit?
        loop: for await event in events {
            switch event {
            case .message(let message):
                apply(message, to: &model)
            case .input(let inputs):
                for input in inputs {
                    switch input {
                    case .key(let key):
                        if keyHandlers.isEmpty && key == .ctrl("c") {
                            interrupted = true
                            break loop
                        }
                        deliver(key, to: keyHandlers, model: &model)
                    case .paste(let text):
                        if pasteHandlers.isEmpty {
                            // Without a paste subscription, a paste types each character.
                            for scalar in text.unicodeScalars {
                                deliver(scalar == "\n" ? .enter : .character(scalar), to: keyHandlers, model: &model)
                            }
                        } else {
                            deliver(text, to: pasteHandlers, model: &model)
                        }
                    case .mouse(var event):
                        guard !mouseHandlers.isEmpty else { break }
                        event.regions = regions.ids(atColumn: event.column, row: event.row)
                        deliver(event, to: mouseHandlers, model: &model)
                    case .focus(let focused):
                        deliver(focused, to: focusHandlers, model: &model)
                    case .reply(let reply):
                        queries.receive(reply)
                    }
                }
            case .resize:
                resize(&model)
            case .control(let control):
                switch control {
                case .quit: break loop
                case .interrupt:
                    interrupted = true
                    break loop
                case .exit(let request):
                    exitRequest = request
                    break loop
                default: try perform(control)
                }
            case .flush:
                flushScheduled = false
            case .failed(let error):
                throw error
            }
            try renderIfNeeded(model)
        }

        try renderer.render(frame(model))
        try renderer.stop()
        if interrupted { throw ProgramError.interrupted }
        if let exitRequest { throw exitRequest }
        return model
    }

    /// The view as text for the renderer. Strings are drawn as written; other views are laid out in
    /// the window's width, and also its height in the alternate screen. In the alternate screen,
    /// with a mouse subscription, it also records where the mouse regions were drawn: the frame
    /// starts at the top-left corner there, so rows on screen are rows in the frame.
    private mutating func frame(_ model: P.Model) -> String {
        let view = program.view(model)
        regions = []
        if let text = view as? String { return text }
        let size = renderer.size
        let width = size.columns > 0 ? size.columns : nil
        let height = renderer.isAltScreen && size.rows > 0 ? size.rows : nil
        guard renderer.isAltScreen && !mouseHandlers.isEmpty else {
            return view.render(width: width, height: height)
        }
        let frame = view.renderWithRegions(width: width, height: height)
        regions = frame.regions
        return frame.text
    }

    private mutating func deliver<Value>(_ value: Value, to handlers: [@Sendable (Value) -> Message?], model: inout P.Model) {
        for handler in handlers {
            if let message = handler(value) { apply(message, to: &model) }
        }
    }

    private mutating func apply(_ message: Message, to model: inout P.Model) {
        trace(.message(String(describing: message)))
        execute(program.update(&model, message))
        needsRender = true
    }

    private func execute(_ command: Command<Message>?) {
        guard let command else { return }
        let send = send
        // Handle controls in order with the messages already queued.
        if case .control(let control) = command.operation {
            trace(.command(command.description))
            send(.control(control))
            return
        }
        let queries = queries
        let trace = trace
        tasks.spawn { await runCommand(command, send: send, queries: queries, trace: trace) }
    }

    private mutating func perform(_ control: ProgramControl) throws {
        switch control {
        case .quit, .interrupt, .exit: break
        case .enterAltScreen: try renderer.enterAltScreen()
        case .exitAltScreen: try renderer.exitAltScreen()
        case .clearScreen: try renderer.clearScreen()
        case .hideCursor: try renderer.hideCursor()
        case .showCursor: try renderer.showCursor()
        case .setWindowTitle(let title): try renderer.setWindowTitle(title)
        case .println(let text): renderer.println(text)
        case .requestWindowSize: send(.resize)
        case .setMouseTracking(let tracking): try renderer.setMouseTracking(tracking)
        case .writeControlSequence(let sequence):
            try renderer.writeControlSequence(sequence)
            return
        }
        needsRender = true
    }

    /// Tells the renderer and the size subscriptions the window's current size.
    private mutating func resize(_ model: inout P.Model) {
        var size = options.terminal.stdout.size
        renderer.resize(size)
        needsRender = true
        // Size subscriptions always get a usable size: 80×24 where the terminal doesn't say.
        if size.columns <= 0 { size.columns = 80 }
        if size.rows <= 0 { size.rows = 24 }
        for handler in sizeHandlers {
            if let message = handler(size) { apply(message, to: &model) }
        }
    }

    /// Renders now if a frame is due, otherwise schedules one flush for when it is.
    private mutating func renderIfNeeded(_ model: P.Model) throws {
        guard needsRender, !flushScheduled else { return }
        if let frameInterval, let lastRender {
            let wait = frameInterval - (clock.now - lastRender)
            if wait > .zero {
                flushScheduled = true
                let send = send
                tasks.spawn {
                    try? await Task.sleep(for: wait)
                    send(.flush)
                }
                return
            }
        }
        try render(model)
    }

    private mutating func render(_ model: P.Model) throws {
        let start = clock.now
        try renderer.render(frame(model))
        lastRender = clock.now
        needsRender = false
        if trace.isOn { trace(.rendered(clock.now - start)) }
    }

    private mutating func tearDown() {
        reader.stop()
        tasks.cancelAll()
        queries.close()
        stopObservingSignals.forEach { $0() }
        stopObservingSignals = []
        continuation.finish()
    }
}

/// Runs a command, tracing each one that does work as it starts: batches and sequences are traced
/// as the commands inside them.
private func runCommand<Message: Sendable>(
    _ command: Command<Message>,
    send: @escaping @Sendable (LoopEvent<Message>) -> Void,
    queries: QueryRegistry,
    trace: Tracer
) async {
    switch command.operation {
    case .batch, .sequence: break
    default: trace(.command(command.description))
    }
    switch command.operation {
    case .perform(let operation):
        if let message = await operation(), !Task.isCancelled { send(.message(message)) }
    case .control(let control):
        send(.control(control))
    case .query(let query, let timeout, let makeMessage):
        let reply = await queries.ask(query, timeout: timeout) { send(.control(.writeControlSequence($0))) }
        if let message = makeMessage(reply), !Task.isCancelled { send(.message(message)) }
    case .batch(let commands):
        await withTaskGroup(of: Void.self) { group in
            for command in commands {
                group.addTask { await runCommand(command, send: send, queries: queries, trace: trace) }
            }
        }
    case .sequence(let commands):
        for command in commands where !Task.isCancelled {
            await runCommand(command, send: send, queries: queries, trace: trace)
        }
    }
}

/// Matches terminal replies to the queries waiting for them.
///
/// Each query is sent followed by a device attributes request, the sentinel. Terminals answer in
/// order, so a device attributes reply belongs to the oldest query still waiting for its sentinel:
/// if that query hasn't been answered yet, it never will be.
private final class QueryRegistry: @unchecked Sendable {
    private struct Entry {
        let id: Int
        let query: TerminalQuery
        var resume: ((TerminalReply?) -> Void)?
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var nextID = 0
    private var isClosed = false

    /// Sends the query with `write` and waits for its answer, or nil.
    func ask(_ query: TerminalQuery, timeout: Duration, write: @Sendable (String) -> Void) async -> TerminalReply? {
        await withCheckedContinuation { (continuation: CheckedContinuation<TerminalReply?, Never>) in
            let id: Int? = lock.withLock {
                guard !isClosed else { return nil }
                let id = nextID
                nextID += 1
                entries.append(Entry(id: id, query: query, resume: { continuation.resume(returning: $0) }))
                return id
            }
            guard let id else {
                continuation.resume(returning: nil)
                return
            }
            write(query.request + (query == .deviceAttributes ? "" : ANSI.requestDeviceAttributes))
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.expire(id)
            }
        }
    }

    func receive(_ reply: TerminalReply) {
        let resume: (() -> Void)? = lock.withLock {
            if case .deviceAttributes = reply {
                guard !entries.isEmpty else { return nil }
                let entry = entries.removeFirst()
                let answer: TerminalReply? = entry.query == .deviceAttributes ? reply : nil
                return entry.resume.map { resume in { resume(answer) } }
            }
            guard let index = entries.firstIndex(where: { $0.resume != nil && $0.query.isAnswered(by: reply) }) else {
                return nil
            }
            // Keep the entry until its sentinel arrives, so later replies stay matched up.
            let resume = entries[index].resume
            entries[index].resume = nil
            return resume.map { resume in { resume(reply) } }
        }
        resume?()
    }

    private func expire(_ id: Int) {
        let resume: ((TerminalReply?) -> Void)? = lock.withLock {
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
            let resume = entries[index].resume
            entries[index].resume = nil
            return resume
        }
        resume?(nil)
    }

    /// Answers every waiting query with nil and refuses new ones.
    func close() {
        let waiting: [(TerminalReply?) -> Void] = lock.withLock {
            isClosed = true
            defer { entries.removeAll() }
            return entries.compactMap(\.resume)
        }
        waiting.forEach { $0(nil) }
    }
}

/// Unstructured tasks that are cancelled, but not awaited, when the program exits.
private final class TaskSet: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var nextID = 0
    private var isCancelled = false

    func spawn(_ operation: @escaping @Sendable () async -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled else { return }
        let id = nextID
        nextID += 1
        // The task can't remove itself until the lock is released after insertion.
        tasks[id] = Task.detached { [self] in
            await operation()
            lock.withLock { _ = tasks.removeValue(forKey: id) }
        }
    }

    func cancelAll() {
        let running = lock.withLock {
            isCancelled = true
            defer { tasks.removeAll() }
            return tasks.values
        }
        running.forEach { $0.cancel() }
    }
}

/// Decodes keys from the terminal on a dedicated thread, since reads block.
private final class InputReader: @unchecked Sendable {
    private static let pollInterval: Duration = .milliseconds(50)

    // Only touched by the reader thread once started.
    private let input: Terminal.Input
    private let lock = NSLock()
    private var isStopped = false
    private var isStarted = false
    private let finished = DispatchSemaphore(value: 0)

    init(input: Terminal.Input) {
        self.input = input
    }

    /// Delivers decoded input until stopped. At end of input, such as when the terminal hangs up,
    /// calls `end`, since no more keys can arrive.
    func start(
        deliver: @escaping @Sendable ([InputEvent]) -> Void,
        end: @escaping @Sendable () -> Void,
        fail: @escaping @Sendable (any Error) -> Void
    ) {
        isStarted = true
        let thread = Thread { [self] in
            defer { finished.signal() }
            do {
                if try read(deliver: deliver), !stopped { end() }
            } catch {
                if !stopped { fail(error) }
            }
        }
        thread.name = "LibCLI input"
        thread.start()
    }

    /// Stops reading. When the input supports waiting, blocks until the thread exits so it
    /// can't consume input meant for whatever runs after the program.
    func stop() {
        guard isStarted else { return }
        isStarted = false
        lock.withLock { isStopped = true }
        if input.supportsWaiting { finished.wait() }
    }

    private var stopped: Bool { lock.withLock { isStopped } }

    /// Reads until stopped or end of input, returning whether input ended.
    private func read(deliver: @Sendable ([InputEvent]) -> Void) throws -> Bool {
        var decoder = InputDecoder()
        func emit(_ events: [InputEvent]) {
            if !events.isEmpty { deliver(events) }
        }
        while !stopped {
            // A pending ESC with no input within one interval is the Escape key itself.
            guard try input.waitForInput(timeout: Self.pollInterval) else {
                emit(decoder.flush())
                continue
            }
            let data = try input.read(upToCount: 4096)
            guard !stopped else { return false }
            guard !data.isEmpty else {
                emit(decoder.flush())
                return true
            }
            emit(decoder.decode(data))
        }
        return false
    }
}
