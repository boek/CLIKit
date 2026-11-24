/// A value a view owns that persists across frames, like SwiftUI's `@State`.
///
///     struct CounterView: View {
///         @State private var count = 0
///
///         var body: some View {
///             Text("Count: \(count)")
///                 .onKeyPress(.up) { count += 1 }
///         }
///     }
///
/// The value belongs to the view's place in the tree: it lasts while the view stays there and
/// resets when the view leaves, such as when an `if` stops showing it. Changing it draws a new frame.
/// Pass it to child views as a ``Binding`` with `$count`.
///
/// Declare state `private` and read or change it only from the view's body, its handlers, and its
/// tasks. Before the view is in the tree, as in its initializer, reads give the initial value.
@MainActor
@propertyWrapper
public struct State<Value>: GraphProperty {
    private let initialValue: Value
    private let location = StateLocation<Value>()

    public init(wrappedValue: Value) {
        initialValue = wrappedValue
    }

    public init(initialValue: Value) {
        self.initialValue = initialValue
    }

    public var wrappedValue: Value {
        get { location.box?.value ?? initialValue }
        nonmutating set {
            if let box = location.box {
                box.value = newValue
            } else {
                // Not in the tree yet; keep the value for the frame it's installed in.
                location.pending = newValue
            }
        }
    }

    /// A binding to the value, for a child view to read and change it.
    public var projectedValue: Binding<Value> {
        let location = location
        let initialValue = initialValue
        return Binding(
            get: { location.box?.value ?? location.pending ?? initialValue },
            set: { newValue in
                if let box = location.box { box.value = newValue } else { location.pending = newValue }
            }
        )
    }

    func install(in graph: ViewGraph, at path: ViewPath, index: Int) {
        let initial = location.pending ?? initialValue
        location.box = graph.storage(at: path, index: index) { StateBox(initial, graph: graph) }
        location.pending = nil
    }
}

extension State where Value: ExpressibleByNilLiteral {
    public init() {
        self.init(wrappedValue: nil)
    }
}

/// Where a `State` keeps its value once installed. The view value is copied around while the graph
/// builds it, but every copy shares this reference.
@MainActor
final class StateLocation<Value> {
    var box: StateBox<Value>?
    var pending: Value?
}

/// The value itself, kept by the graph across frames.
@MainActor
final class StateBox<Value> {
    var value: Value {
        didSet { graph?.invalidate() }
    }
    private weak var graph: ViewGraph?

    init(_ value: Value, graph: ViewGraph) {
        self.value = value
        self.graph = graph
    }
}

/// Read and write access to a value owned elsewhere, like SwiftUI's `@Binding`:
///
///     struct Stepper: View {
///         @Binding var value: Int
///         var body: some View {
///             Text("\(value)").onKeyPress(.up) { value += 1 }
///         }
///     }
///
///     Stepper(value: $count)
@MainActor
@propertyWrapper
@dynamicMemberLookup
public struct Binding<Value> {
    private let get: () -> Value
    private let set: (Value) -> Void

    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        self.get = get
        self.set = set
    }

    public init(projectedValue: Binding<Value>) {
        self = projectedValue
    }

    /// A binding that always reads `value` and ignores changes, for previews and tests.
    public static func constant(_ value: Value) -> Binding {
        Binding(get: { value }, set: { _ in })
    }

    public var wrappedValue: Value {
        get { get() }
        nonmutating set { set(newValue) }
    }

    public var projectedValue: Binding<Value> { self }

    /// A binding to part of the value: `$settings.name`.
    public subscript<Member>(dynamicMember keyPath: WritableKeyPath<Value, Member>) -> Binding<Member> {
        Binding<Member>(
            get: { self.wrappedValue[keyPath: keyPath] },
            set: { newValue in self.wrappedValue[keyPath: keyPath] = newValue }
        )
    }
}

/// Tracks which view has focus, like SwiftUI's `@FocusState`. Pair it with ``View/focused(_:)``
/// for one view, or ``View/focused(_:equals:)`` to tell several apart:
///
///     enum Field { case name, email }
///     @FocusState private var field: Field?
///
///     TextField("Name", text: $name).focused($field, equals: .name)
///     TextField("Email", text: $email).focused($field, equals: .email)
///         .onKeyPress(.enter) { field = .name }
///
/// It reads the view that has focus, and setting it moves focus there.
@MainActor
@propertyWrapper
public struct FocusState<Value: Hashable>: GraphProperty {
    private let defaultValue: Value
    private let location = StateLocation<Value>()
    /// Set when the program changes the value, so the graph moves focus to match.
    private let request = FocusRequest()

    public init() where Value == Bool {
        defaultValue = false
    }

    public init<T: Hashable>() where Value == T? {
        defaultValue = nil
    }

    public var wrappedValue: Value {
        get { location.box?.value ?? defaultValue }
        nonmutating set {
            request.isPending = true
            if let box = location.box { box.value = newValue } else { location.pending = newValue }
        }
    }

    public var projectedValue: Binding {
        Binding(location: location, request: request, defaultValue: defaultValue)
    }

    /// Ties a ``FocusState`` to the views it focuses. Pass it with `$name` to ``View/focused(_:)``.
    @MainActor
    public struct Binding {
        let location: StateLocation<Value>
        let request: FocusRequest
        let defaultValue: Value

        var value: Value { location.box?.value ?? defaultValue }

        /// Sets the value as the graph syncs it to focus, which doesn't count as a request.
        func sync(_ value: Value) {
            guard let box = location.box, box.value != value else { return }
            box.value = value
        }
    }

    func install(in graph: ViewGraph, at path: ViewPath, index: Int) {
        let initial = location.pending ?? defaultValue
        location.box = graph.storage(at: path, index: index) { StateBox(initial, graph: graph) }
        location.pending = nil
        // The request outlives the view value: keep it with the storage.
        let shared = graph.storage(at: path, index: -1 - index) { request }
        if shared !== request {
            if request.isPendingValue { shared.isPending = true }
            request.shared = shared
        }
    }
}

/// Whether the program asked for focus through a ``FocusState`` since the graph last applied it.
@MainActor
final class FocusRequest {
    var isPendingValue = false
    weak var shared: FocusRequest?

    var isPending: Bool {
        get { shared?.isPending ?? isPendingValue }
        set {
            if let shared { shared.isPending = newValue } else { isPendingValue = newValue }
        }
    }
}
