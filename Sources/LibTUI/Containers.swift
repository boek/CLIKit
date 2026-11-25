/// Makes a view for each element of a collection. Inside a stack, each is a separate child.
///
///     ForEach(albums) { album in Text(album.title) }
///     ForEach(0..<3) { index in Text("Row \(index)") }
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: View>: View {
    public typealias Body = Never
    let data: Data
    let id: KeyPath<Data.Element, ID>
    let content: (Data.Element) -> Content

    public init(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data
        self.id = id
        self.content = content
    }
}

extension ForEach where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.init(data, id: \.id, content: content)
    }
}

extension ForEach where Data == Range<Int>, ID == Int {
    public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
        self.init(data, id: \.self, content: content)
    }
}

extension ForEach: ViewList {
    func makeNodes() -> [any LayoutNode] {
        data.flatMap { element in LibTUI.makeNodes(content(element), at: .id(AnyHashable(element[keyPath: id]))) }
    }
}

/// Groups views without adding layout, so a modifier or condition can apply to several at once.
public struct Group<Content: View>: View {
    public typealias Body = Never
    let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
}

extension Group: ViewList {
    func makeNodes() -> [any LayoutNode] { LibTUI.makeNodes(content) }
}

/// A view of any type, for returning different kinds of view from one place.
public struct AnyView: View {
    public typealias Body = Never
    private let nodes: () -> [any LayoutNode]

    public init(_ view: some View) {
        nodes = { LibTUI.makeNodes(view) }
    }
}

extension AnyView: ViewList {
    func makeNodes() -> [any LayoutNode] { nodes() }
}

/// A view built from the size it's offered, for content that depends on the space available:
///
///     GeometryReader { size in
///         Text(size.width < 60 ? "▌" : "▌ Now playing").frame(height: size.height, alignment: .top)
///     }
///
/// It takes all the space it's offered. Where none is offered, it takes its content's own size.
public struct GeometryReader<Content: View>: View {
    public typealias Body = Never
    let content: (CellSize) -> Content

    public init(@ViewBuilder content: @escaping (CellSize) -> Content) {
        self.content = content
    }
}

extension GeometryReader: PrimitiveView {
    func makeNode() -> any LayoutNode {
        let graph = ViewGraph.building
        let context = graph.context
        return GeometryNode(builder: ReaderBuilder { size in graph.restoring(context) { LibTUI.makeNode(content(size)) } })
    }
}

/// Builds a reader's content for what it's offered, once for each offer. Building registers the
/// content's handlers, so drawing builds again unless the last build was for the offer drawn: the
/// handlers in effect are the ones of the content on screen.
@MainActor
final class ReaderBuilder<Offer: Hashable> {
    private let build: (Offer) -> any LayoutNode
    private var nodes: [Offer: any LayoutNode] = [:]
    private var lastBuilt: Offer?

    init(_ build: @escaping (Offer) -> any LayoutNode) {
        self.build = build
    }

    /// The content for `offer`, built if it hasn't been.
    func node(for offer: Offer) -> any LayoutNode {
        if let node = nodes[offer] { return node }
        return rebuild(for: offer)
    }

    /// The content for `offer`, as drawn: built again unless it was built last.
    func drawnNode(for offer: Offer) -> any LayoutNode {
        if lastBuilt == offer, let node = nodes[offer] { return node }
        return rebuild(for: offer)
    }

    private func rebuild(for offer: Offer) -> any LayoutNode {
        let node = build(offer)
        nodes[offer] = node
        lastBuilt = offer
        return node
    }
}

struct GeometryNode: LayoutNode {
    let builder: ReaderBuilder<CellSize>

    func size(for proposal: Proposal) -> CellSize {
        guard let width = proposal.width, let height = proposal.height else {
            let probe = builder.node(for: CellSize(width: proposal.width ?? 0, height: proposal.height ?? 0)).size(for: proposal)
            return CellSize(width: proposal.width ?? probe.width, height: proposal.height ?? probe.height)
        }
        return CellSize(width: width, height: height)
    }

    func render(_ size: CellSize) -> [String] {
        fit(builder.drawnNode(for: size).render(size), width: size.width, in: size)
    }

    func regions(_ size: CellSize) -> [Region] {
        builder.node(for: size).regions(size).placed(at: (0, 0), within: size)
    }
}

/// A view built from the width it's offered, for content that adapts to the room it has, such as a
/// line of help that drops entries or a text field that scrolls:
///
///     WidthReader { width in
///         Text(width.map { $0 < 40 } ?? false ? "q quit" : "q quit   ? more keys")
///     }
///
/// Unlike ``GeometryReader``, it takes only the size its content needs, so it sits in a stack
/// beside other views. The width is nil when the view is asked for its ideal size.
public struct WidthReader<Content: View>: View {
    public typealias Body = Never
    let content: (Int?) -> Content

    public init(@ViewBuilder content: @escaping (Int?) -> Content) {
        self.content = content
    }
}

extension WidthReader: PrimitiveView {
    func makeNode() -> any LayoutNode {
        let graph = ViewGraph.building
        let context = graph.context
        return WidthNode(builder: ReaderBuilder { width in graph.restoring(context) { LibTUI.makeNode(content(width)) } })
    }
}

final class WidthNode: LayoutNode {
    let builder: ReaderBuilder<Int?>
    /// The width offered when the content chose each size, so it's drawn as it was measured: content
    /// built for the width it settled on could differ from content built for the width offered.
    private var offers: [CellSize: Int?] = [:]

    init(builder: ReaderBuilder<Int?>) {
        self.builder = builder
    }

    func size(for proposal: Proposal) -> CellSize {
        let size = builder.node(for: proposal.width).size(for: proposal)
        offers[size] = .some(proposal.width)
        return size
    }

    func render(_ size: CellSize) -> [String] {
        let width = offers[size] ?? size.width
        return fit(builder.drawnNode(for: width).render(size), width: size.width, in: size)
    }

    func regions(_ size: CellSize) -> [Region] {
        builder.node(for: offers[size] ?? size.width).regions(size).placed(at: (0, 0), within: size)
    }
}
