public import LibTerminal

public enum HorizontalAlignment: Hashable, Sendable {
    case leading, center, trailing
}

public enum VerticalAlignment: Hashable, Sendable {
    case top, center, bottom
}

/// Measuring and reshaping text that may contain escape sequences. A *block* is text of one or more
/// lines separated by `"\n"`; widths are in terminal columns.
public enum TextBlock {
    /// The block's lines, treating `"\r\n"` as a line break and expanding tabs to four spaces.
    public static func lines(_ block: String) -> [String] {
        var text = block
        // Checking bytes is much faster than searching characters, and most text has neither.
        if text.utf8.contains(UInt8(ascii: "\r")), text.contains("\r\n") { text = text.replacing("\r\n", with: "\n") }
        if text.utf8.contains(UInt8(ascii: "\t")) { text = text.replacing("\t", with: "    ") }
        // A line feed always ends a character, so splitting the bytes splits the same places.
        return text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            .map { String(Substring($0)) }
    }

    /// The width of the block's widest line.
    public static func width(_ block: String) -> Int {
        lines(block).map(ANSI.displayWidth).max() ?? 0
    }

    public static func height(_ block: String) -> Int {
        lines(block).count
    }

    /// Cuts a line to `width` columns, ending it with `ellipsis` when anything was removed.
    public static func truncate(_ line: String, toWidth width: Int, ellipsis: String = "…") -> String {
        guard ANSI.displayWidth(line) > width else { return line }
        let ellipsisWidth = ANSI.displayWidth(ellipsis)
        guard width >= ellipsisWidth else { return ANSI.truncate(line, toWidth: max(0, width)) }
        return ANSI.truncate(line, toWidth: width - ellipsisWidth) + ellipsis
    }

    /// Adds spaces so the line is `width` columns wide. Lines that are already wider are unchanged.
    public static func pad(_ line: String, toWidth width: Int, alignment: HorizontalAlignment = .leading) -> String {
        let extra = width - ANSI.displayWidth(line)
        guard extra > 0 else { return line }
        switch alignment {
        case .leading: return line + spaces(extra)
        case .trailing: return spaces(extra) + line
        case .center: return spaces(extra / 2) + line + spaces(extra - extra / 2)
        }
    }

    /// Breaks a line into lines of at most `width` columns, at spaces where possible. Words longer
    /// than the width are split. Each resulting line carries the styles active at its start and
    /// resets at its end, so lines can be drawn independently.
    public static func wrap(_ line: String, toWidth width: Int) -> [String] {
        guard width > 0, ANSI.displayWidth(line) > width else { return [line] }

        var rows: [[ANSI.Segment]] = [[]]
        var rowWidth = 0
        func newRow() {
            trimTrailingSpaces(&rows[rows.count - 1])
            rows.append([])
            rowWidth = 0
        }

        for token in tokens(ANSI.segments(line)) {
            let escapes = token.segments.filter { if case .escape = $0 { true } else { false } }
            if token.isSpace {
                // Spaces that would start a wrapped row, or overflow this one, become the break.
                if rowWidth + token.width > width || (rowWidth == 0 && rows.count > 1) {
                    rows[rows.count - 1] += escapes
                    if rowWidth > 0 { newRow() }
                } else {
                    rows[rows.count - 1] += token.segments
                    rowWidth += token.width
                }
                continue
            }
            if rowWidth + token.width <= width {
                rows[rows.count - 1] += token.segments
                rowWidth += token.width
                continue
            }
            if rowWidth > 0 { newRow() }
            for segment in token.segments {
                if case .character(_, let characterWidth) = segment {
                    if rowWidth + characterWidth > width && rowWidth > 0 { newRow() }
                    rowWidth += characterWidth
                }
                rows[rows.count - 1].append(segment)
            }
        }
        trimTrailingSpaces(&rows[rows.count - 1])
        return balanceStyles(rows.map(string))
    }

    /// Makes each line self-contained: styles still active at the end of a line are reset there
    /// and turned back on at the start of the next.
    package static func balanceStyles(_ lines: [String]) -> [String] {
        var active: [String] = []
        return lines.map { line in
            let prefix = active.joined()
            track(line, in: &active)
            return prefix + line + (active.isEmpty ? "" : ANSI.reset)
        }
    }

    /// Columns `start..<end` of a line, as a line of its own: it begins with the styles in effect
    /// at `start` and resets at its end if any are still on, so it can be drawn anywhere. A wide
    /// character cut by either edge becomes spaces for the columns inside the slice. The result is
    /// narrower than `end - start` only when the line is.
    public static func slice(_ line: String, from start: Int, to end: Int) -> String {
        let start = max(0, start)
        guard end > start else { return "" }
        var active: [String] = []
        var result = ""
        var started = false
        var column = 0
        func begin() {
            guard !started else { return }
            started = true
            result = active.joined()
        }
        for segment in ANSI.segments(line) {
            switch segment {
            case .escape(let escape):
                // Escapes before the first character only change the styles it starts with.
                if column >= end { continue }
                if started { result += escape }
                track(escape, in: &active)
            case .character(let character, let width):
                if column >= end { break }
                defer { column += width }
                guard column + width > start else { continue }
                begin()
                if column < start || column + width > end {
                    result += spaces(min(column + width, end) - max(column, start))
                } else {
                    result.append(character)
                }
            }
        }
        return started && !active.isEmpty ? result + ANSI.reset : result
    }

    /// Updates the SGR sequences in effect, `active`, with those in `text`.
    private static func track(_ text: String, in active: inout [String]) {
        for piece in SGR.pieces(text) {
            guard case .sequence(let parameters) = piece else { continue }
            if let reset = parameters.lastIndex(where: \.isReset) {
                active = SGR.sequence(Array(parameters[(reset + 1)...])).map { [$0] } ?? []
            } else if parameters.isEmpty {
                active = []
            } else if let sequence = SGR.sequence(parameters) {
                active.append(sequence)
            }
        }
    }

    static func spaces(_ count: Int) -> String {
        String(repeating: " ", count: max(0, count))
    }

    private struct Token {
        var segments: [ANSI.Segment] = []
        var width = 0
        var isSpace: Bool
    }

    /// Groups segments into runs of spaces and runs of everything else. Escapes join the run they're in.
    private static func tokens(_ segments: [ANSI.Segment]) -> [Token] {
        var tokens: [Token] = []
        for segment in segments {
            switch segment {
            case .escape:
                if tokens.isEmpty { tokens.append(Token(isSpace: false)) }
                tokens[tokens.count - 1].segments.append(segment)
            case .character(let character, let width):
                let isSpace = character == " "
                if tokens.last?.isSpace != isSpace || tokens.isEmpty { tokens.append(Token(isSpace: isSpace)) }
                tokens[tokens.count - 1].segments.append(segment)
                tokens[tokens.count - 1].width += width
            }
        }
        return tokens
    }

    private static func trimTrailingSpaces(_ row: inout [ANSI.Segment]) {
        var index = row.endIndex
        while index > row.startIndex {
            let previous = row.index(before: index)
            switch row[previous] {
            case .character(" ", _): row.remove(at: previous)
            case .escape: break
            case .character: return
            }
            index = previous
        }
    }

    private static func string(_ segments: [ANSI.Segment]) -> String {
        var text = ""
        for segment in segments {
            switch segment {
            case .escape(let escape): text += escape
            case .character(let character, _): text.append(character)
            }
        }
        return text
    }
}
