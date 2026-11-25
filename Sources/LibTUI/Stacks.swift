public import LibStyle
internal import LibTerminal

/// Arranges views top to bottom.
///
/// Offered a height, the stack shares it out like SwiftUI: the least flexible children are sized
/// first, and whatever's left goes to the most flexible, such as ``Spacer`` or a view with
/// `.frame(maxHeight: .max)`. Children narrower than the stack are placed by `alignment`.
public struct VStack<Content: View>: View {
    public typealias Body = Never
    let alignment: HorizontalAlignment
    let spacing: Int
    let content: Content

    public init(alignment: HorizontalAlignment = .center, spacing: Int = 0, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }
}

extension VStack: PrimitiveView {
    func makeNode() -> any LayoutNode {
        StackNode(axis: .vertical, alignment: alignment.position, spacing: spacing, children: makeNodes(content))
    }
}

/// Arranges views left to right, sharing out width the way ``VStack`` shares out height.
public struct HStack<Content: View>: View {
    public typealias Body = Never
    let alignment: VerticalAlignment
    let spacing: Int
    let content: Content

    public init(alignment: VerticalAlignment = .center, spacing: Int = 0, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }
}

extension HStack: PrimitiveView {
    func makeNode() -> any LayoutNode {
        StackNode(axis: .horizontal, alignment: alignment.position, spacing: spacing, children: makeNodes(content))
    }
}

/// Where a child sits across a stack's axis.
enum Position {
    case start, center, end
}

extension HorizontalAlignment {
    var position: Position {
        switch self {
        case .leading: .start
        case .center: .center
        case .trailing: .end
        }
    }
}

extension VerticalAlignment {
    var position: Position {
        switch self {
        case .top: .start
        case .center: .center
        case .bottom: .end
        }
    }
}

struct StackNode: LayoutNode {
    enum Axis { case horizontal, vertical }

    let axis: Axis
    let alignment: Position
    let spacing: Int
    let children: [any LayoutNode]

    init(axis: Axis, alignment: Position, spacing: Int, children: [any LayoutNode]) {
        self.axis = axis
        self.alignment = alignment
        self.spacing = spacing
        self.children = children
    }

    func size(for proposal: Proposal) -> CellSize {
        let sizes = childSizes(for: proposal)
        let along = sizes.map(length).reduce(0, +) + gaps
        let across = sizes.map(breadth).max() ?? 0
        return axis == .vertical ? CellSize(width: across, height: along) : CellSize(width: along, height: across)
    }

    func render(_ size: CellSize) -> [String] {
        let sizes = childSizes(for: Proposal(width: size.width, height: size.height))
        // Each child draws exactly its size, so lines are placed without measuring them.
        let blocks = zip(children, sizes).map { child, childSize in child.render(childSize) }
        switch axis {
        case .vertical:
            let width = max(0, size.width)
            var lines: [String] = []
            for (index, (block, childSize)) in zip(blocks, sizes).enumerated() {
                if index > 0 { lines += blank(CellSize(width: width, height: spacing)) }
                lines += fit(block, width: childSize.width, in: CellSize(width: width, height: block.count),
                             alignment: Alignment(horizontal: alignment.horizontal, vertical: .top))
            }
            return fit(lines, width: width, in: size)
        case .horizontal:
            let gap = String(repeating: " ", count: spacing)
            let placed = zip(blocks, sizes).map { block, childSize in
                fit(block, width: childSize.width, in: CellSize(width: childSize.width, height: size.height),
                    alignment: Alignment(horizontal: .leading, vertical: alignment.vertical))
            }
            let rows = (0..<max(0, size.height)).map { row in placed.map { $0[row] }.joined(separator: gap) }
            let width = sizes.map { max(0, $0.width) }.reduce(0, +) + gaps
            return fit(rows, width: width, in: size)
        }
    }

