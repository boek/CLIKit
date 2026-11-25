import Foundation
public import LibTerminal
import LibTUI
import Observation

public enum AppError: Error, Equatable {
    /// The app ended because of Ctrl-C, SIGINT, or ``InterruptAction``.
    case interrupted
}

extension Scene {
    /// Runs the scene on a terminal until it quits.
    ///
    /// When stdin and stdout are terminals, input is read in raw mode, so Ctrl-C arrives as a key
    /// rather than a signal. Ctrl-C that no handler uses still interrupts, so an app can't trap the
    /// user.
    ///
    /// - Throws: ``AppError/interrupted`` after an interrupt, ``Exit`` after ``ExitAction``, and any
    ///   error writing to the terminal.
    public func run(on terminal: Terminal = .system) async throws {
        let scene = resolved()
        let keyInput = terminal.stdout.isTTY ? try terminal.stdin.beginKeyInputSession() : nil
        let host = AppHost(scene: scene, terminal: terminal, keyInput: keyInput)
        let trace = host.trace
        do {
            try await host.run()
            try keyInput?.end()
            await trace.finish()
        } catch {
            try? keyInput?.end()
            await trace.finish()
            throw error
        }
    }
}

private enum HostEvent: Sendable {
    case input([InputEvent])
    case resize
    case invalidate
    /// A request from outside the views, such as a signal or the end of input.
    case control(TerminalControl)
    /// Requests from the views are waiting in the request queue.
    case requests
    case flush
    case failed(any Error)
}

/// Requests from the views, carried out in order as soon as the event that caused them is done,
/// ahead of events that arrived meanwhile: a key that prints and quits prints before a quit for the
/// end of input that came after it.
private final class RequestQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [TerminalControl] = []
    private var isClosed = false

    /// Adds a request, returning false once the app has ended.
    func append(_ request: TerminalControl) -> Bool {
        lock.withLock {
            guard !isClosed else { return false }
            requests.append(request)
            return true
        }
    }

    func drain() -> [TerminalControl] {
        lock.withLock {
            defer { requests.removeAll() }
            return requests
        }
    }

    /// Refuses new requests, returning those never carried out.
    func close() -> [TerminalControl] {
        lock.withLock {
            isClosed = true
            defer { requests.removeAll() }
            return requests
        }
    }
}

/// Whether another process has the terminal, read by signal handlers on other threads.
private final class SuspendedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// Runs a scene: reads input, hands it to the views' handlers, and draws a frame after each change.
@MainActor
final class AppHost {
    private let scene: ResolvedScene
    private let configuration: SceneConfiguration
    private let terminal: Terminal
    private let graph = ViewGraph()

    private let send: @Sendable (HostEvent) -> Void
    private let events: AsyncStream<HostEvent>
    private let continuation: AsyncStream<HostEvent>.Continuation
    private let tasks = TaskSet()
    private var reader: InputReader
    private let keyInput: Terminal.KeyInputSession?
    private let suspended = SuspendedFlag()
    private let queries = QueryRegistry()
    private let requests = RequestQueue()
    private let frameInterval: Duration?
    private let clock = ContinuousClock()
    let trace: Tracer

    private var renderer: Renderer
    private var stopObservingSignals: [() -> Void] = []
    private var lastRender: ContinuousClock.Instant?
    private var flushScheduled = false
    private var needsRender = false
    private var invalidationPending = false
    private var isWindowFocused = true
    /// Where the views' mouse regions were in the frame last drawn, for filling in mouse events.
    private var regions: [Region] = []

    init(scene: ResolvedScene, terminal: Terminal, keyInput: Terminal.KeyInputSession?) {
        self.scene = scene
        configuration = scene.configuration
        self.terminal = terminal
        self.keyInput = keyInput
        (events, continuation) = AsyncStream<HostEvent>.makeStream()
        send = { [continuation] in continuation.yield($0) }
        reader = InputReader(input: terminal.stdin)
        let stdout = terminal.stdout
        let profile = configuration.colorProfile
            ?? ColorProfile.detect(environment: ProcessInfo.processInfo.environment, isTTY: stdout.isTTY)
        renderer = Renderer(output: stdout, size: stdout.size, colorProfile: profile)
        frameInterval = configuration.framesPerSecond > 0 ? .seconds(1) / min(configuration.framesPerSecond, 120) : nil
        trace = Tracer(configuration.trace)
    }

