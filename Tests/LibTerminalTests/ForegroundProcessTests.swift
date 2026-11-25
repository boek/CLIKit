import Foundation
import LibTerminal
import Testing

@Test func foregroundProcessesReportHowTheyEnded() async throws {
    #expect(try await ForegroundProcess.run("true") == 0, "Programs are found on PATH")
    #expect(try await ForegroundProcess.run("/bin/sh", arguments: ["-c", "exit 3"]) == 3)
    #expect(try await ForegroundProcess.run("/bin/sh", arguments: ["-c", "kill -TERM $$"]) == 128 + 15, "Signals report as a shell does")
    await #expect(throws: POSIXError(.ENOENT)) {
        try await ForegroundProcess.run("definitely-not-a-program-xyz")
    }
}

@Test func foregroundProcessesTakeTheirDirectoryAndEnvironment() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("foreground-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let status = try await ForegroundProcess.run(
        "/bin/sh",
        arguments: ["-c", "printf '%s' \"$GREETING\" > out.txt"],
        environment: ["GREETING": "hello"],
        currentDirectory: directory
    )
    #expect(status == 0)
    #expect(try String(contentsOf: directory.appendingPathComponent("out.txt"), encoding: .utf8) == "hello")
}

@Test func foregroundProcessesStartWithDefaultSignalHandling() async throws {
    // The caller ignoring Ctrl-C, as an app does while suspended, doesn't carry over to the child.
    let previous = signal(SIGINT, SIG_IGN)
    defer { signal(SIGINT, previous) }
    #expect(try await ForegroundProcess.run("/bin/sh", arguments: ["-c", "kill -INT $$; exit 0"]) == 128 + 2)
}
