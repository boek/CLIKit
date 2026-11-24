public import LibTerminal

/// Keys that trigger an action, with help text describing them.
///
/// Bindings match keys in `switch` statements: `case keys.quit: return .quit`.
public struct KeyBinding: Hashable, Sendable {
    public var keys: [Key]
    /// How the binding appears in ``Help``, e.g. key `"↑/k"` and description `"up"`. Nil hides it.
    public var help: Help.Entry?
    /// Disabled bindings don't match keys and are left out of help.
    public var isEnabled: Bool

    public init(_ keys: [Key], help: Help.Entry? = nil, isEnabled: Bool = true) {
        self.keys = keys
        self.help = help
        self.isEnabled = isEnabled
    }

    public init(_ keys: Key..., help key: String, _ description: String) {
        self.init(keys, help: Help.Entry(key: key, description: description))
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