    func run() async throws {
        do {
            try await loop()
            tearDown()
        } catch {
            try? renderer.stop()
            tearDown()
            throw error
        }
    }

    private func loop() async throws {
        let send = send
        try renderer.start(
            altScreen: configuration.presentation == .fullScreen,
            bracketedPaste: configuration.bracketedPaste,
            mouse: configuration.mouse,
            reportsFocus: configuration.reportsFocus
        )
        graph.onInvalidate = { [weak self] in self?.invalidate() }
        installEnvironment()

        if configuration.handlesSignals {
            // While another process has the terminal, Ctrl-C is its, and the size is read again after.
            let suspended = suspended
            stopObservingSignals = [
                terminal.observe(.windowSizeChanged) { if !suspended.isSet { send(.resize) } },
                terminal.observe(.interrupt) { if !suspended.isSet { send(.control(.interrupt)) } },
                terminal.observe(.terminate) { send(.control(.quit)) },
            ]
        }

        // The starting size reaches the views before the first frame.
        if terminal.stdout.isTTY { resize() }
        try render()
        startReading()

        var ending: Ending?
        loop: for await event in events {
            switch event {
            case .input(let inputs):
                for input in inputs {
                    if trace.isOn { trace(.input(String(describing: input))) }
                    if case .interrupt = handle(input) {
                        ending = .interrupted
                    } else {
                        ending = try await performRequests()
                    }
                    if ending != nil { break loop }
                }
            case .resize:
                resize()
            case .invalidate:
                invalidationPending = false
                needsRender = true
            case .control(let control):
                ending = try await performRequests()
                if ending == nil { ending = try await perform(control) }
            case .requests:
                ending = try await performRequests()
            case .flush:
                flushScheduled = false
            case .failed(let error):
                throw error
            }
            if ending != nil { break loop }
            try renderIfNeeded()
        }

        try render()
        try renderer.stop()
        switch ending {
        case .interrupted: throw AppError.interrupted
        case .exit(let request): throw request
        case .quit, nil: break
        }
    }

    private enum Ending {
        case quit
        case interrupted
        case exit(Exit)
    }

    /// Carries out the views' waiting requests in order, stopping at one that ends the app. The
    /// rest are dropped, and suspensions among them fail.
    private func performRequests() async throws -> Ending? {
        for request in requests.drain() {
            if let ending = try await perform(request) { return ending }
        }
        return nil
    }

    /// Reads input on its own thread, when there's anything to read keys from.
    private func startReading() {
        guard graph.handlesKeys || terminal.stdin.isTTY else { return }
        let send = send
        reader.start(
            deliver: { send(.input($0)) },
            end: { send(.control(.quit)) },
            fail: { send(.failed($0)) }
        )
    }

    /// Hands the terminal to the suspension's work and takes it back once the work is done, then
    /// draws in full.
    private func suspend(_ suspension: Suspension) async throws {
        defer { suspension.resume() }
        suspended.isSet = true
        // Every step that changed the terminal is undone, even if a later one fails.
        reader.stop()
        do {
            try renderer.suspend()
            try keyInput?.suspend()
        } catch {
            suspension.fail(error)
            throw error
        }
        suspension.release()
        await suspension.waitUntilFinished()

        try keyInput?.resume()
        try renderer.resume()
        suspended.isSet = false
        reader = InputReader(input: terminal.stdin)
        startReading()
        // The window may have changed size meanwhile, unseen.
        resize()
    }

    private enum Outcome { case handled, interrupt }

    /// Hands one input to the views.
    private func handle(_ input: InputEvent) -> Outcome {
        switch input {
        case .key(let key):
            // Ctrl-C that nothing uses interrupts, so an app can't trap the user.
            if !graph.dispatch(key), key == .ctrl("c") { return .interrupt }
        case .paste(let text):
            if graph.handlesPaste {
                graph.dispatch(paste: text)
            } else {
                // Without a paste handler, a paste types each character.
                for scalar in text.unicodeScalars {
                    if !graph.dispatch(scalar == "\n" ? .enter : .character(scalar)), scalar == "\u{3}" { return .interrupt }
                }
            }
        case .mouse(var event):
            event.regions = regions.ids(atColumn: event.column, row: event.row)
            graph.dispatch(event)
        case .focus(let focused):
            isWindowFocused = focused
            installEnvironment()
            needsRender = true
        case .reply(let reply):
            queries.receive(reply)
        }
        return .handled
    }