    func regions(_ size: CellSize) -> [Region] {
        let sizes = childSizes(for: Proposal(width: size.width, height: size.height))
        var regions: [Region] = []
        var along = 0
        for (child, childSize) in zip(children, sizes) {
            let placed: (x: Int, y: Int)
            switch axis {
            case .vertical:
                let x = origin(of: childSize, in: CellSize(width: size.width, height: childSize.height),
                               alignment: Alignment(horizontal: alignment.horizontal, vertical: .top)).x
                placed = (x, along)
            case .horizontal:
                let y = origin(of: childSize, in: CellSize(width: childSize.width, height: size.height),
                               alignment: Alignment(horizontal: .leading, vertical: alignment.vertical)).y
                placed = (along, y)
            }
            regions += child.regions(childSize).placed(at: placed, within: size)
            along += length(childSize) + spacing
        }
        return regions
    }

    // MARK: Sharing out space

    private var gaps: Int { spacing * max(0, children.count - 1) }

    /// Each child's size. With room for every child's ideal size, children get their ideal and the
    /// ones that can grow (spacers, flexible frames) share the extra, least flexible first. Without
    /// enough room, the least flexible children are sized first, each offered an equal share of
    /// what's left.
    private func childSizes(for proposal: Proposal) -> [CellSize] {
        let available = axis == .vertical ? proposal.height : proposal.width
        let across = axis == .vertical ? proposal.width : proposal.height
        let ideals = children.map { $0.size(for: offer(along: nil, across: across, to: $0)) }
        guard let available else { return ideals }

        let space = max(0, available - gaps)
        let idealTotal = ideals.map(length).reduce(0, +)
        var sizes = ideals
        // How much each child can vary, measured once rather than in every comparison of a sort.
        let largest = children.map { largest($0, across: across) }
        func flexibility(_ index: Int) -> Int {
            largest[index] - length(children[index].size(for: offer(along: 0, across: across, to: children[index])))
        }
        if space >= idealTotal {
            var extra = space - idealTotal
            let growable = children.indices.filter { largest[$0] > length(ideals[$0]) }
            let flexibilities = Dictionary(uniqueKeysWithValues: growable.map { ($0, flexibility($0)) })
            let order = growable.sorted { flexibilities[$0]! < flexibilities[$1]! }
            for (position, index) in order.enumerated() {
                let share = extra / (order.count - position)
                let size = children[index].size(for: offer(along: length(ideals[index]) + share, across: across, to: children[index]))
                extra = max(0, extra - max(0, length(size) - length(ideals[index])))
                sizes[index] = size
            }
        } else {
            // Short of room, spacers keep only their minimum length; everything else shares the rest.
            let spacers = children.indices.filter { isSpacer(children[$0]) }
            var remaining = max(0, space - spacers.map { length(ideals[$0]) }.reduce(0, +))
            let sized = children.indices.filter { !isSpacer(children[$0]) }
            let flexibilities = Dictionary(uniqueKeysWithValues: sized.map { ($0, flexibility($0)) })
            let order = sized.sorted { flexibilities[$0]! < flexibilities[$1]! }
            for (position, index) in order.enumerated() {
                let share = remaining / (order.count - position)
                let size = children[index].size(for: offer(along: share, across: across, to: children[index]))
                sizes[index] = size
                remaining = max(0, remaining - length(size))
            }
        }
        return sizes
    }

    private func isSpacer(_ child: any LayoutNode) -> Bool {
        ((child as? CachedNode)?.node ?? child) is SpacerNode
    }

    /// A child's length when offered as much as it likes. Rigid views, whose length varies least,
    /// are sized first, and spacers last.
    private func largest(_ child: any LayoutNode, across: Int?) -> Int {
        length(child.size(for: offer(along: Proposal.unbounded, across: across, to: child)))
    }

    /// A proposal for a child. Spacers grow only along the stack, never less than their minimum
    /// length, and take no breadth.
    private func offer(along: Int?, across: Int?, to child: any LayoutNode) -> Proposal {
        if let spacer = ((child as? CachedNode)?.node ?? child) as? SpacerNode {
            let length = max(along ?? 0, spacer.minLength)
            return axis == .vertical ? Proposal(width: 0, height: length) : Proposal(width: length, height: 0)
        }
        return axis == .vertical ? Proposal(width: across, height: along) : Proposal(width: along, height: across)
    }

