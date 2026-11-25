public import LibStyle
package import LibTerminal
package import LibTUI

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
/// The editing state behind a ``TextField``: the text, the cursor, and how keys change them.
/// ``handle(_:)`` returns false for keys it doesn't use, such as enter or escape.
package struct TextInput: Hashable, Sendable {
    private var characters: [Character]
    /// The cursor's position, as a character offset from 0 to the text's length.
    package private(set) var cursor: Int

    package var prompt: String
    /// Shown, dimmed, when the field is empty.
    package var placeholder: String
    /// The most characters the field accepts.
    package var characterLimit: Int?
    /// Unfocused fields ignore keys and hide the cursor.
    package var isFocused = true

    package var promptStyle = Style()
    package var textStyle = Style()
    package var placeholderStyle = Style().faint()
    package var cursorStyle = Style().reverse()

    package init(text: String = "", placeholder: String = "", prompt: String = "") {
        characters = Array(text)
        cursor = characters.count
        self.placeholder = placeholder
        self.prompt = prompt
    }

    /// The field's text. Setting it moves the cursor to the end.
    package var text: String {
        get { String(characters) }
        set {
            characters = Array(newValue)
            if let characterLimit { characters = Array(characters.prefix(characterLimit)) }
            cursor = characters.count
        }
    }

    package var isEmpty: Bool { characters.isEmpty }

    package mutating func moveCursor(to offset: Int) {
        cursor = min(max(0, offset), characters.count)
    }

    /// Inserts text at the cursor, such as a paste, up to the character limit.
    package mutating func insert(_ string: String) {
        var new = Array(string.filter { !$0.isNewline })
        if let characterLimit { new = Array(new.prefix(max(0, characterLimit - characters.count))) }
        characters.insert(contentsOf: new, at: cursor)
        cursor += new.count
    }

    package mutating func handle(_ key: Key) -> Bool {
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

    /// The field drawn as a view, as a ``TextField`` draws it.
    @MainActor
    package func view() -> some View {
        WidthReader { width in line(width: width) }
    }

    /// The prompt and text, on one line, for a view offered `width`. When the text is wider, it
    /// scrolls to keep the cursor in sight.
    @MainActor
    func line(width: Int?) -> Text {
        let width = width.map { max(0, $0 - ANSI.displayWidth(prompt)) }
        let field = characters.isEmpty && !placeholder.isEmpty ? placeholderText(width: width) : text(width: width)
        return (prompt.isEmpty ? field : Text(prompt).style(promptStyle) + field).lineLimit(1)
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

    @MainActor
    private func placeholderText(width: Int?) -> Text {
        func fitted(_ text: String, reserving reserved: Int = 0) -> String {
            guard let width else { return text }
            return TextBlock.truncate(text, toWidth: max(0, width - reserved), ellipsis: "")
        }
        guard isFocused, let first = placeholder.first else { return Text(fitted(placeholder)).style(placeholderStyle) }
        return Text(String(first)).style(cursorStyle)
            + Text(fitted(String(placeholder.dropFirst()), reserving: 1)).style(placeholderStyle)
    }

    /// The text, scrolled so the cursor is visible, with the cursor drawn over its character (or a
    /// space past the end).
    @MainActor
    private func text(width: Int?) -> Text {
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

        func run(_ range: Range<Int>) -> Text {
            Text(String(cells[range].map(\.character))).style(textStyle)
        }
        guard showsCursor, (start..<end).contains(cursor) else { return run(start..<end) }
        return run(start..<cursor) + Text(String(cells[cursor].character)).style(cursorStyle) + run((cursor + 1)..<end)
    }
}
