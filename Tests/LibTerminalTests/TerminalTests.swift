#if canImport(Darwin)
import Darwin
import Foundation
import Testing
@testable import LibTerminal

@Test func systemInputWaitsUntilInputOrAnInterrupt() throws {
    let pipe = Pipe()
    let terminal = Terminal.system(input: pipe.fileHandleForReading, output: .nullDevice, error: .nullDevice)
    let input = terminal.stdin
    #expect(input.supportsInterruptingWait)

    // An interrupt ends a long wait right away, even one that started first.
    let clock = ContinuousClock()
    let start = clock.now
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { input.interruptWait() }
    #expect(try input.waitForInput(timeout: .seconds(10)) == false)
    #expect(clock.now - start < .seconds(5))

    // An interrupt before the wait ends the next one, and only that one.
    input.interruptWait()
    #expect(try input.waitForInput(timeout: .seconds(10)) == false)
    #expect(try input.waitForInput(timeout: .milliseconds(20)) == false, "Times out with nothing to read")

    pipe.fileHandleForWriting.write(Data("x".utf8))
    #expect(try input.waitForInput(timeout: .seconds(10)), "Input is still reported")
}

@Test func systemOutputReadsLiveWindowSize() throws {
    var master: Int32 = -1
    var slave: Int32 = -1
    var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    try #require(openpty(&master, &slave, nil, nil, &size) == 0)
    defer {
        close(slave)
        close(master)
    }

    let handle = FileHandle(fileDescriptor: slave)
    let terminal = Terminal.system(input: handle, output: handle, error: handle)
    #expect(terminal.stdout.isTTY)
    #expect(terminal.stdout.size.rows == 24)
    #expect(terminal.stdout.size.columns == 80)

    size.ws_col = 100
    try #require(ioctl(slave, TIOCSWINSZ, &size) == 0)
    #expect(terminal.stdout.size.columns == 100)
}

@Test func systemTerminalRoutesEachStream() throws {
    let input = Pipe()
    let output = Pipe()
    let error = Pipe()
    let terminal = Terminal.system(
        input: input.fileHandleForReading,
        output: output.fileHandleForWriting,
        error: error.fileHandleForWriting
    )

    #expect(!terminal.stdin.isTTY)
    #expect(!terminal.stdout.isTTY)
    #expect(terminal.stdout.size.rows == 0)
    #expect(terminal.stdout.size.columns == 0)

    try input.fileHandleForWriting.write(contentsOf: Data("é".utf8))
    #expect(try terminal.stdin.read(upToCount: 8) == Data("é".utf8))
    try input.fileHandleForWriting.close()
    #expect(try terminal.stdin.read(upToCount: 8).isEmpty)

    try terminal.stdout.write( "out")
    try terminal.stderr.write( "err")
    try output.fileHandleForWriting.close()
    try error.fileHandleForWriting.close()
    #expect(try output.fileHandleForReading.readToEnd() == Data("out".utf8))
    #expect(try error.fileHandleForReading.readToEnd() == Data("err".utf8))
}
#endif
