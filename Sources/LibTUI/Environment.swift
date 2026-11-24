public import Observation

/// A key for a value in ``EnvironmentValues``, like SwiftUI's `EnvironmentKey`:
///
///     private struct AccentKey: EnvironmentKey {
///         static let defaultValue: Color = .ansi256(204)
///     }
///
///     extension EnvironmentValues {
///         var accent: Color {
///             get { self[AccentKey.self] }
///             set { self[AccentKey.self] = newValue }
///         }
///     }
public protocol EnvironmentKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

/// Values a view passes down to everything inside it, like SwiftUI's environment. Read one with
/// ``Environment``, and set one for a view and its contents with ``View/environment(_:_:)``.
@MainActor
public struct EnvironmentValues {
    private var values: [ObjectIdentifier: Any] = [:]
    private var objects: [ObjectIdentifier: AnyObject] = [:]

    public init() {}

    public subscript<Key: EnvironmentKey>(key: Key.Type) -> Key.Value {
        get { values[ObjectIdentifier(key)] as? Key.Value ?? Key.defaultValue }
        set { values[ObjectIdentifier(key)] = newValue }
    }

    /// The observable object of a type, set with ``View/environment(_:)``.
    func object<T: AnyObject>(_ type: T.Type) -> T? {
        objects[ObjectIdentifier(type)] as? T
    }

    mutating func setObject<T: AnyObject>(_ object: T?) {
        objects[ObjectIdentifier(T.self)] = object
    }
}

/// Reads a value from the environment, like SwiftUI's `@Environment`:
///
///     @Environment(\.quit) private var quit
///     @Environment(Library.self) private var library
@MainActor
@propertyWrapper
public struct Environment<Value>: GraphProperty {
    private enum Source {
        case keyPath(KeyPath<EnvironmentValues, Value>)
        case object(() -> Value?)
    }

    private let source: Source
    private let location = EnvironmentLocation<Value>()

    public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {
        source = .keyPath(keyPath)
    }

    /// Reads the observable object of a type set with ``View/environment(_:)``. Reading it before one
    /// is set is a programming error.
    public init(_ type: Value.Type) where Value: AnyObject & Observable {
        source = .object { ViewGraph.current?.context.environment.object(type) }
    }

    /// Reads the observable object of a type, or nil when none is set.
    public init<T: AnyObject & Observable>(_ type: T.Type) where Value == T? {
        source = .object { ViewGraph.current?.context.environment.object(type) }
    }

    public var wrappedValue: Value {
        if let value = location.value { return value }
        switch source {
        case .keyPath(let keyPath):
            return (ViewGraph.current?.context.environment ?? EnvironmentValues())[keyPath: keyPath]
        case .object(let read):
            guard let value = read() else {
                fatalError("No \(Value.self) in the environment; set one with .environment(_:)")
            }
            return value
        }
    }

    func install(in graph: ViewGraph, at path: ViewPath, index: Int) {
        switch source {
        case .keyPath(let keyPath):
            location.value = graph.context.environment[keyPath: keyPath]
        case .object(let read):
            location.value = read()
        }
    }
}

@MainActor
final class EnvironmentLocation<Value> {
    var value: Value?
}

extension View {
    /// Sets an environment value for this view and everything inside it.
    public func environment<Value>(_ keyPath: WritableKeyPath<EnvironmentValues, Value>, _ value: Value) -> some View {
        EnvironmentView(content: self) { $0[keyPath: keyPath] = value }
    }

    /// Makes an observable object available to this view and everything inside it, read with
    /// `@Environment(MyModel.self)`.
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some View {
        EnvironmentView(content: self) { $0.setObject(object) }
    }

    /// Changes environment values for this view and everything inside it.
    public func transformEnvironment<Value>(
        _ keyPath: WritableKeyPath<EnvironmentValues, Value>,
        transform: @escaping (inout Value) -> Void
    ) -> some View {
        EnvironmentView(content: self) { transform(&$0[keyPath: keyPath]) }
    }
}

struct EnvironmentView<Content: View>: View, ViewList {
    typealias Body = Never
    let content: Content
    let change: (inout EnvironmentValues) -> Void

    func makeNodes() -> [any LayoutNode] {
        ViewGraph.building.withEnvironment(change) { LibTUI.makeNodes(content) }
    }
}
