import LibStyle
import LibTerminal

/// A size offered to a view. A nil dimension asks for the view's ideal size along it.
struct Proposal: Hashable {
    var width: Int?
    var height: Int?

    /// Stands in for "as much as you like" when probing how flexible a view is.
    static let unbounded = 1 << 20
}

/// The laid-out form of a view: it chooses a size for a proposal and draws itself at a size.
protocol LayoutNode {
    func size(for proposal: Proposal) -> CellSize
    /// Exactly `size.height` lines, each exactly `size.width` columns.
    func render(_ size: CellSize) -> [String]
}

/// Built-in views that lay themselves out.
protocol PrimitiveView: View {
    func makeNode() -> any LayoutNode
}

/// Views that contribute any number of children to a stack, such as a builder block or `ForEach`.
protocol ViewList {
    func makeNodes() -> [any LayoutNode]
}

/// The nodes a view contributes to a container: none, one, or several.
func makeNodes<V: View>(_ view: V) -> [any LayoutNode] {
    if let list = view as? any ViewList { return list.makeNodes() }
    if let primitive = view as? any PrimitiveView { return [CachedNode(primitive.makeNode())] }
    return makeNodes(view.body)
}

/// A view as a single node; several views stack vertically, as at the top of a SwiftUI window.
func makeNode<V: View>(_ view: V) -> any LayoutNode {
    let nodes = makeNodes(view)
    switch nodes.count {
    case 0: return EmptyNode()
    case 1: return nodes[0]
    default: return CachedNode(StackNode(axis: .vertical, alignment: .center, spacing: 0, children: nodes))
    }
}

/// Remembers sizes for proposals, since stacks ask children several times while sharing out space.
final class CachedNode: LayoutNode {
    let node: any LayoutNode
    private var sizes: [Proposal: CellSize] = [:]

    init(_ node: any LayoutNode) {
        self.node = node
    }

    func size(for proposal: Proposal) -> CellSize {
        if let size = sizes[proposal] { return size }
        let size = node.size(for: proposal)
        sizes[proposal] = size
        return size
    }

    func render(_ size: CellSize) -> [String] {
        node.render(size)
    }
}

struct EmptyNode: LayoutNode {
    func size(for proposal: Proposal) -> CellSize { .zero }
    func render(_ size: CellSize) -> [String] { blank(size) }
}

// MARK: Drawing helpers

func blank(_ size: CellSize) -> [String] {
    Array(repeating: String(repeating: " ", count: max(0, size.width)), count: max(0, size.height))
}

/// Clips or pads lines to exactly fill `size`, placing them by `alignment`.
func fit(_ lines: [String], in size: CellSize, alignment: Alignment = .topLeading) -> [String] {
    let width = max(0, size.width)
    let height = max(0, size.height)
    var lines = lines.map { line in
        let clipped = ANSI.displayWidth(line) > width ? ANSI.truncate(line, toWidth: width) : line
        return TextBlock.pad(clipped, toWidth: width, alignment: alignment.horizontal)
    }
    if lines.count > height {
        lines = Array(lines.prefix(height))
    } else if lines.count < height {
        let extra = height - lines.count
        let above = switch alignment.vertical {
        case .top: 0
        case .center: extra / 2
        case .bottom: extra
        }
        let empty = String(repeating: " ", count: width)
        lines = Array(repeating: empty, count: above) + lines + Array(repeating: empty, count: extra - above)
    }
    return lines
}
