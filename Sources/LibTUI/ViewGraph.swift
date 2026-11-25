public import LibTerminal

/// Where a view sits in the tree: the structural position that gives it identity across frames,
/// as in SwiftUI. State, focus, and tasks belong to a path, so a view keeps them while it stays in
/// the same place and loses them when it leaves.
package struct ViewPath: Hashable, CustomStringConvertible {
    package enum Component: Hashable {
        /// The view's type at this position: a different type is a different view.
        case type(ObjectIdentifier)
        /// A child's place among its siblings, or which branch of a condition was taken.
        case index(Int)
        /// An explicit identity, from `ForEach` or `.id(_:)`.
        case id(AnyHashable)
    }

    package var components: [Component] = []

    /// Whether this path is `other` or one of its ancestors.
    func isPrefix(of other: ViewPath) -> Bool {
        components.count <= other.components.count && Array(other.components.prefix(components.count)) == components
    }

    package var description: String {
        components.map { component in
            switch component {
            case .type: "T"
            case .index(let index): "\(index)"
            case .id(let id): "#\(id)"
            }
        }.joined(separator: "/")
    }
}

/// What a view is built with: its position and environment. Views built later, such as a
/// `GeometryReader`'s content, are built with the context captured where they were declared.
@MainActor
struct BuildContext {
    var path = ViewPath()
    var environment = EnvironmentValues()
    /// The nearest focusable view around the one being built, if any.
    var focusScope: ViewPath?
}

/// Whether a key handler used a key.
public enum KeyPress {
    public enum Result: Sendable {
        /// The key was used; it goes no further.
        case handled
        /// The key wasn't used; it goes on to the next handler.
        case ignored
    }
}

