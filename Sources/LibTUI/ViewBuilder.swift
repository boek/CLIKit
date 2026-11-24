/// Builds views from the statements in a closure, like SwiftUI's `ViewBuilder`: each expression is a
/// child, and `if`, `if`/`else`, `switch`, and `for` work as you'd expect.
@MainActor
@resultBuilder
public enum ViewBuilder {
    public static func buildBlock() -> EmptyView { EmptyView() }

    public static func buildBlock<Content: View>(_ content: Content) -> Content { content }

    public static func buildBlock<each Content: View>(_ content: repeat each Content) -> TupleView<repeat each Content> {
        TupleView(repeat each content)
    }

    public static func buildOptional<Content: View>(_ content: Content?) -> Content? { content }

    public static func buildEither<First: View, Second: View>(first: First) -> ConditionalContent<First, Second> {
        .first(first)
    }

    public static func buildEither<First: View, Second: View>(second: Second) -> ConditionalContent<First, Second> {
        .second(second)
    }

    public static func buildArray<Content: View>(_ content: [Content]) -> ViewArray<Content> {
        ViewArray(content)
    }

    public static func buildLimitedAvailability<Content: View>(_ content: Content) -> AnyView {
        AnyView(content)
    }
}

/// Several views in a row, from a ``ViewBuilder`` block. Inside a stack each is a separate child.
public struct TupleView<each Content: View>: View {
    public typealias Body = Never
    let content: (repeat each Content)

    public init(_ content: repeat each Content) {
        self.content = (repeat each content)
    }
}

extension TupleView: ViewList {
    func makeNodes() -> [any LayoutNode] {
        var nodes: [any LayoutNode] = []
        var index = 0
        for view in repeat each content {
            nodes += LibTUI.makeNodes(view, at: .index(index))
            index += 1
        }
        return nodes
    }
}

/// One of two views, from an `if`/`else` or `switch` in a ``ViewBuilder``.
public enum ConditionalContent<First: View, Second: View>: View {
    public typealias Body = Never
    case first(First)
    case second(Second)
}

extension ConditionalContent: ViewList {
    func makeNodes() -> [any LayoutNode] {
        switch self {
        case .first(let view): LibTUI.makeNodes(view, at: .index(0))
        case .second(let view): LibTUI.makeNodes(view, at: .index(1))
        }
    }
}

extension Optional: View where Wrapped: View {
    public typealias Body = Never
}

extension Optional: ViewList where Wrapped: View {
    func makeNodes() -> [any LayoutNode] {
        map { LibTUI.makeNodes($0) } ?? []
    }
}

/// The views from a `for` loop in a ``ViewBuilder``.
public struct ViewArray<Content: View>: View {
    public typealias Body = Never
    let content: [Content]

    init(_ content: [Content]) {
        self.content = content
    }
}

extension ViewArray: ViewList {
    func makeNodes() -> [any LayoutNode] {
        content.enumerated().flatMap { index, view in LibTUI.makeNodes(view, at: .index(index)) }
    }
}
