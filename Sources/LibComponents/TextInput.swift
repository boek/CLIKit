public import LibStyle
public import LibTerminal
public import LibTUI

/// A single-line text field with a cursor and the usual editing keys:
///
/// | Keys | Action |
/// |---|---|
/// | ← → / ctrl+b ctrl+f | Move by character |
/// | alt+← alt+→ / alt+b alt+f | Move by word |
/// | home end / ctrl+a ctrl+e | Move to the start or end |
/// | backspace, delete / ctrl+d | Delete a character |
/// | alt+backspace / ctrl+w | Delete the previous word |
/// | ctrl+u, ctrl+k | Delete to the start or end |
///
/// Other printable keys are typed. When the text is wider than the view, it scrolls to keep the
/// cursor in sight.
///
/// Keep the field in your model and forward keys to ``handle(_:)``; it returns false for keys it
/// doesn't use, such as enter or escape, so you can act on them.
public struct TextInput: Hashable, Sendable {
    private var characters: [Character]
    /// The cursor's position, as a character offset from 0 to the text's length.
    public private(set) var cursor: Int

    public var prompt: String
    /// Shown, dimmed, when the field is empty.
    public var placeholder: String
    /// The most characters the field accepts.
    public var characterLimit: Int?
    /// Unfocused fields ignore keys and hide the cursor.
    public var isFocused = true

    public var promptStyle = Style()
    public var textStyle = Style()
    public var placeholderStyle = Style().faint()
    public var cursorStyle = Style().reverse()

    public init(text: String = "", placeholder: String = "", prompt: String = "") {
        characters = Array(text)
        cursor = characters.count
        self.placeholder = placeholder
        self.prompt = prompt
    }

    /// The field's text. Setting it moves the cursor to the end.
    public var text: String {
        get { String(characters) }
        set {
            characters = Array(newValue)
            if let characterLimit { characters = Array(characters.prefix(characterLimit)) }
            cursor = characters.count
        }
    }

    public var isEmpty: Bool { characters.isEmpty }

    public mutating func moveCursor(to offset: Int) {
        cursor = min(max(0, offset), characters.count)
    }

    /// Inserts text at the cursor, such as a paste, up to the character limit.
    public mutating func insert(_ string: String) {
        var new = Array(string.filter { !$0.isNewline })
        if let characterLimit { new = Array(new.prefix(max(0, characterLimit - characters.count))) }
        characters.insert(contentsOf: new, at: cursor)
        cursor += new.count
    }

    public mutating func handle(_ key: Key) -> Bool {
        guard isFocused else { return false }
        switch key {
        case .left, .ctrl("b"): moveCursor(to: cursor - 1)
        case .right, .ctrl("f"): moveCursor(to: cursor + 1)
        case Key(.left, modifiers: .alt), .alt("b"): moveCursor(to: wordStart(before: cursor))
        case Key(.right, modifiers: .alt), .alt("f"): moveCursor(to: wordEnd(after: cursor))
        case .home, .ctrl("a"): moveCursor(to: 0)
        case .end, .ctrl("e"): moveCursor(to: characters.count)
        case .backspace, .ctrl("h"):
            delete(cursor - 1..<cursor)
        case .delete, .ctrl("d"):
            delete(cursor..<cursor + 1)
        case Key(.backspace, modifiers: .alt), .ctrl("w"):
            delete(wordStart(before: cursor)..<cursor)
        case .ctrl("u"):
            delete(0..<cursor)
        case .ctrl("k"):
            delete(cursor..<characters.count)
        default:
            guard let scalar = key.character else { return false }
            insert(String(scalar))
        }
        return true
    }

    /// The prompt and text, on one line. When the text is wider than the view is offered, it scrolls
    /// to keep the cursor in sight; give the field a width with `.frame(width:)`.
    public func view() -> some View {
        WidthReader { width in line(width: width) }
    }

    private func line(width: Int?) -> String {
        let width = width.map { max(0, $0 - ANSI.displayWidth(prompt)) }
        let field = characters.isEmpty && !placeholder.isEmpty ? placeholderView(width: width) : textView(width: width)
        return (prompt.isEmpty ? "" : promptStyle(prompt)) + field
    }

    // MARK: Editing

    private mutating func delete(_ range: Range<Int>) {
        let range = max(0, range.lowerBound)..<min(characters.count, range.upperBound)
        guard !range.isEmpty else { return }
        characters.removeSubrange(range)
        if cursor > range.lowerBound { cursor = max(range.lowerBound, cursor - range.count) }
    }

    /// The start of the word before `offset`, skipping any spaces just before it.
    private func wordStart(before offset: Int) -> Int {
        var index = offset
        while index > 0, characters[index - 1].isWhitespace { index -= 1 }
        while index > 0, !characters[index - 1].isWhitespace { index -= 1 }
        return index
    }

    /// The end of the word after `offset`, skipping any spaces just after it.
    private func wordEnd(after offset: Int) -> Int {
        var index = offset
        while index < characters.count, characters[index].isWhitespace { index += 1 }
        while index < characters.count, !characters[index].isWhitespace { index += 1 }
        return index
    }

    // MARK: Drawing

    private func placeholderView(width: Int?) -> String {
        func fitted(_ text: String, reserving reserved: Int = 0) -> String {
            guard let width else { return text }
            return TextBlock.truncate(text, toWidth: max(0, width - reserved), ellipsis: "")
        }
        guard isFocused, let first = placeholder.first else { return placeholderStyle(fitted(placeholder)) }
        return cursorStyle(String(first)) + placeholderStyle(fitted(String(placeholder.dropFirst()), reserving: 1))
    }

    /// The text, scrolled so the cursor is visible, with the cursor drawn over its character (or a
    /// space past the end).
    private func textView(width: Int?) -> String {
        var cells = characters.map { (character: $0, width: ANSI.displayWidth(String($0))) }
        let showsCursor = isFocused
        if showsCursor && cursor == characters.count { cells.append((" ", 1)) }

        var start = 0
        var end = cells.count
        if let width {
            // Scroll right just far enough that the cursor's cell fits.
            if showsCursor {
                var used = cells[...cursor].reduce(0) { $0 + $1.width }
                while used > width, start < cursor {
                    used -= cells[start].width
                    start += 1
                }
            }
            var used = 0
            end = start
            while end < cells.count, used + cells[end].width <= width {
                used += cells[end].width
                end += 1
            }
        }

        func run(_ range: Range<Int>) -> String {
            let text = String(cells[range].map(\.character))
            return text.isEmpty ? "" : textStyle(text)
        }
        guard showsCursor, (start..<end).contains(cursor) else { return run(start..<end) }
        return run(start..<cursor) + cursorStyle(String(cells[cursor].character)) + run((cursor + 1)..<end)
    }
}
