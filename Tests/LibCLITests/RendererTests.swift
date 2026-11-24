import Foundation
@testable import LibCLI
import LibCLITesting
import LibTerminal
import Testing

private func makeRenderer(size: Terminal.Size = Terminal.Size(rows: 0, columns: 0)) -> (Renderer, Locked<[String]>) {
    let writes = Locked<[String]>([])
    let output = Terminal.Output(isTTY: true, size: { size }) { data in
        writes.withLock { $0.append(String(decoding: data, as: UTF8.self)) }
    }
    return (Renderer(output: output, size: size), writes)
}

@Test func rewritesOnlyChangedLines() throws {
    var (renderer, writes) = makeRenderer()

    try renderer.render("same\nold")
    try renderer.render("same\nnew")
    try renderer.render("same\nnew")

    #expect(writes.current.count == 2)
    #expect(!writes.current[1].contains("same"))
    var screen = Screen()
    screen.feed(writes.current.joined())
    #expect(screen.visibleLines == ["same", "new"])
}

@Test func truncatesToWidthAndKeepsTheBottomRows() throws {
    var (renderer, writes) = makeRenderer(size: Terminal.Size(rows: 2, columns: 5))

    try renderer.render("top\nabcdefgh\n\u{1B}[1mbold text\u{1B}[0m")

    var screen = Screen()
    screen.feed(writes.current.joined())
    #expect(screen.visibleLines == ["abcde", "bold"])
    #expect(writes.current.joined().contains("\u{1B}[0m"))
}

@Test func growsAndShrinksInPlace() throws {
    var (renderer, writes) = makeRenderer()
    var screen = Screen()
    screen.feed("$ prompt\r\n")

    for view in ["a", "a\nb\nc", "x\ny", "", "done"] {
        try renderer.render(view)
    }
    try renderer.stop()

    screen.feed(writes.current.joined())
    #expect(screen.visibleLines == ["$ prompt", "done"])
    #expect(screen.row == 2)
}
