internal import LibTerminal

/// A small terminal emulator for checking what a program put on screen.
///
/// It understands what LibCLI's renderer writes: text, carriage returns and line feeds, cursor
/// movement and positioning, line and screen erasing, cursor visibility, and the alternate screen.
/// Colors and other styling are ignored, and OSC, APC (kitty graphics), and DCS strings are skipped,
/// so the screen holds plain text.
public struct Screen: Hashable, Sendable {
    /// Each line's cells. A wide character fills its cell and leaves the next one empty.
    private var cells: [[String]] = [[]]
    public private(set) var row = 0
    public private(set) var column = 0
    public private(set) var isCursorVisible = true
    public private(set) var isAltScreen = false
    private var savedMainScreen: Saved?

    private struct Saved: Hashable, Sendable {
        var cells: [[String]]
        var row: Int
        var column: Int
    }

    public init() {}

    /// A screen after drawing `output`.
    public init(_ output: String) {
        feed(output)
    }

    /// Every line, including trailing spaces and blank lines.
    public var lines: [String] {
        cells.map { $0.joined() }
    }

    /// The lines as a reader sees them: trailing spaces and trailing blank lines removed.
    public var visibleLines: [String] {
        var result = lines.map { String($0.reversed().drop(while: { $0 == " " }).reversed()) }
        while result.last == "" { result.removeLast() }
        return result
    }

    /// The visible lines joined with line breaks, convenient for snapshots and messages.
    public var text: String {
        visibleLines.joined(separator: "\n")
    }

    public func contains(_ text: some StringProtocol) -> Bool {
        lines.contains { $0.contains(text) }
    }

    /// Draws more output onto the screen.
    public mutating func feed(_ output: String) {
        var characters = output[...]
        while let character = characters.popFirst() {
            switch character {
            case "\u{1B}":
                consumeEscape(&characters)
            case "\r\n":
                column = 0
                lineFeed()
            case "\r":
                column = 0
            case "\n":
                lineFeed()
            case "\u{07}", "\u{08}":
                if character == "\u{08}" { column = max(0, column - 1) }
            default:
                put(character)
            }
        }
    }

    // MARK: Drawing

    private mutating func put(_ character: Character) {
        let width = ANSI.displayWidth(String(character))
        guard width > 0 else {
            // A combining mark or other zero-width character joins the previous cell.
            if column > 0, column - 1 < cells[row].count { cells[row][column - 1] += String(character) }
            return
        }
        while cells[row].count < column + width { cells[row].append(" ") }
        cells[row][column] = String(character)
        if width == 2 { cells[row][column + 1] = "" }
        column += width
    }

    private mutating func lineFeed() {
        row += 1
        while cells.count <= row { cells.append([]) }
    }

    private mutating func moveTo(row newRow: Int, column newColumn: Int) {
        row = max(0, newRow)
        column = max(0, newColumn)
        while cells.count <= row { cells.append([]) }
    }

    // MARK: Escape sequences

    private mutating func consumeEscape(_ characters: inout Substring) {
        guard let introducer = characters.popFirst() else { return }
        switch introducer {
        case "[":
            var parameters = ""
            while let next = characters.first, let value = next.unicodeScalars.first?.value, !(0x40...0x7e).contains(value) {
                parameters.append(next)
                characters.removeFirst()
            }
            guard let final = characters.popFirst() else { return }
            csi(parameters, final: final)
        case "]", "_", "P", "^", "X":
            // String sequences end with ST (ESC \), or BEL for OSC.
            while let next = characters.popFirst() {
                if next == "\u{07}" && introducer == "]" { return }
                if next == "\u{1B}", characters.first == "\\" {
                    characters.removeFirst()
                    return
                }
            }
        default:
            return // Two-character sequences such as ESC 7 have no effect here.
        }
    }

    private mutating func csi(_ parameters: String, final: Character) {
        let numbers = parameters.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) }
        let first = numbers.first.flatMap { $0 } ?? 0
        let count = max(1, first)
        switch (parameters, final) {
        case (_, "A"): row = max(0, row - count)
        case (_, "B"): moveTo(row: row + count, column: column)
        case (_, "C"): column += count
        case (_, "D"): column = max(0, column - count)
        case (_, "G"): column = count - 1
        case (_, "H"), (_, "f"):
            let line = numbers.first.flatMap { $0 } ?? 1
            let position = numbers.count > 1 ? numbers[1] ?? 1 : 1
            moveTo(row: max(1, line) - 1, column: max(1, position) - 1)
        case ("", "K"), ("0", "K"):
            if cells[row].count > column { cells[row].removeSubrange(column...) }
        case ("1", "K"):
            for index in 0..<min(column + 1, cells[row].count) { cells[row][index] = " " }
        case ("2", "K"):
            cells[row] = []
        case ("", "J"), ("0", "J"):
            if cells[row].count > column { cells[row].removeSubrange(column...) }
            cells.removeSubrange((row + 1)...)
        case ("2", "J"), ("3", "J"):
            cells = Array(repeating: [], count: row + 1)
        case ("?25", "l"): isCursorVisible = false
        case ("?25", "h"): isCursorVisible = true
        case ("?1049", "h"):
            guard !isAltScreen else { return }
            savedMainScreen = Saved(cells: cells, row: row, column: column)
            cells = [[]]
            row = 0
            column = 0
            isAltScreen = true
        case ("?1049", "l"):
            guard isAltScreen else { return }
            if let saved = savedMainScreen { (cells, row, column) = (saved.cells, saved.row, saved.column) }
            isAltScreen = false
        default:
            break // Styling (m) and modes the renderer sets don't change the text.
        }
    }
}
