public import LibStyle
public import LibTUI

/// A one-line summary of key bindings, like `↑/k up   ↵ select   q quit`.
public struct Help: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public var key: String
        public var description: String

        public init(key: String, description: String) {
            self.key = key
            self.description = description
        }
    }

    public var separator = "   "
    public var keyStyle = Style()
    public var descriptionStyle = Style()
    public var separatorStyle = Style()

    public init() {}

    /// The enabled bindings that have help, in order, followed by `pinned`. When they're wider than
    /// the view is offered, bindings are dropped from the end of `bindings`; pinned ones always stay.
    @MainActor
    public func view(_ bindings: [KeyBinding], pinned: [KeyBinding] = []) -> some View {
        WidthReader { width in line(bindings, pinned: pinned, width: width) }
    }

    private func line(_ bindings: [KeyBinding], pinned: [KeyBinding], width: Int?) -> String {
        var entries = bindings.compactMap(Self.entry)
        let pinnedEntries = pinned.compactMap(Self.entry)
        func line() -> String {
            (entries + pinnedEntries).map(render).joined(separator: separatorStyle(separator))
        }
        if let width {
            while !entries.isEmpty, TextBlock.width(line()) > width {
                entries.removeLast()
            }
        }
        return line()
    }

    private static func entry(_ binding: KeyBinding) -> Entry? {
        binding.isEnabled ? binding.help : nil
    }

    private func render(_ entry: Entry) -> String {
        keyStyle(entry.key) + " " + descriptionStyle(entry.description)
    }
}