/// The persistent tree behind the views of a running program, as SwiftUI keeps one behind its
/// view values. Each frame, the views are built again; the graph keeps their state by path, collects
/// the handlers they declare, and starts and stops their tasks as they come and go.
@MainActor
package final class ViewGraph {
    /// The graph views are being built in, if any.
    static var current: ViewGraph?

    /// The graph views are being built in. Views are only built inside ``frame(_:)``.
    static var building: ViewGraph {
        guard let current else { preconditionFailure("Views are built inside a ViewGraph frame") }
        return current
    }

    /// Called when state the views depend on changes, so the host can draw another frame.
    package var onInvalidate: () -> Void = {}
    /// The environment the root view is built with.
    package var rootEnvironment = EnvironmentValues()

    private(set) var context = BuildContext()

    // Persistent state, by path and property index.
    private var storage: [ViewPath: [Int: AnyObject]] = [:]
    private var visited: Set<ViewPath> = []

    // Handlers collected while building the current frame, in tree order.
    private var keyHandlers: [ViewPath: KeyHandler] = [:]
    private var keyOrder: [ViewPath] = []
    private var pasteHandlers: [ViewPath: PasteHandler] = [:]
    private var pasteOrder: [ViewPath] = []
    private var mouseHandlers: [ViewPath: MouseHandler] = [:]
    private var mouseOrder: [ViewPath] = []
    private var focusables: [ViewPath] = []
    private var focusBindings: [ViewPath: FocusRegistration] = [:]

    /// The focused view, if any.
    package private(set) var focusedPath: ViewPath?

    // Lifecycle.
    private var lifecycle: [ViewPath: Lifecycle] = [:]
    private var appeared: Set<ViewPath> = []
    private var running: [ViewPath: RunningTask] = [:]
    private var observedValues: [ViewPath: ObservedValue] = [:]

    // Regions for mouse handlers.
    private var regionNumbers: [ViewPath: Int] = [:]
    private var nextRegionNumber = 0

    /// Whether views built in the graph are running: a live graph keeps focus and runs lifecycle
    /// actions and tasks, while a graph for drawing a view once only keeps state for the frame.
    let isLive: Bool

    package init(live: Bool = true) {
        isLive = live
    }

    // MARK: Frames

    /// Builds a frame: `body` builds, lays out, and draws the views. Handlers, focus, and lifecycle
    /// are updated once it returns.
    package func frame<T>(_ body: () throws -> T) rethrows -> T {
        beginFrame()
        let previous = Self.current
        Self.current = self
        defer { Self.current = previous }
        context = BuildContext(path: ViewPath(), environment: rootEnvironment)
        let result = try body()
        endFrame()
        return result
    }

    private func beginFrame() {
        visited = []
        keyHandlers = [:]
        keyOrder = []
        pasteHandlers = [:]
        pasteOrder = []
        mouseHandlers = [:]
        mouseOrder = []
        focusables = []
        focusBindings = [:]
        lifecycle = [:]
        pendingObservations = [:]
    }

    private func endFrame() {
        // State belongs to views still in the tree.
        storage = storage.filter { visited.contains($0.key) }
        regionNumbers = regionNumbers.filter { visited.contains($0.key) || mouseHandlers[$0.key] != nil }
        guard isLive else { return }
        resolveFocus()
        updateLifecycle()
    }

    /// Stops every task, as when the program ends.
    package func stop() {
        running.values.forEach { $0.task.cancel() }
        running = [:]
        for path in appeared {
            previousLifecycle[path]?.onDisappear?()
        }
        appeared = []
        previousLifecycle = [:]
    }

    func invalidate() {
        onInvalidate()
    }

    // MARK: Building

    /// Builds with `component` added to the path.
    func child<T>(_ component: ViewPath.Component, _ body: () -> T) -> T {
        // Extending the path in place saves copying it for every view. Everything that changes the
        // context while building restores it, so the path ends as it started.
        context.path.components.append(component)
        defer { context.path.components.removeLast() }
        return body()
    }

    /// Builds with a changed environment.
    func withEnvironment<T>(_ change: (inout EnvironmentValues) -> Void, _ body: () -> T) -> T {
        let saved = context
        change(&context.environment)
        defer { context = saved }
        return body()
    }

    /// Builds with a context captured earlier.
    func restoring<T>(_ captured: BuildContext, _ body: () -> T) -> T {
        let saved = context
        context = captured
        defer { context = saved }
        return body()
    }

    /// Connects a view's dynamic properties, such as `@State` and `@Environment`, to the graph
    /// before its body is built.
    func install<V: View>(_ view: V) {
        let path = context.path
        visited.insert(path)
        // Reflecting a view is slow, and most view types have no dynamic properties: remember them.
        let type = ObjectIdentifier(V.self)
        guard !Self.typesWithoutProperties.contains(type) else { return }
        var hasProperties = false
        for (index, child) in Mirror(reflecting: view).children.enumerated() {
            guard let property = child.value as? any GraphProperty else { continue }
            hasProperties = true
            property.install(in: self, at: path, index: index)
        }
        if !hasProperties { Self.typesWithoutProperties.insert(type) }
    }

    /// View types found to have no dynamic properties, whose values needn't be reflected.
    private static var typesWithoutProperties: Set<ObjectIdentifier> = []

    /// The storage for a view's property, made by `make` the first time.
    func storage<S: AnyObject>(at path: ViewPath, index: Int, make: () -> S) -> S {
        if let existing = storage[path]?[index] as? S { return existing }
        let made = make()
        storage[path, default: [:]][index] = made
        return made
    }

    // MARK: Handlers

    struct KeyHandler {
        let path: ViewPath
        /// The focusable view the handler is inside: it only gets keys while that view has focus or
        /// contains the view that does.
        let scope: ViewPath?
        let handle: (Key) -> KeyPress.Result
    }

    struct PasteHandler {
        let scope: ViewPath?
        let handle: (String) -> Void
    }

    struct MouseHandler {
        let path: ViewPath
        let region: RegionID?
        let handle: (MouseEvent) -> Void
    }

    struct FocusRegistration {
        /// Whether the binding says this view should be focused.
        let wantsFocus: () -> Bool
        /// Whether the program set the binding since the graph last applied it.
        let isRequested: () -> Bool
        let clearRequest: () -> Void
        /// Sets the binding to whether this view is focused, without counting as a request.
        let sync: (Bool) -> Void
    }

    func addKeyHandler(_ handle: @escaping (Key) -> KeyPress.Result) {
        let path = context.path
        if keyHandlers[path] == nil { keyOrder.append(path) }
        keyHandlers[path] = KeyHandler(path: path, scope: context.focusScope, handle: handle)
    }

    func addPasteHandler(_ handle: @escaping (String) -> Void) {
        let path = context.path
        if pasteHandlers[path] == nil { pasteOrder.append(path) }
        pasteHandlers[path] = PasteHandler(scope: context.focusScope, handle: handle)
    }

    /// Registers a mouse handler. With `scoped`, it gets events over the view, and the view is
    /// tagged with the returned region; otherwise it gets every event.
    func addMouseHandler(scoped: Bool, _ handle: @escaping (MouseEvent) -> Void) -> RegionID? {
        let path = context.path
        let region = scoped ? regionID(for: path) : nil
        if mouseHandlers[path] == nil { mouseOrder.append(path) }
        mouseHandlers[path] = MouseHandler(path: path, region: region, handle: handle)
        return region
    }

    private func regionID(for path: ViewPath) -> RegionID {
        if let number = regionNumbers[path] { return RegionID(HandlerRegion(number: number)) }
        let number = nextRegionNumber
        nextRegionNumber += 1
        regionNumbers[path] = number
        return RegionID(HandlerRegion(number: number))
    }

    func addFocusable(_ registration: FocusRegistration? = nil) {
        let path = context.path
        if !focusables.contains(path) { focusables.append(path) }
        if let registration { focusBindings[path] = registration }
    }

    /// Builds the contents of a focusable view, whose handlers only get input while it's focused.
    func withFocusScope<T>(_ body: () -> T) -> T {
        let saved = context
        context.focusScope = context.path
        defer { context = saved }
        return body()
    }

    /// Whether a handler inside `scope` gets input now.
    private func isActive(_ scope: ViewPath?) -> Bool {
        guard let scope else { return true }
        guard let focusedPath else { return false }
        return scope.isPrefix(of: focusedPath)
    }

    /// Whether the view being built is focused, as of the last frame.
    var isBuildingFocused: Bool {
        focusedPath == context.path
    }

    /// Whether any handler wants pastes.
    package var handlesPaste: Bool { !pasteOrder.isEmpty }
    /// Whether any handler wants keys.
    package var handlesKeys: Bool { !keyOrder.isEmpty }
    /// Whether any handler wants the mouse.
    package var handlesMouse: Bool { !mouseOrder.isEmpty }
    /// Whether any view can take focus.
    package var hasFocusables: Bool { !focusables.isEmpty }

    // MARK: Dispatch

    /// Offers a key to the handlers: first the focused view and its ancestors, innermost first,
    /// then every other handler, innermost first, until one handles it. Handlers inside a focusable
    /// view only get keys while it's focused. Tab and shift-tab that no handler uses move focus.
    /// Returns whether anything used the key.
    @discardableResult
    package func dispatch(_ key: Key) -> Bool {
        let chain: [ViewPath]
        if let focusedPath {
            chain = keyOrder.filter { $0.isPrefix(of: focusedPath) }.sorted { $0.components.count > $1.components.count }
        } else {
            chain = []
        }
        let inChain = Set(chain)
        let rest = keyOrder.reversed().filter { !inChain.contains($0) }
        for path in chain + rest {
            guard let handler = keyHandlers[path], isActive(handler.scope) else { continue }
            if handler.handle(key) == .handled { return true }
        }
        switch key {
        case .tab: return moveFocus(by: 1)
        case Key(.tab, modifiers: .shift): return moveFocus(by: -1)
        default: return false
        }
    }

    /// Gives a paste to the innermost handler on the focus chain, or else the last declared that
    /// isn't inside an unfocused view.
    package func dispatch(paste text: String) {
        let active = pasteOrder.filter { pasteHandlers[$0].map { isActive($0.scope) } ?? false }
        let target = focusedPath.flatMap { focused in
            active.filter { $0.isPrefix(of: focused) }.max { $0.components.count < $1.components.count }
        } ?? active.last
        if let target { pasteHandlers[target]?.handle(text) }
    }

    /// Gives a mouse event to the handlers of the regions under it, innermost first, and to every
    /// handler that isn't tied to a region.
    package func dispatch(_ event: MouseEvent) {
        for region in event.regions {
            for path in mouseOrder.reversed() {
                guard let handler = mouseHandlers[path], handler.region == region else { continue }
                handler.handle(event)
            }
        }
        for path in mouseOrder where mouseHandlers[path]?.region == nil {
            mouseHandlers[path]?.handle(event)
        }
    }

    // MARK: Focus

    /// Moves focus to the next or previous focusable view, wrapping around.
    @discardableResult
    package func moveFocus(by offset: Int) -> Bool {
        guard !focusables.isEmpty else { return false }
        let current = focusedPath.flatMap { focusables.firstIndex(of: $0) }
        let next: Int
        if let current {
            next = (current + offset % focusables.count + focusables.count) % focusables.count
        } else {
            next = offset >= 0 ? 0 : focusables.count - 1
        }
        setFocus(focusables[next])
        return true
    }

    private func setFocus(_ path: ViewPath?) {
        guard path != focusedPath else { return }
        focusedPath = path
        for (path, registration) in focusBindings {
            registration.sync(path == focusedPath)
        }
        invalidate()
    }

    /// Applies focus the program asked for through bindings, keeps focus on a view that's still
    /// there, and gives it to the first focusable view when nothing has it.
    private func resolveFocus() {
        let previous = focusedPath
        let requested = focusBindings.filter { $0.value.isRequested() }
        requested.values.forEach { $0.clearRequest() }
        if !requested.isEmpty {
            if let path = focusables.first(where: { requested[$0]?.wantsFocus() == true }) {
                focusedPath = path
            } else if let focusedPath, requested[focusedPath] != nil {
                // The binding focusing this view was cleared.
                self.focusedPath = nil
            }
        }
        if let focusedPath, !focusables.contains(focusedPath) { self.focusedPath = nil }
        if focusedPath == nil { focusedPath = focusables.first }
        for (path, registration) in focusBindings {
            registration.sync(path == focusedPath)
        }
        if focusedPath != previous { invalidate() }
    }

    // MARK: Lifecycle

    struct Lifecycle {
        var onAppear: (() -> Void)?
        var onDisappear: (() -> Void)?
        var task: (id: AnyHashable, action: @MainActor () async -> Void)?
    }

    private struct RunningTask {
        let id: AnyHashable
        let task: Task<Void, Never>
    }

    private struct ObservedValue {
        var value: AnyHashable
        var action: (AnyHashable, AnyHashable) -> Void
    }

    func addLifecycle(_ change: (inout Lifecycle) -> Void) {
        change(&lifecycle[context.path, default: Lifecycle()])
    }

    /// Calls `action` after a frame in which `value` differs from the frame before.
    func addObserver(_ value: AnyHashable, initial: Bool, action: @escaping (AnyHashable, AnyHashable) -> Void) {
        pendingObservations[context.path] = (value, initial, action)
    }

    private var pendingObservations: [ViewPath: (AnyHashable, Bool, (AnyHashable, AnyHashable) -> Void)] = [:]

    private func updateLifecycle() {
        let present = Set(lifecycle.keys)
        // Views that left: their tasks stop and they hear that they disappeared.
        for path in appeared.subtracting(present) {
            running.removeValue(forKey: path)?.task.cancel()
            previousLifecycle[path]?.onDisappear?()
        }
        for path in Set(running.keys).subtracting(present) {
            running.removeValue(forKey: path)?.task.cancel()
        }
        // Views that arrived appear; tasks start, or restart when their id changes.
        var actions: [() -> Void] = []
        for (path, entry) in lifecycle {
            if !appeared.contains(path), let onAppear = entry.onAppear { actions.append(onAppear) }
            if let task = entry.task {
                if running[path]?.id != task.id {
                    running[path]?.task.cancel()
                    let action = task.action
                    running[path] = RunningTask(id: task.id, task: Task { @MainActor in await action() })
                }
            } else {
                running.removeValue(forKey: path)?.task.cancel()
            }
        }
        appeared = present
        previousLifecycle = lifecycle

        var observed: [ViewPath: ObservedValue] = [:]
        for (path, (value, initial, action)) in pendingObservations {
            if let old = observedValues[path] {
                if old.value != value { actions.append { action(old.value, value) } }
            } else if initial {
                actions.append { action(value, value) }
            }
            observed[path] = ObservedValue(value: value, action: action)
        }
        observedValues = observed
        pendingObservations = [:]
        actions.forEach { $0() }
    }

    private var previousLifecycle: [ViewPath: Lifecycle] = [:]
}

/// The region a scoped mouse handler tags its view with.
struct HandlerRegion: Hashable, Sendable {
    let number: Int
}

/// A property of a view that the graph connects before building its body.
@MainActor
protocol GraphProperty {
    func install(in graph: ViewGraph, at path: ViewPath, index: Int)
}

