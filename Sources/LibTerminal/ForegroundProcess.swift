import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Runs programs that use the terminal themselves, such as an editor, in the terminal's foreground.
///
/// Foundation's `Process` starts its child in a new process group. The terminal treats that group as
/// a background job: the child is stopped as soon as it reads from the terminal, and Ctrl-C doesn't
/// reach it. A foreground process instead joins the caller's process group, which the shell made
/// the terminal's foreground group, and starts with the default handling of every signal, so Ctrl-C
/// and Ctrl-Z reach it as they would from a shell.
public enum ForegroundProcess {
    /// Runs `program` with `arguments` and waits for it to exit, returning its exit status, or 128
    /// plus the signal number if a signal ended it, as a shell reports it.
    ///
    /// - Parameters:
    ///   - program: A path, or a name to find on `PATH`, like `hx`.
    ///   - arguments: The arguments after the program's name.
    ///   - environment: The child's environment; the process's own by default.
    ///   - currentDirectory: Where the child starts; the process's own by default.
    /// - Throws: `POSIXError` if the program can't be started, such as `ENOENT` when it isn't found.
    public static func run(
        _ program: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil
    ) async throws -> Int32 {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        let pid = try spawn(program, arguments: arguments, environment: environment, currentDirectory: currentDirectory)
        // Waiting blocks, so it happens off the caller's thread.
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: wait(for: pid))
            }
        }
        #else
        throw POSIXError(.ENOTSUP)
        #endif
    }

    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
    private static func spawn(
        _ program: String,
        arguments: [String],
        environment: [String: String]?,
        currentDirectory: URL?
    ) throws -> pid_t {
        #if canImport(Darwin)
        var attributes: posix_spawnattr_t?
        var actions: posix_spawn_file_actions_t?
        #else
        var attributes = posix_spawnattr_t()
        #endif
        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        // Every signal starts with its default action and none are blocked, whatever the app set up
        // for itself, such as ignoring Ctrl-C while the child runs.
        var all = sigset_t()
        var none = sigset_t()
        sigfillset(&all)
        sigemptyset(&none)
        try check(posix_spawnattr_setsigdefault(&attributes, &all))
        try check(posix_spawnattr_setsigmask(&attributes, &none))
        try check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)))

        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let currentDirectory {
            try check(posix_spawn_file_actions_addchdir_np(&actions, currentDirectory.path))
        }

        let argv = ([program] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        let pairs = (environment ?? ProcessInfo.processInfo.environment).map { "\($0.key)=\($0.value)" }
        let envp = pairs.map { strdup($0) } + [nil]
        defer { envp.forEach { free($0) } }

        var pid = pid_t()
        try check(posix_spawnp(&pid, program, &actions, &attributes, argv, envp))
        return pid
    }

    private static func wait(for pid: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 {
            if errno != EINTR { return 1 }
        }
        // WIFEXITED / WTERMSIG, which Swift doesn't import as functions.
        let signal = status & 0x7F
        return signal == 0 ? (status >> 8) & 0xFF : 128 + signal
    }

    private static func check(_ result: Int32) throws {
        guard result != 0 else { return }
        throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO)
    }
    #endif
}
