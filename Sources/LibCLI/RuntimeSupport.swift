import Foundation
import LibTerminal

/// Matches terminal replies to the queries waiting for them.
///
/// Each query is sent followed by a device attributes request, the sentinel. Terminals answer in
/// order, so a device attributes reply belongs to the oldest query still waiting for its sentinel:
/// if that query hasn't been answered yet, it never will be.
final class QueryRegistry: @unchecked Sendable {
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
final class TaskSet: @unchecked Sendable {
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
final class InputReader: @unchecked Sendable {
    /// How long a lone ESC waits for the rest of a sequence before it's the Escape key.
    private static let escapeTimeout: Duration = .milliseconds(50)
    /// How long to wait with nothing pending, when `stop()` can interrupt the wait.
    private static let idleTimeout: Duration = .seconds(60)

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
        input.interruptWait()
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
            // A pending ESC with no input within the escape timeout is the Escape key itself. With
            // nothing pending, the thread sleeps until input arrives or `stop()` wakes it; inputs
            // that can't be woken are checked every escape timeout so stopping stays prompt.
            let timeout = decoder.hasPending || !input.supportsInterruptingWait ? Self.escapeTimeout : Self.idleTimeout
            guard try input.waitForInput(timeout: timeout) else {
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