    /// Carries out a request, returning how the app ends if it ends it.
    private func perform(_ control: TerminalControl) async throws -> Ending? {
        if trace.isOn { trace(.action(control.description)) }
        switch control {
        case .quit: return .quit
        case .interrupt: return .interrupted
        case .exit(let request): return .exit(request)
        case .suspend(let suspension):
            try await suspend(suspension)
            return nil
        default:
            try performTerminal(control)
            return nil
        }
    }

    /// Sets what views read from the environment: the window, focus, and the actions that reach
    /// the runtime.
    private func installEnvironment() {
        let send = send
        let queries = queries
        let requests = requests
        let request: @Sendable (TerminalControl) -> Void = { control in
            guard requests.append(control) else {
                if case .suspend(let suspension) = control { suspension.fail(CancellationError()) }
                return
            }
            send(.requests)
        }
        var environment = EnvironmentValues()
        environment.quit = QuitAction { request(.quit) }
        environment.exit = ExitAction { request(.exit($0)) }
        environment.interrupt = InterruptAction { request(.interrupt) }
        environment.terminal = TerminalActions(
            control: request,
            ask: { query, timeout in
                await queries.ask(query, timeout: timeout) { send(.control(.writeControlSequence($0))) }
            },
            requestSuspension: { request(.suspend($0)) },
            stopProcess: terminal.processStopper
        )
        var size = renderer.size
        if size.columns <= 0 { size.columns = 80 }
        if size.rows <= 0 { size.rows = 24 }
        environment.windowSize = size
        environment.isWindowFocused = isWindowFocused
        graph.rootEnvironment = environment
    }

    /// Asks for a frame after state the views depend on changed.
    private func invalidate() {
        needsRender = true
        guard !invalidationPending else { return }
        invalidationPending = true
        send(.invalidate)
    }

    private func performTerminal(_ control: TerminalControl) throws {
        switch control {
        case .quit, .interrupt, .exit, .suspend: break
        case .enterAltScreen: try renderer.enterAltScreen()
        case .exitAltScreen: try renderer.exitAltScreen()
        case .clearScreen: try renderer.clearScreen()
        case .hideCursor: try renderer.hideCursor()
        case .showCursor: try renderer.showCursor()
        case .setWindowTitle(let title): try renderer.setWindowTitle(title)
        case .println(let text): renderer.println(text)
        case .setMouseTracking(let tracking): try renderer.setMouseTracking(tracking)
        case .writeControlSequence(let sequence):
            try renderer.writeControlSequence(sequence)
            return
        }
        needsRender = true
    }

    /// Tells the renderer and the views the window's current size.
    private func resize() {
        renderer.resize(terminal.stdout.size)
        installEnvironment()
        needsRender = true
    }

    /// Renders now if a frame is due, otherwise schedules one flush for when it is.
    private func renderIfNeeded() throws {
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
        try render()
    }

    private func render() throws {
        let start = clock.now
        try renderer.render(frame())
        lastRender = clock.now
        needsRender = false
        if trace.isOn { trace(.rendered(clock.now - start)) }
    }

    /// Builds the views and draws them as text. Strings are drawn as written; other views are laid
    /// out in the window's width, and also its height in the full screen presentation, where mouse
    /// regions are recorded too: the frame starts at the top-left corner there, so rows on screen
    /// are rows in the frame. Reading observable objects while building marks them for a redraw.
    private func frame() -> String {
        let size = renderer.size
        let width = size.columns > 0 ? size.columns : nil
        let height = renderer.isAltScreen && size.rows > 0 ? size.rows : nil
        let tracksRegions = renderer.isAltScreen
        let send = send
        let (text, regions) = withObservationTracking {
            graph.frame { () -> (String, [Region]) in
                let view = scene.content()
                if tracksRegions {
                    let frame = view.renderWithRegionsInFrame(width: width, height: height)
                    return (frame.text, frame.regions)
                }
                return (view.renderInFrame(width: width, height: height), [])
            }
        } onChange: {
            send(.invalidate)
        }
        self.regions = regions
        return text
    }

    private func tearDown() {
        for case .suspend(let suspension) in requests.close() {
            suspension.fail(CancellationError())
        }
        reader.stop()
        graph.stop()
        tasks.cancelAll()
        queries.close()
        stopObservingSignals.forEach { $0() }
        stopObservingSignals = []
        continuation.finish()
    }
}
