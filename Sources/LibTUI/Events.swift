public import LibTerminal

// MARK: Keys

extension View {
    /// Runs `action` when `key` is pressed, like SwiftUI's `onKeyPress`, handling the key. To
    /// decide whether to handle it, use ``onKeyPress(action:)`` and return `.ignored` for keys the
    /// view doesn't use.
    ///
    /// Keys go first to the focused view and the views around it, innermost first, then to every
    /// other handler, innermost first, until one handles the key.
    public func onKeyPress(_ key: Key, action: @escaping () -> Void) -> some View {
        onKeyPress { pressed in
            guard pressed == key else { return .ignored }
            action()
            return .handled
        }
    }

    /// Runs `action` when one of `keys` is pressed, handling it.
    public func onKeyPress(keys: Set<Key>, action: @escaping (Key) -> KeyPress.Result) -> some View {
        onKeyPress { keys.contains($0) ? action($0) : .ignored }
    }

    /// Offers every key to `action`. Return `.ignored` for keys the view doesn't use.
    public func onKeyPress(action: @escaping (Key) -> KeyPress.Result) -> some View {
        KeyHandlerView(content: self, handle: action)
    }

    /// Runs `action` with text pasted while bracketed paste is on. The paste goes to the innermost
    /// handler around the focused view, or else the last one declared. Without a paste handler,
    /// pastes arrive as key presses, one per character.
    public func onPaste(perform action: @escaping (String) -> Void) -> some View {
        PasteHandlerView(content: self, handle: action)
    }
}

struct KeyHandlerView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let handle: (Key) -> KeyPress.Result

    func makeNodes() -> [any LayoutNode] {
        ViewGraph.building.addKeyHandler(handle)
        return LibTUI.makeNodes(content)
    }
}

struct PasteHandlerView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let handle: (String) -> Void

    func makeNodes() -> [any LayoutNode] {
        ViewGraph.building.addPasteHandler(handle)
        return LibTUI.makeNodes(content)
    }
}

// MARK: Mouse

/// Which mouse events a handler receives.
public enum MouseScope: Sendable {
    /// Events over the view, found from where it was drawn in the last frame. Only in the full-screen
    /// presentation, where the program knows which rows it drew.
    case view
    /// Every event, wherever it is, with ``MouseEvent/row`` and ``MouseEvent/column`` counted from the
    /// top-left corner of the terminal.
    case window
}

extension View {
    /// Runs `action` when the view is clicked with the left button. The mouse must be on, with
    /// ``MouseTracking``. Clicks reach the innermost view under the pointer first, and views hidden
    /// under a layer drawn on top don't receive them.
    public func onTapGesture(perform action: @escaping () -> Void) -> some View {
        onMouse { event in
            if event.action == .press, event.button == .left { action() }
        }
    }

    /// Runs `action` with mouse events: over the view, or anywhere with `.window`.
    public func onMouse(_ scope: MouseScope = .view, perform action: @escaping (MouseEvent) -> Void) -> some View {
        MouseHandlerView(content: self, scope: scope, handle: action)
    }
}

struct MouseHandlerView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let scope: MouseScope
    let handle: (MouseEvent) -> Void

    func makeNode() -> any LayoutNode {
        let region = ViewGraph.building.addMouseHandler(scoped: scope == .view, handle)
        let child = LibTUI.makeNode(content)
        guard let region else { return child }
        return RegionNode(child: child, id: region)
    }
}

// MARK: Focus

private struct IsFocusedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the nearest focusable view around this one has focus. Components read it to decide
    /// whether to show a cursor and use keys.
    public var isFocused: Bool {
        get { self[IsFocusedKey.self] }
        set { self[IsFocusedKey.self] = newValue }
    }
}

extension View {
    /// Lets the view take focus, so keys go to its handlers first. Handlers inside it only get keys
    /// and pastes while it has focus. Tab and shift-tab move focus in the order views are declared,
    /// and the first focusable view has focus when nothing else does. Inside,
    /// ``EnvironmentValues/isFocused`` says whether it's focused.
    public func focusable(_ isFocusable: Bool = true) -> some View {
        FocusableView(content: self, isFocusable: isFocusable, registration: nil)
    }

    /// Focuses the view while `binding` is true, and sets it to whether the view has focus.
    public func focused(_ binding: FocusState<Bool>.Binding) -> some View {
        focused(binding, value: true)
    }

    /// Focuses the view while `binding` equals `value`, and sets it to `value` when the view gets
    /// focus.
    public func focused<Value: Hashable>(_ binding: FocusState<Value?>.Binding, equals value: Value) -> some View {
        focused(binding, value: value)
    }

    private func focused<Value: Hashable>(_ binding: FocusState<Value>.Binding, value: Value) -> some View {
        FocusableView(content: self, isFocusable: true, registration: ViewGraph.FocusRegistration(
            wantsFocus: { binding.value == value },
            isRequested: { binding.request.isPending },
            clearRequest: { binding.request.isPending = false },
            sync: { isFocused in
                if isFocused {
                    binding.sync(value)
                } else if binding.value == value {
                    binding.sync(binding.defaultValue)
                }
            }
        ))
    }
}

struct FocusableView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let isFocusable: Bool
    let registration: ViewGraph.FocusRegistration?

    func makeNodes() -> [any LayoutNode] {
        let graph = ViewGraph.building
        guard isFocusable else { return LibTUI.makeNodes(content) }
        graph.addFocusable(registration)
        let isFocused = graph.isBuildingFocused
        return graph.withFocusScope {
            graph.withEnvironment({ $0.isFocused = isFocused }) { LibTUI.makeNodes(content) }
        }
    }
}

// MARK: Identity

extension View {
    /// Gives the view an explicit identity. When `id` changes, it's a new view: its state resets,
    /// its tasks restart, and it appears again.
    public func id<ID: Hashable>(_ id: ID) -> some View {
        IdentifiedView(content: self, id: AnyHashable(id))
    }
}

struct IdentifiedView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let id: AnyHashable

    func makeNodes() -> [any LayoutNode] {
        LibTUI.makeNodes(content, at: .id(id))
    }
}
