extension View {
    /// Runs `action` after the first frame the view appears in.
    public func onAppear(perform action: @escaping () -> Void) -> some View {
        LifecycleView(content: self) { $0.onAppear = action }
    }

    /// Runs `action` after the first frame the view is no longer in, or when the program ends.
    public func onDisappear(perform action: @escaping () -> Void) -> some View {
        LifecycleView(content: self) { $0.onDisappear = action }
    }

    /// Starts `action` when the view appears and cancels it when the view disappears or the
    /// program ends, like SwiftUI's `task`. This is where a view does work with side effects, such
    /// as reading files or waiting on a timer:
    ///
    ///     .task {
    ///         do { contents = try await load(path) }
    ///         catch { exit(1, message: "Can't read \(path)") }
    ///     }
    public func task(_ action: @escaping @MainActor () async -> Void) -> some View {
        task(id: 0, action)
    }

    /// Like ``task(_:)``, also restarting `action` whenever `id` changes, cancelling the run before.
    public func task<ID: Hashable>(id: ID, _ action: @escaping @MainActor () async -> Void) -> some View {
        LifecycleView(content: self) { $0.task = (AnyHashable(id), action) }
    }

    /// Runs `action` with the old and new values after a frame in which `value` changed. With
    /// `initial`, it also runs after the first frame.
    public func onChange<Value: Hashable>(
        of value: Value,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: Value, _ newValue: Value) -> Void
    ) -> some View {
        ChangeObserverView(content: self, value: value, initial: initial, action: action)
    }

    /// Runs `action` after a frame in which `value` changed.
    public func onChange<Value: Hashable>(of value: Value, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        onChange(of: value, initial: initial) { _, _ in action() }
    }
}

struct LifecycleView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let change: (inout ViewGraph.Lifecycle) -> Void

    func makeNodes() -> [any LayoutNode] {
        ViewGraph.building.addLifecycle(change)
        return LibTUI.makeNodes(content)
    }
}

struct ChangeObserverView<Content: View, Value: Hashable>: View, ViewList {
    typealias Body = Never
    let content: Content
    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void

    func makeNodes() -> [any LayoutNode] {
        let action = action
        ViewGraph.building.addObserver(AnyHashable(value), initial: initial) { old, new in
            if let old = old.base as? Value, let new = new.base as? Value { action(old, new) }
        }
        return LibTUI.makeNodes(content)
    }
}
