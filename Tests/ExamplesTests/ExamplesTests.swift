@testable import Counter
import CLIKit
@testable import Pager
@testable import Picker
import Testing

@Test func counterCountsWithKeys() async throws {
    let terminal = TestTerminal()

    let model = try await terminal.run(Counter()) { terminal in
        let start = try await terminal.waitFor(text: "Count: 0")
        #expect(try Snapshots().verify(start.text, named: "counter") == .matched)
        terminal.press(.up, .up, .character("+"), .down)
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character("r"))
        try await terminal.waitFor(text: "Count: 0")
        terminal.press(.character("q"))
    }

    #expect(model.count == 0)
}

@Test func counterCountsOnItsOwn() async throws {
    let model = try await TestTerminal().run(Counter()) { terminal in
        terminal.press(.character(" "))
        try await terminal.waitFor(text: "Count: 2")
        terminal.press(.character(" "), .character("q"))
    }
    #expect(!model.isCounting)
}

@Test func pickerFiltersAndPrintsTheChoice() async throws {
    let terminal = TestTerminal()

    let model = try await terminal.run(Picker(items: Picker.defaultItems)) { terminal in
        try await terminal.waitFor(text: "Type to filter")
        terminal.type("ru")
        let filtered = try await terminal.waitFor("only Rust") { !$0.contains("Swift") }
        #expect(try Snapshots().verify(filtered.text, named: "picker-filtered") == .matched)
        terminal.press(.enter)
    }

    #expect(model.choice == "Rust")
    #expect(terminal.screen.text == "Picked Rust", "Printed above the view, which is then cleared")
}

@Test func pickerChoosesWithTheMouse() async throws {
    let model = try await TestTerminal().run(Picker(items: ["one", "two", "three"])) { terminal in
        try await terminal.waitFor(text: "three")
        // The view starts at the top: the filter is row 0, so "two" is row 2.
        terminal.click(column: 4, row: 2)
        try await terminal.waitFor(text: "› two")
        terminal.press(.enter)
    }
    #expect(model.choice == "two")
}

@Test func pagerScrollsThroughAFile() async throws {
    let content = (1...100).map { "line \($0)" }.joined(separator: "\n")
    let terminal = TestTerminal(size: .init(rows: 10, columns: 30))

    _ = try await terminal.run(Pager(name: "notes.txt", content: content)) { terminal in
        let top = try await terminal.waitFor(text: "line 6")
        #expect(top.contains("notes.txt  0%"))
        #expect(!top.contains("line 7"), "Six lines fit between the title, border, and help")
        terminal.press(.end)
        let bottom = try await terminal.waitFor(text: "line 100")
        #expect(bottom.contains("100%"))
        #expect(try Snapshots().verify(bottom.text, named: "pager-bottom") == .matched)
        terminal.press(.character("q"))
    }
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
