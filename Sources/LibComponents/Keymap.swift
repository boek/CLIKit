public import LibTerminal
public import LibTUI

/// A table pairing key bindings with actions, so one list drives both key handling and the help
/// line, and the help can't drift from what the keys do.
///
///     enum Action { case play, search, quit }
///
///     var keymap: Keymap<Action> {
///         Keymap([(Keys.select, nil), (Keys.play, .play), (Keys.search, .search)],
///                pinned: [(Keys.quit, .quit)])
///     }
///
///     var body: some View {
///         VStack {
///             library
///             help.view(keymap, where: isAvailable)
///         }
///         .onKeyPress { key in
///             guard let action = keymap.action(for: key, where: isAvailable) else { return .ignored }
///             perform(action)
///             return .handled
///         }
///     }
///
/// An entry with a nil action only shows help, for keys a component handles itself, such as a
/// list's arrows.
public struct Keymap<Action> {
    public struct Entry {
        public var binding: KeyBinding
        /// Nil for an entry that only shows help.
        public var action: Action?

        public init(_ binding: KeyBinding, _ action: Action?) {
            self.binding = binding
            self.action = action
        }
    }

    /// Entries in the order the help shows them; on a narrow screen, help drops them from the end.
    public var entries: [Entry]
    /// Entries the help always shows, after the others.
    public var pinned: [Entry]

    public init(_ entries: [Entry], pinned: [Entry] = []) {
        self.entries = entries
        self.pinned = pinned
    }

    public init(_ entries: [(KeyBinding, Action?)], pinned: [(KeyBinding, Action?)] = []) {
        self.init(entries.map { Entry($0.0, $0.1) }, pinned: pinned.map { Entry($0.0, $0.1) })
    }

    /// The first action bound to `key` for which `isAvailable` holds, searching the entries and then
    /// the pinned ones. Disabled bindings don't match.
    public func action(for key: Key, where isAvailable: (Action) -> Bool = { _ in true }) -> Action? {
        (entries + pinned).lazy
            .compactMap { $0.binding.matches(key) ? $0.action : nil }
            .first(where: isAvailable)
    }

    /// The bindings for ``Help``, with those whose action isn't available disabled, which hides
    /// them. Help-only entries always show.
    public func bindings(where isAvailable: (Action) -> Bool = { _ in true }) -> (bindings: [KeyBinding], pinned: [KeyBinding]) {
        func binding(_ entry: Entry) -> KeyBinding {
            guard let action = entry.action, !isAvailable(action) else { return entry.binding }
            return entry.binding.enabled(false)
        }
        return (entries.map(binding), pinned.map(binding))
    }
}

extension Keymap: Sendable where Action: Sendable {}
extension Keymap.Entry: Sendable where Action: Sendable {}
extension Keymap: Equatable where Action: Equatable {}
extension Keymap.Entry: Equatable where Action: Equatable {}
extension Keymap: Hashable where Action: Hashable {}
extension Keymap.Entry: Hashable where Action: Hashable {}

extension Help {
    /// The keymap's help, leaving out entries whose action isn't available. Like
    /// ``view(_:pinned:)``, entries are dropped from the end when there isn't room, and pinned
    /// ones always stay.
    @MainActor
    public func view<Action>(_ keymap: Keymap<Action>, where isAvailable: (Action) -> Bool = { _ in true }) -> some View {
        let (bindings, pinned) = keymap.bindings(where: isAvailable)
        return view(bindings, pinned: pinned)
    }
}
