import Foundation
@testable import Counter
import CLIKit
import CLIKitTesting
@testable import Pager
@testable import Picker
import Testing

@Test func counterCountsWithKeys() async throws {
    let terminal = TestTerminal()

    try await terminal.run(Counter.self) { terminal in
        let start = try await terminal.waitFor(text: "Count: 0")
        #expect(try Snapshots().verify(start.text, named: "counter") == .matched)
        terminal.press(.up, .up, .character("+"), .down)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("r"))
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.character("q"))
    }

    #expect(terminal.screen.contains("Count: 0"))
}

@Test func counterCountsOnItsOwn() async throws {
    let terminal = TestTerminal()
    try await terminal.run(Counter.self) { terminal in
        terminal.press(.character(" "))
        try await terminal.waitFor(text: "counting…")
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character(" "))
        try await terminal.waitFor("counting stops") { !$0.contains("counting…") }
        terminal.press(.character("q"))
    }
    #expect(!terminal.screen.contains("counting…"))
}

@Test func pickerFiltersAndPrintsTheChoice() async throws {
    let terminal = TestTerminal()

    try await terminal.run(Picker.self) { terminal in
        try await terminal.waitFor(text: "Type to filter")
        terminal.type("ru")
        let filtered = try await terminal.waitFor("only Rust") { !$0.contains("Swift") }
        #expect(try Snapshots().verify(filtered.text, named: "picker-filtered") == .matched)
        terminal.press(.enter)
    }

    #expect(terminal.screen.text == "Picked Rust", "Printed above the view, which is then cleared")
}

@Test func pickerChoosesWithTheMouse() async throws {
    let terminal = TestTerminal()
    try await terminal.run(Picker.self, arguments: ["one", "two", "three"]) { terminal in
        try await terminal.waitFor(text: "three")
        // The view starts at the top: the filter is row 0, so "two" is row 2.
        terminal.click(column: 4, row: 2)
        try await terminal.waitFor(text: "› two")
        terminal.press(.enter)
    }
    #expect(terminal.screen.text == "Picked two")
}

@Test func pagerScrollsThroughAFile() async throws {
    let file = try temporaryFile(named: "notes.txt", (1...100).map { "line \($0)" }.joined(separator: "\n"))
    let terminal = TestTerminal(size: .init(rows: 10, columns: 30))

    try await terminal.run(Pager.self, arguments: [file.path]) { terminal in
        // The percentage follows a frame after the lines arrive, once the viewport has measured them.
        let top = try await terminal.waitFor(text: "notes.txt  0%")
        #expect(top.contains("line 6"))
        #expect(!top.contains("line 7"), "Six lines fit between the title, border, and help")
        terminal.press(.end)
        let bottom = try await terminal.waitFor(text: "line 100")
        #expect(bottom.contains("100%"))
        #expect(try Snapshots().verify(bottom.text, named: "pager-bottom") == .matched)
        terminal.press(.character("q"))
    }
}

@Test func pagerExitsWithAnErrorWhenItCantReadTheFile() async {
    await #expect {
        try await TestTerminal().run(Pager.self, arguments: ["/no/such/file.txt"])
    } throws: { error in
        guard let exit = error as? Exit else { return false }
        return exit.status == 1 && exit.message?.hasPrefix("Can't read /no/such/file.txt: ") == true
    }
}

/// A file with `contents` in a new temporary directory.
private func temporaryFile(named name: String, _ contents: String) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent(name)
    try contents.write(to: file, atomically: true, encoding: .utf8)
    return file
}

@Test func pagerNeedsAFile() {
    #expect(throws: (any Error).self) { try Pager.parse([]) }
    #expect(Pager.exitCode(for: Pager.parseError([])) == .validationFailure)
    #expect(Pager.fullMessage(for: Pager.parseError([])).contains("Missing expected argument '<path>'"))
}

@Test func pickerTakesItemsFromTheCommandLine() throws {
    #expect(try Picker.parse(["a", "b"]).items == ["a", "b"])
    #expect(try Picker.parse([]).items == Picker.defaultItems)
}

private extension Pager {
    static func parseError(_ arguments: [String]) -> any Error {
        do {
            _ = try parse(arguments)
            return CancellationError()
        } catch {
            return error
        }
    }
}
