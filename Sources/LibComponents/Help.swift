public import LibStyle
import LibTerminal
public import LibTUI

/// A one-line summary of key bindings, like `↑/k up   ↵ select   q quit`.
public struct Help: Hashable, Sendable {
    public var separator = "   "
    public var keyStyle = Style()
    public var descriptionStyle = Style()
    public var separatorStyle = Style()

    public init() {}

    /// The enabled bindings that have help, in order, followed by `pinned`. When they're wider than
    /// the view is offered, bindings are dropped from the end of `bindings`; pinned ones always stay,
    /// ending with an ellipsis if even they don't fit.
    @MainActor
    public func view(_ bindings: [KeyBinding], pinned: [KeyBinding] = []) -> some View {
        WidthReader { width in line(bindings, pinned: pinned, width: width) }
    }

    @MainActor
    private func line(_ bindings: [KeyBinding], pinned: [KeyBinding], width: Int?) -> Text {
        var entries = bindings.compactMap(Self.entry)
        let pinned = pinned.compactMap(Self.entry)
        if let width {
            while !entries.isEmpty, self.width(of: entries + pinned) > width {
                entries.removeLast()
            }
        }
        let parts = (entries + pinned).map { entry in
            Text(entry.key).style(keyStyle) + Text(" ") + Text(entry.description).style(descriptionStyle)
        }
        guard var line = parts.first else { return Text("") }
        for part in parts.dropFirst() {
            line = line + Text(separator).style(separatorStyle) + part
        }
        return line.lineLimit(1)
    }

    /// The columns `entries` take on one line, with separators between them.
    private func width(of entries: [KeyBinding.HelpEntry]) -> Int {
        let content = entries.reduce(0) { $0 + ANSI.displayWidth($1.key) + 1 + ANSI.displayWidth($1.description) }
        return content + max(0, entries.count - 1) * ANSI.displayWidth(separator)
    }

    private static func entry(_ binding: KeyBinding) -> KeyBinding.HelpEntry? {
        binding.isEnabled ? binding.help : nil
    }
}
