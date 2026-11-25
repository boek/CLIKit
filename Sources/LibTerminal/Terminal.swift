import Foundation

public struct Terminal {
    public struct Capabilities: Equatable, Sendable {
        public let stdinIsTTY: Bool
        public let stdoutIsTTY: Bool
        public let stderrIsTTY: Bool

        public init(stdinIsTTY: Bool, stdoutIsTTY: Bool, stderrIsTTY: Bool) {
            self.stdinIsTTY = stdinIsTTY
            self.stdoutIsTTY = stdoutIsTTY
            self.stderrIsTTY = stderrIsTTY
        }
    }

    public struct Input {
        private let tty: () -> Bool
        private let read: (Int) throws -> Data
        private let wait: ((Duration) throws -> Bool)?
        private let interrupt: (() -> Void)?
        private let beginKeyInput: (() throws -> (() throws -> Void))?

        public var isTTY: Bool { tty() }

        /// The optional session hook enters key mode and returns a restoration function.
        /// The optional wait hook blocks until input is readable or the timeout passes and
        /// reports whether input is ready; without it, reads may block indefinitely.
        public init(
            isTTY: Bool,
            beginKeyInput: (() throws -> (() throws -> Void))? = nil,
            waitForInput: ((Duration) throws -> Bool)? = nil,
            read: @escaping (Int) throws -> Data
        ) {
            self.init(tty: { isTTY }, beginKeyInput: beginKeyInput, wait: waitForInput, read: read)
        }

        init(
            tty: @escaping () -> Bool,
            beginKeyInput: (() throws -> (() throws -> Void))?,
            wait: ((Duration) throws -> Bool)?,
            interrupt: (() -> Void)? = nil,
            read: @escaping (Int) throws -> Data
        ) {
            self.tty = tty
            self.beginKeyInput = beginKeyInput
            self.wait = wait
            self.interrupt = interrupt
            self.read = read
        }

        /// Whether `waitForInput(timeout:)` can return before input arrives.
        public var supportsWaiting: Bool { wait != nil }

        /// Whether ``interruptWait()`` ends a wait early, so a reader can wait for input as long as
        /// it likes and still stop promptly.
        package var supportsInterruptingWait: Bool { wait != nil && interrupt != nil }

        /// Makes a `waitForInput(timeout:)` in progress, or the next one, return false right away.
        package func interruptWait() {
            interrupt?()
        }

        /// Returns true when input is ready, or immediately if the input cannot wait.
        public func waitForInput(timeout: Duration) throws -> Bool {
            guard let wait else { return true }
            return try wait(timeout)
        }

        /// Enters key mode for a session that can leave it and enter it again, such as while another
        /// process has the terminal. Nil when the input isn't a terminal or has no key mode.
        package func beginKeyInputSession() throws -> KeyInputSession? {
            guard isTTY, let beginKeyInput else { return nil }
            return try KeyInputSession(begin: beginKeyInput)
        }

        package func withKeyInput<Result>(
            isolation: isolated (any Actor)? = #isolation,
            _ run: (Bool) async throws -> Result
        ) async throws -> Result {
            guard isTTY, let beginKeyInput else { return try await run(false) }
            let restore = try beginKeyInput()
            let result: Result
            do {
                result = try await run(true)
            } catch {
                try? restore()
                throw error
            }
            try restore()
            return result
        }

        package func withKeyInput<Result>(_ run: (Bool) throws -> Result) throws -> Result {
            guard isTTY, let beginKeyInput else { return try run(false) }
            let restore = try beginKeyInput()
            let result: Result
            do {
                result = try run(true)
            } catch {
                try? restore()
                throw error
            }
            try restore()
            return result
        }

        /// Reads up to count bytes. An empty result for a positive count indicates EOF.
        public func read(upToCount count: Int) throws -> Data {
            guard count > 0 else { return Data() }
            return try read(count)
        }
    }

