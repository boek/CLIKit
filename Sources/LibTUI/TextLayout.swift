import LibTerminal

// Measuring and reshaping text while keeping each part's style, for building lines of styled text,
// such as a document rendered for a ``Viewport``, without writing escape sequences.
extension Text {
    /// The text without styles.
    public var plainText: String {
        ANSI.strip(runs.map(\.string).joined())
    }

    /// The width of the widest line, in columns.
    public var width: Int {
        paragraphs.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 0
    }

    /// The text's lines, broken at line breaks and wrapped to `width` columns as ``Text`` wraps when
    /// it's offered that width: at spaces where possible, dropping the spaces at each break, and
    /// splitting words longer than the width. Each line keeps the styles of its parts.
    public func wrapped(toWidth width: Int) -> [Text] {
        paragraphs.flatMap { cells in
            Self.wrap(cells, toWidth: width).map(line)
        }
    }

    /// The text with each line cut to `width` columns, ending with `ellipsis`, in the style of the
    /// last part kept, where anything was cut.
    public func truncated(toWidth width: Int, ellipsis: String = "…") -> Text {
        let ellipsisWidth = ANSI.displayWidth(ellipsis)
        let lines = paragraphs.map { cells -> [Cell] in
            guard cells.reduce(0, { $0 + $1.width }) > width else { return cells }
            let room = max(0, width - ellipsisWidth)
            var kept: [Cell] = []
            var used = 0
            for cell in cells {
                guard used + cell.width <= room else { break }
                kept.append(cell)
                used += cell.width
            }
            guard ellipsisWidth <= width, !ellipsis.isEmpty else { return kept }
            let style = kept.last?.style ?? cells.first?.style ?? Style()
            return kept + [Cell(text: ellipsis, width: ellipsisWidth, isSpace: false, style: style)]
        }
        var text = line(Array(lines.joined(separator: [Cell.lineBreak])))
        text.limit = limit
        return text
    }

    // MARK: Cells

    /// A visible character, or escape sequences, with the style of the run it came from.
    private struct Cell {
        var text: String
        var width: Int
        var isSpace: Bool
        var style: Style

        static let lineBreak = Cell(text: "\n", width: 0, isSpace: false, style: Style())
    }

    /// The text's lines as cells, split at line breaks, with tabs as four spaces as ``Text`` draws
    /// them.
    private var paragraphs: [[Cell]] {
        var lines: [[Cell]] = [[]]
        for run in runs {
            for segment in ANSI.segments(run.string) {
                switch segment {
                case .escape(let escape):
                    lines[lines.count - 1].append(Cell(text: escape, width: 0, isSpace: false, style: run.style))
                case .character(let character, let width):
                    switch character {
                    case "\n", "\r\n":
                        lines.append([])
                    case "\t":
                        lines[lines.count - 1] += Array(repeating: Cell(text: " ", width: 1, isSpace: true, style: run.style), count: 4)
                    default:
                        lines[lines.count - 1].append(Cell(text: String(character), width: width, isSpace: character == " ", style: run.style))
                    }
                }
            }
        }
        return lines
    }

    /// A line of text from cells, joining neighbors of the same style into one part.
    private func line(_ cells: [Cell]) -> Text {
        var text = self
        text.limit = nil
        text.runs = []
        for cell in cells {
            if let last = text.runs.last, last.style == cell.style {
                text.runs[text.runs.count - 1].string += cell.text
            } else {
                text.runs.append(Run(string: cell.text, style: cell.style))
            }
        }
        return text
    }

    /// Breaks cells into rows of at most `width` columns, as `TextBlock.wrap` breaks a line.
    private static func wrap(_ cells: [Cell], toWidth width: Int) -> [[Cell]] {
        guard width > 0, cells.reduce(0, { $0 + $1.width }) > width else { return [cells] }
        var rows: [[Cell]] = [[]]
        var rowWidth = 0
        func newRow() {
            trimTrailingSpaces(&rows[rows.count - 1])
            rows.append([])
            rowWidth = 0
        }
        // Runs of spaces and runs of everything else; escapes join the run they're in.
        var tokens: [(cells: [Cell], width: Int, isSpace: Bool)] = []
        for cell in cells {
            let isSpace = cell.width == 0 ? (tokens.last?.isSpace ?? false) : cell.isSpace
            if tokens.isEmpty || tokens[tokens.count - 1].isSpace != isSpace {
                tokens.append(([], 0, isSpace))
            }
            tokens[tokens.count - 1].cells.append(cell)
            tokens[tokens.count - 1].width += cell.width
        }
        for token in tokens {
            if token.isSpace {
                // Spaces that would start a wrapped row, or overflow this one, become the break.
                if rowWidth + token.width > width || (rowWidth == 0 && rows.count > 1) {
                    if rowWidth > 0 { newRow() }
                } else {
                    rows[rows.count - 1] += token.cells
                    rowWidth += token.width
                }
                continue
            }
            if rowWidth + token.width <= width {
                rows[rows.count - 1] += token.cells
                rowWidth += token.width
                continue
            }
            if rowWidth > 0 { newRow() }
            for cell in token.cells {
                if rowWidth + cell.width > width && rowWidth > 0 { newRow() }
                rows[rows.count - 1].append(cell)
                rowWidth += cell.width
            }
        }
        trimTrailingSpaces(&rows[rows.count - 1])
        return rows
    }

    private static func trimTrailingSpaces(_ row: inout [Cell]) {
        while let last = row.last, last.isSpace { row.removeLast() }
    }
}
