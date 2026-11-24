import Foundation
import LibCLI
import Testing

@Test func startupCanWriteAndExitWithoutReadingInput() throws {
    var output = Data()
    let terminal = Terminal(
        stdin: .init(isTTY: false) { _ in
            Issue.record("Unexpected input read")
            return Data()
        },
        stdout: .init(isTTY: true) { output.append($0) },
        stderr: .init(isTTY: false) { _ in Issue.record("Unexpected stderr write") }
    )
    let runtime = Runtime(terminal: terminal, executable: "example",
                          arguments: ["--help"], environment: [:], workingDirectory: "/")

    let status = try runtime.run(initialState: ()) { state, event in
        guard case .started(let invocation) = event else {
            Issue.record("Expected startup")
            return Transition(state, actions: [.exit(1)])
        }
        #expect(invocation.arguments == ["--help"])
        #expect(invocation.terminal.stdoutIsTTY)
        return Transition(state, actions: [.writeStdout("Help\n"), .exit(0)])
    }

    #expect(status == 0)
    #expect(output == Data("Help\n".utf8))
}

@Test func runtimeCarriesStateAcrossInputAndDeliversEOF() throws {
    var chunks = [
        Data([0xc3]),
        Data([0xa9, 0x0d]),
        Data("\n\nlast".utf8),
        Data()
    ].makeIterator()
    var output = Data()
    var errors = Data()
    let terminal = Terminal(
        stdin: .init(isTTY: false) { _ in
            guard let chunk = chunks.next() else {
                Issue.record("Read after EOF")
                return Data()
            }
            return chunk
        },
        stdout: .init(isTTY: false) { output.append($0) },
        stderr: .init(isTTY: false) { errors.append($0) }
    )
    let runtime = Runtime(terminal: terminal, executable: "example",
                          arguments: [], environment: [:], workingDirectory: "/")

    let status = try runtime.run(initialState: 0) { count, event in
        switch event {
        case .started:
            return Transition(count)
        case .line(let text):
            return Transition(count + 1, actions: [.writeStdout("\(count + 1):\(text)\n")])
        case .endOfInput:
            return Transition(count, actions: [.writeStderr("EOF\n"), .exit(7)])
        }
    }

    #expect(status == 7)
    #expect(output == Data("1:é\n2:\n3:last\n".utf8))
    #expect(errors == Data("EOF\n".utf8))
}
