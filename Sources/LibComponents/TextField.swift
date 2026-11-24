public import LibStyle
import LibTerminal
public import LibTUI

/// How a ``TextField`` draws its parts. Set it for every field inside a view with
/// ``View/textFieldStyle(_:)``.
public struct TextFieldStyle: Hashable, Sendable {
    public var prompt = Style()
    public var text = Style()
    public var placeholder = Style().faint()
    public var cursor = Style().reverse()

    public init(prompt: Style = Style(), text: Style = Style(), placeholder: Style = Style().faint(), cursor: Style = Style().reverse()) {
        self.prompt = prompt
        self.text = text
        self.placeholder = placeholder
        self.cursor = cursor
    }
}

private struct TextFieldStyleKey: EnvironmentKey {
    static let defaultValue = TextFieldStyle()
}

extension EnvironmentValues {
    public var textFieldStyle: TextFieldStyle {
        get { self[TextFieldStyleKey.self] }
        set { self[TextFieldStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets how text fields inside this view are drawn.
    public func textFieldStyle(_ style: TextFieldStyle) -> some View {
        environment(\.textFieldStyle, style)
    }
}

/// A single-line text field, like SwiftUI's `TextField`, with a cursor and the usual editing keys:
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
///     @State private var name = ""
///     TextField("Your name", text: $name, prompt: "› ")
///
/// The field is focusable and only edits while it has focus; other printable keys are typed, and
/// keys it doesn't use, such as enter, go on to other handlers. Pastes are inserted at the cursor.
/// When the text is wider than the view, it scrolls to keep the cursor in sight; give the field a
/// width with `.frame(width:)`.
public struct TextField: View {
    let placeholder: String
    @Binding var text: String
    let prompt: String
    let characterLimit: Int?
    @State private var editor = TextInput()

    public init(_ placeholder: String = "", text: Binding<String>, prompt: String = "", characterLimit: Int? = nil) {
        self.placeholder = placeholder
        _text = text
        self.prompt = prompt
        self.characterLimit = characterLimit
    }

    public var body: some View {
        TextFieldContent(field: self, editor: $editor).focusable()
    }

    /// The editor, matched to the bound text: when the text changed from outside, the cursor moves
    /// to its end.
    func synced(_ editor: TextInput, isFocused: Bool, style: TextFieldStyle) -> TextInput {
        var editor = editor
        editor.characterLimit = characterLimit
        if editor.text != text { editor.text = text }
        editor.prompt = prompt
        editor.placeholder = placeholder
        editor.isFocused = isFocused
        editor.promptStyle = style.prompt
        editor.textStyle = style.text
        editor.placeholderStyle = style.placeholder
        editor.cursorStyle = style.cursor
        return editor
    }
}

/// The field inside its focusable wrapper, where it can read whether it's focused.
private struct TextFieldContent: View {
    let field: TextField
    @Binding var editor: TextInput
    @Environment(\.isFocused) private var isFocused
    @Environment(\.textFieldStyle) private var style

    var body: some View {
        let current = field.synced(editor, isFocused: isFocused, style: style)
        WidthReader { width in current.line(width: width) }
            .onKeyPress { key in
                // Keys only reach the field while it has focus.
                var edited = field.synced(editor, isFocused: true, style: style)
                guard edited.handle(key) else { return .ignored }
                apply(edited)
                return .handled
            }
            .onPaste { pasted in
                var edited = field.synced(editor, isFocused: true, style: style)
                edited.insert(pasted)
                apply(edited)
            }
    }

    private func apply(_ edited: TextInput) {
        editor = edited
        if field.text != edited.text { field.text = edited.text }
    }
}
