public import LibStyle
import LibTerminal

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
        let blocks = zip(children, sizes).map { child, childSize in child.render(childSize) }
        switch axis {
        case .vertical:
            var lines: [String] = []
            for (index, block) in blocks.enumerated() {
                if index > 0 { lines += blank(CellSize(width: size.width, height: spacing)) }
                lines += fit(block, in: CellSize(width: size.width, height: block.count), alignment: Alignment(horizontal: alignment.horizontal, vertical: .top))
            }
            return fit(lines, in: size)
        case .horizontal:
            let gap = String(repeating: " ", count: spacing)
            let placed = zip(blocks, sizes).map { block, childSize in
                fit(block, in: CellSize(width: childSize.width, height: size.height), alignment: Alignment(horizontal: .leading, vertical: alignment.vertical))
            }
            let rows = (0..<max(0, size.height)).map { row in placed.map { $0[row] }.joined(separator: gap) }
            return fit(rows, in: size)
        }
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
        if space >= idealTotal {
            var extra = space - idealTotal
            let growable = children.indices.filter { largest(children[$0], across: across) > length(ideals[$0]) }
            let order = growable.sorted { flexibility(of: children[$0], across: across) < flexibility(of: children[$1], across: across) }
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
            let order = children.indices.filter { !isSpacer(children[$0]) }
                .sorted { flexibility(of: children[$0], across: across) < flexibility(of: children[$1], across: across) }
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

    private func largest(_ child: any LayoutNode, across: Int?) -> Int {
        length(child.size(for: offer(along: Proposal.unbounded, across: across, to: child)))
    }

    /// How much a child's length can vary: rigid views go first, spacers last.
    private func flexibility(of child: any LayoutNode, across: Int?) -> Int {
        let smallest = length(child.size(for: offer(along: 0, across: across, to: child)))
        return largest(child, across: across) - smallest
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