    private func length(_ size: CellSize) -> Int { axis == .vertical ? size.height : size.width }
    private func breadth(_ size: CellSize) -> Int { axis == .vertical ? size.width : size.height }
}

private extension Position {
    var horizontal: HorizontalAlignment {
        switch self {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    var vertical: VerticalAlignment {
        switch self {
        case .start: .top
        case .center: .center
        case .end: .bottom
        }
    }
}

/// Layers views on top of each other, back to front: each later view is drawn over the earlier
/// ones, covering every cell inside its frame, spaces included.
///
///     ZStack(alignment: .bottomTrailing) {
///         library
///         Text(" Saved ").reverse()
///     }
///
/// The stack is as large as its largest child, and each child is placed in it by `alignment`.
/// Mouse regions under a later view don't receive the pointer, so a click on a popup never reaches
/// the view beneath it.
public struct ZStack<Content: View>: View {
    public typealias Body = Never
    let alignment: Alignment
    let content: Content

    public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.content = content()
    }
}

extension ZStack: PrimitiveView {
    func makeNode() -> any LayoutNode {
        LayerNode(base: nil, layers: makeNodes(content), alignment: alignment)
    }
}

extension View {
    /// Draws `content` on top of this view, placed by `alignment`, without changing its layout:
    /// the result is the size of this view, and `content` is offered that size.
    ///
    ///     screen.overlay(alignment: .bottom) {
    ///         if isConsoleOpen {
    ///             ConsoleView().frame(height: 10).background(.black)
    ///         }
    ///     }
    ///
    /// The overlay covers every cell inside its frame, spaces included. When `content` is empty,
    /// the view draws exactly as it would without the overlay.
    public func overlay<Overlay: View>(alignment: Alignment = .center, @ViewBuilder content: () -> Overlay) -> some View {
        OverlayView(base: self, overlay: content(), alignment: alignment)
    }
}

struct OverlayView<Base: View, Overlay: View>: View, PrimitiveView {
    typealias Body = Never
    let base: Base
    let overlay: Overlay
    let alignment: Alignment

    func makeNode() -> any LayoutNode {
        let layers = makeNodes(overlay, at: .index(1))
        let layer: [any LayoutNode] = switch layers.count {
        case 0: []
        case 1: layers
        default: [StackNode(axis: .vertical, alignment: .center, spacing: 0, children: layers)]
        }
        return LayerNode(base: LibTUI.makeNode(base, at: .index(0)), layers: layer, alignment: alignment)
    }
}

/// Layers drawn back to front. With a base, the base alone decides the size and the layers are
/// offered it, as for an overlay; without one, the largest layer decides, as for a ZStack.
struct LayerNode: LayoutNode {
    let base: (any LayoutNode)?
    let layers: [any LayoutNode]
    let alignment: Alignment

    func size(for proposal: Proposal) -> CellSize {
        if let base { return base.size(for: proposal) }
        let sizes = layers.map { $0.size(for: proposal) }
        return CellSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    }

    func render(_ size: CellSize) -> [String] {
        var lines = base?.render(size) ?? blank(size)
        for (layer, frame) in placedLayers(in: size) {
            lines = composite(layer.render(CellSize(width: frame.width, height: frame.height)), layerWidth: frame.width,
                              over: lines, at: (frame.x, frame.y), width: size.width)
        }
        return lines
    }

    func regions(_ size: CellSize) -> [Region] {
        var regions = base?.regions(size) ?? []
        for (layer, frame) in placedLayers(in: size) {
            regions = regions.covered(by: frame)
                + layer.regions(CellSize(width: frame.width, height: frame.height)).placed(at: (frame.x, frame.y), within: size)
        }
        return regions
    }

    /// Each layer and the cells it covers: its size for the proposal of `size`, cut to `size`.
    private func placedLayers(in size: CellSize) -> [(any LayoutNode, CellRect)] {
        layers.map { layer in
            let chosen = layer.size(for: Proposal(width: size.width, height: size.height))
            let fitted = CellSize(width: min(chosen.width, size.width), height: min(chosen.height, size.height))
            return (layer, CellRect(fitted, at: origin(of: fitted, in: size, alignment: alignment)))
        }
    }
}
