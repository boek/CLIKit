public import LibTerminal

/// Keys that trigger an action, with help text describing them.
///
///     static let quit = KeyBinding(.character("q"), .escape, help: "q", "quit")
///
///     view.onKeyPress(Self.quit) { quit() }
///
/// Bindings also match keys in `switch` statements: `case keys.quit: quit()`. LibComponents'
/// `Help` shows the bindings' help as a line of hints.
public struct KeyBinding: Hashable, Sendable {
    /// How a binding appears in help, such as key `"↑/k"` and description `"up"`.
    public struct HelpEntry: Hashable, Sendable {
        public var key: String
        public var description: String

        public init(key: String, description: String) {
            self.key = key
            self.description = description
        }
    }

    public var keys: [Key]
    /// How the binding appears in help. Nil hides it.
    public var help: HelpEntry?
    /// Disabled bindings don't match keys and are left out of help.
    public var isEnabled: Bool

    public init(_ keys: [Key], help: HelpEntry? = nil, isEnabled: Bool = true) {
        self.keys = keys
        self.help = help
        self.isEnabled = isEnabled
    }

    /// A binding with help. With no keys, it only shows help, for keys handled elsewhere:
    /// `KeyBinding(help: "↑↓", "move")`.
    public init(_ keys: Key..., help key: String, _ description: String) {
        self.init(keys, help: HelpEntry(key: key, description: description))
    }

    public func matches(_ key: Key) -> Bool {
        isEnabled && keys.contains(key)
    }

    /// A copy that's enabled only when `condition` holds.
    public func enabled(_ condition: Bool) -> KeyBinding {
        var copy = self
        copy.isEnabled = condition
        return copy
    }

    public static func ~= (binding: KeyBinding, key: Key) -> Bool {
        binding.matches(key)
    }
}

extension View {
    /// Runs `action` when a key of `binding` is pressed, handling it. A disabled binding matches
    /// nothing.
    public func onKeyPress(_ binding: KeyBinding, action: @escaping () -> Void) -> some View {
        onKeyPress { key in
            guard binding.matches(key) else { return .ignored }
            action()
            return .handled
        }
    }
}
