import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public extension Terminal {
    /// The process's standard input, output, and error streams.
    static var system: Terminal {
        system(input: .standardInput, output: .standardOutput, error: .standardError)
    }

    internal static func system(input: FileHandle, output: FileHandle, error: FileHandle) -> Terminal {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        let beginKeyInput: (() throws -> (() throws -> Void))? = input.enterKeyMode
        let wake = WakePipe.shared
        let wait: ((Duration) throws -> Bool)? = { timeout in try input.waitForInput(timeout, waking: wake) }
        let interrupt: (() -> Void)? = wake.map { wake in { wake.signal() } }
        let observeSignal: SignalObserver? = observeSystemSignal
        // A stop sent to the whole group, as the shell does for Ctrl-Z, takes any children along.
        // It returns once the shell continues the process.
        let stopProcess: (@Sendable () -> Void)? = { _ = kill(0, SIGTSTP) }
        #else
        let beginKeyInput: (() throws -> (() throws -> Void))? = nil
        let wait: ((Duration) throws -> Bool)? = nil
        let interrupt: (() -> Void)? = nil
        let observeSignal: SignalObserver? = nil
        let stopProcess: (@Sendable () -> Void)? = nil
        #endif
        return Terminal(
            stdin: Input(tty: { input.isTerminal }, beginKeyInput: beginKeyInput, wait: wait, interrupt: interrupt, read: input.readChunk),
            stdout: systemOutput(output),
            stderr: systemOutput(error),
            observeSignal: observeSignal,
            stopProcess: stopProcess
        )
    }

    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
    private static func observeSystemSignal(_ kind: Signal, _ handler: @escaping @Sendable () -> Void) -> () -> Void {
        // A hangup, when the terminal closes, ends the program like a request to terminate.
        let numbers: [Int32] = switch kind {
        case .windowSizeChanged: [SIGWINCH]
        case .interrupt: [SIGINT]
        case .terminate: [SIGTERM, SIGHUP]
        }
        let stops = numbers.map { number in
            // Dispatch sources only observe signals; ignore the default action so delivery
            // does not end the process. SIGWINCH is ignored by default.
            let previous = number == SIGWINCH ? nil : signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler(handler: handler)
            source.resume()
            return {
                source.cancel()
                if let previous { _ = signal(number, previous) }
            }
        }
        return { stops.forEach { $0() } }
    }
    #endif

    private static func systemOutput(_ handle: FileHandle) -> Output {
        Output(
            tty: { handle.isTerminal },
            write: { try handle.write(contentsOf: $0) },
            windowSize: { handle.terminalSize }
        )
    }
}

private extension FileHandle {
    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
    func enterKeyMode() throws -> () throws -> Void {
        var original = termios()
        guard tcgetattr(fileDescriptor, &original) == 0 else { throw terminalError() }
        var mode = original
        cfmakeraw(&mode)
        // Keep newline handling for output on the same terminal.
        mode.c_oflag = original.c_oflag
        try setTerminalMode(mode)
        // Discard unread TUI keystrokes before returning the terminal to the shell.
        return { try self.setTerminalMode(original, action: TCSAFLUSH) }
    }

    func setTerminalMode(_ mode: termios, action: Int32 = TCSANOW) throws {
        var mode = mode
        while tcsetattr(fileDescriptor, action, &mode) == -1 {
            let error = terminalError()
            if error.code != .EINTR { throw error }
        }
    }

    /// Waits until the handle is readable, the timeout passes, or `wake` is signaled, returning
    /// whether input is ready.
    func waitForInput(_ timeout: Duration, waking wake: WakePipe?) throws -> Bool {
        let (seconds, attoseconds) = timeout.components
        let milliseconds = Int32(clamping: seconds * 1000 + attoseconds / 1_000_000_000_000_000)
        var descriptors = [pollfd(fd: fileDescriptor, events: Int16(POLLIN), revents: 0)]
        if let wake { descriptors.append(pollfd(fd: wake.readEnd, events: Int16(POLLIN), revents: 0)) }
        while true {
            let ready = poll(&descriptors, nfds_t(descriptors.count), milliseconds)
            if ready >= 0 {
                if let wake, descriptors.count > 1, descriptors[1].revents != 0 {
                    wake.drain()
                    return false
                }
                return ready > 0
            }
            let error = terminalError()
            if error.code != .EINTR { throw error }
        }
    }

    func terminalError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    #endif

    var terminalSize: Terminal.Size {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        var size = winsize()
        while ioctl(fileDescriptor, UInt(TIOCGWINSZ), &size) == -1 {
            if errno != EINTR { return Terminal.Size(rows: 0, columns: 0) }
        }
        return Terminal.Size(rows: Int(size.ws_row), columns: Int(size.ws_col))
        #else
        return Terminal.Size(rows: 0, columns: 0)
        #endif
    }

    var isTerminal: Bool {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        isatty(fileDescriptor) == 1
        #else
        false
        #endif
    }

    func readChunk(_ count: Int) throws -> Data {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        var buffer = Data(count: count)
        // A single read returns available input even if the pipe or TTY remains open.
        while true {
            let length = buffer.withUnsafeMutableBytes {
                #if canImport(Darwin)
                Darwin.read(fileDescriptor, $0.baseAddress, count)
                #elseif canImport(Glibc)
                Glibc.read(fileDescriptor, $0.baseAddress, count)
                #else
                Musl.read(fileDescriptor, $0.baseAddress, count)
                #endif
            }
            if length >= 0 {
                buffer.count = length
                return buffer
            }
            let error = errno
            if error != EINTR { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
        }
        #else
        return try read(upToCount: count) ?? Data()
        #endif
    }
}

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
/// A pipe that wakes a thread waiting for input: writing a byte makes the read end readable, so a
/// `poll` on it returns. One pipe serves the process; a stray wake only ends one wait early.
final class WakePipe: Sendable {
    static let shared = WakePipe()

    let readEnd: Int32
    private let writeEnd: Int32

    private init?() {
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { return nil }
        for end in ends {
            _ = fcntl(end, F_SETFL, fcntl(end, F_GETFL) | O_NONBLOCK)
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
        }
        readEnd = ends[0]
        writeEnd = ends[1]
    }

    func signal() {
        var byte: UInt8 = 1
        // A full pipe already wakes the waiter, so a failed write is fine.
        _ = write(writeEnd, &byte, 1)
    }

    /// Empties the pipe after a wake.
    func drain() {
        var buffer = [UInt8](repeating: 0, count: 64)
        while read(readEnd, &buffer, buffer.count) > 0 {}
    }
}
#endif