    /// Key mode that can be left and entered again: raw input while an app runs, the terminal's
    /// usual mode while another process uses it.
    package final class KeyInputSession {
        private let begin: () throws -> (() throws -> Void)
        private var restore: (() throws -> Void)?

        init(begin: @escaping () throws -> (() throws -> Void)) throws {
            self.begin = begin
            restore = try begin()
        }

        /// Returns the terminal to the mode it had before, until ``resume()``.
        package func suspend() throws {
            guard let restore else { return }
            self.restore = nil
            try restore()
        }

        /// Enters key mode again after ``suspend()``.
        package func resume() throws {
            guard restore == nil else { return }
            restore = try begin()
        }

        /// Leaves key mode for good.
        package func end() throws {
            try suspend()
        }
    }

    public struct Output {
        private let tty: () -> Bool
        private let writeBytes: (Data) throws -> Void
        private let windowSize: () -> Size

        public var isTTY: Bool { tty() }

        /// Returns zero rows and columns when the terminal cannot report a size.
        public var size: Size { windowSize() }

        public init(
            isTTY: Bool,
            size: @escaping () -> Size = { Size(rows: 0, columns: 0) },
            write: @escaping (Data) throws -> Void
        ) {
            self.init(tty: { isTTY }, write: write, windowSize: size)
        }

        init(
            tty: @escaping () -> Bool,
            write: @escaping (Data) throws -> Void,
            windowSize: @escaping () -> Size
        ) {
            self.tty = tty
            self.writeBytes = write
            self.windowSize = windowSize
        }

        public func write(_ data: Data) throws {
            guard !data.isEmpty else { return }
            try writeBytes(data)
        }

        public func write(_ text: String) throws {
            try write(Data(text.utf8))
        }
    }

    public let stdin: Input
    public let stdout: Output
    public let stderr: Output

    public var capabilities: Capabilities {
        Capabilities(stdinIsTTY: stdin.isTTY, stdoutIsTTY: stdout.isTTY, stderrIsTTY: stderr.isTTY)
    }

    /// Process signals a terminal program may react to.
    public enum Signal: Hashable, Sendable {
        case windowSizeChanged
        case interrupt
        /// A request to end the process, such as SIGTERM, or the terminal hanging up (SIGHUP).
        case terminate
    }

    /// Starts delivering a signal to a handler and returns a function that stops delivery.
    public typealias SignalObserver = (Signal, @escaping @Sendable () -> Void) -> (() -> Void)

    private let signalObserver: SignalObserver?
    private let stopper: (@Sendable () -> Void)?

    /// - Parameter stopProcess: Stops the process for job control, as Ctrl-Z does in a shell,
    ///   returning once it's continued. Nil where the process can't be stopped.
    public init(
        stdin: Input,
        stdout: Output,
        stderr: Output,
        observeSignal: SignalObserver? = nil,
        stopProcess: (@Sendable () -> Void)? = nil
    ) {
        self.stdin = stdin
        self.stdout = stdout
        self.stderr = stderr
        self.signalObserver = observeSignal
        self.stopper = stopProcess
    }

    /// Whether ``stopProcess()`` can stop the process.
    public var canStopProcess: Bool { stopper != nil }

    /// What ``stopProcess()`` calls, for handing to other threads.
    package var processStopper: (@Sendable () -> Void)? { stopper }

    /// Stops the process and its process group, as Ctrl-Z does in a shell, returning when the shell
    /// continues it with `fg`. Returns false, without stopping, where the terminal can't.
    @discardableResult
    public func stopProcess() -> Bool {
        guard let stopper else { return false }
        stopper()
        return true
    }

    /// Calls the handler on an arbitrary thread each time the signal arrives, until the returned
    /// function is called. While observed, interrupt and terminate no longer end the process.
    public func observe(_ signal: Signal, _ handler: @escaping @Sendable () -> Void) -> () -> Void {
        signalObserver?(signal, handler) ?? {}
    }

    public struct Size: Hashable, Sendable {
        public var rows: Int
        public var columns: Int

        public init(rows: Int, columns: Int) {
            self.rows = rows
            self.columns = columns
        }
    }
}
