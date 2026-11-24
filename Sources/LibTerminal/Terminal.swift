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
            read: @escaping (Int) throws -> Data
        ) {
            self.tty = tty
            self.beginKeyInput = beginKeyInput
            self.wait = wait
            self.read = read
        }

        /// Whether `waitForInput(timeout:)` can return before input arrives.
        public var supportsWaiting: Bool { wait != nil }

        /// Returns true when input is ready, or immediately if the input cannot wait.
        public func waitForInput(timeout: Duration) throws -> Bool {
            guard let wait else { return true }
            return try wait(timeout)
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

        public func read(byteCount: Int) throws -> Data {
            try read(upToCount: byteCount)
        }

        /// Reads up to count bytes. An empty result for a positive count indicates EOF.
        public func read(upToCount count: Int) throws -> Data {
            guard count > 0 else { return Data() }
            return try read(count)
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

        public func write(bytes: Data) throws {
            try write(bytes)
        }

        public func write(text: String) throws {
            try write(text)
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
        case terminate
    }

    /// Starts delivering a signal to a handler and returns a function that stops delivery.
    public typealias SignalObserver = (Signal, @escaping @Sendable () -> Void) -> (() -> Void)

    private let signalObserver: SignalObserver?

    public init(stdin: Input, stdout: Output, stderr: Output, observeSignal: SignalObserver? = nil) {
        self.stdin = stdin
        self.stdout = stdout
        self.stderr = stderr
        self.signalObserver = observeSignal
    }

    /// Calls the handler on an arbitrary thread each time the signal arrives, until the returned
    /// function is called. While observed, interrupt and terminate no longer end the process.
    public func observe(_ signal: Signal, _ handler: @escaping @Sendable () -> Void) -> () -> Void {
        signalObserver?(signal, handler) ?? {}
    }

    public var input: Input { stdin }
    public var output: Output { stdout }
    public var error: Output { stderr }

    public static var standard: Terminal { system }

    public struct Size: Hashable, Sendable {
        public var rows: Int
        public var columns: Int

        public init(rows: Int, columns: Int) {
            self.rows = rows
            self.columns = columns
        }
    }
}
