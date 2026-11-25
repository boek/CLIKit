import LibStyle
public import LibTerminal

/// A size offered to a view. A nil dimension asks for the view's ideal size along it.
struct Proposal: Hashable {
    var width: Int?
    var height: Int?

    /// Stands in for "as much as you like" when probing how flexible a view is.
    static let unbounded = 1 << 20
}

/// The laid-out form of a view: it chooses a size for a proposal and draws itself at a size.
@MainActor
protocol LayoutNode {
    func size(for proposal: Proposal) -> CellSize
    /// Exactly `size.height` lines, each exactly `size.width` columns.
    func render(_ size: CellSize) -> [String]
    /// The mouse regions drawn at `size`, relative to the node's top-left corner and within its
    /// bounds, innermost first. Views that draw no tagged content have none; containers place
    /// their children's.
    func regions(_ size: CellSize) -> [Region]
}

extension LayoutNode {
    func regions(_ size: CellSize) -> [Region] { [] }
}

/// Built-in views that lay themselves out.
@MainActor
protocol PrimitiveView: View {
    func makeNode() -> any LayoutNode
}

/// Views that contribute any number of children to a stack, such as a builder block or `ForEach`.
@MainActor
protocol ViewList {
    func makeNodes() -> [any LayoutNode]
}

/// The nodes a view contributes to a container: none, one, or several. Each view adds its type to
/// the path, so a view of a different type in the same place is a different view; views with a
/// body have their dynamic properties, such as `@State`, connected first.
@MainActor
func makeNodes<V: View>(_ view: V) -> [any LayoutNode] {
    let graph = ViewGraph.building
    return graph.child(.type(ObjectIdentifier(V.self))) {
        if let list = view as? any ViewList { return list.makeNodes() }
        if let primitive = view as? any PrimitiveView { return [CachedNode(primitive.makeNode())] }
        graph.install(view)
        return makeNodes(view.body)
    }
}

/// Builds a view at a position among its siblings.
@MainActor
func makeNodes<V: View>(_ view: V, at component: ViewPath.Component) -> [any LayoutNode] {
    ViewGraph.building.child(component) { makeNodes(view) }
}

/// A view as a single node; several views stack vertically, as at the top of a SwiftUI window.
@MainActor
func makeNode<V: View>(_ view: V, at component: ViewPath.Component) -> any LayoutNode {
    ViewGraph.building.child(component) { makeNode(view) }
}

/// A view as a single node; several views stack vertically, as at the top of a SwiftUI window.
@MainActor
func makeNode<V: View>(_ view: V) -> any LayoutNode {
    let nodes = makeNodes(view)
    switch nodes.count {
    case 0: return EmptyNode()
    case 1: return nodes[0]
    default: return CachedNode(StackNode(axis: .vertical, alignment: .center, spacing: 0, children: nodes))
    }
}

/// Remembers sizes for proposals, since stacks ask children several times while sharing out space.
@MainActor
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

    func regions(_ size: CellSize) -> [Region] {
        node.regions(size)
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
    let lines = lines.map { line in
        var line = line
        var lineWidth = ANSI.displayWidth(line)
        if lineWidth > width {
            line = ANSI.truncate(line, toWidth: width)
            // Usually exactly `width`, but less when a wide character was cut.
            lineWidth = ANSI.displayWidth(line)
        }
        return padded(line, by: width - lineWidth, alignment: alignment.horizontal)
    }
    return fitHeight(lines, width: width, height: size.height, alignment: alignment.vertical)
}

/// Like ``fit(_:in:alignment:)``, for lines known to be `lineWidth` columns wide, such as a node's
/// rendering at a size: they're padded without measuring each one.
func fit(_ lines: [String], width lineWidth: Int, in size: CellSize, alignment: Alignment = .topLeading) -> [String] {
    let width = max(0, size.width)
    guard lineWidth <= width else { return fit(lines, in: size, alignment: alignment) }
    var lines = lines
    let extra = width - lineWidth
    if extra > 0 {
        let (before, after) = split(extra, alignment: alignment.horizontal)
        let leading = String(repeating: " ", count: before)
        let trailing = String(repeating: " ", count: after)
        lines = lines.map { leading + $0 + trailing }
    }
    return fitHeight(lines, width: width, height: size.height, alignment: alignment.vertical)
}

/// The line with `extra` columns of spaces added, placed by `alignment`.
private func padded(_ line: String, by extra: Int, alignment: HorizontalAlignment) -> String {
    guard extra > 0 else { return line }
    let (before, after) = split(extra, alignment: alignment)
    return String(repeating: " ", count: before) + line + String(repeating: " ", count: after)
}

/// How many of `extra` columns go before and after content placed by `alignment`.
private func split(_ extra: Int, alignment: HorizontalAlignment) -> (before: Int, after: Int) {
    switch alignment {
    case .leading: (0, extra)
    case .center: (extra / 2, extra - extra / 2)
    case .trailing: (extra, 0)
    }
}

/// Cuts or pads lines of `width` columns to `height` lines, placing them by `alignment`.
private func fitHeight(_ lines: [String], width: Int, height: Int, alignment: VerticalAlignment) -> [String] {
    let height = max(0, height)
    var lines = lines
    if lines.count > height {
        lines = Array(lines.prefix(height))
    } else if lines.count < height {
        let extra = height - lines.count
        let above = switch alignment {
        case .top: 0
        case .center: extra / 2
        case .bottom: extra
        }
        let empty = String(repeating: " ", count: width)
        lines = Array(repeating: empty, count: above) + lines + Array(repeating: empty, count: extra - above)
    }
    return lines
}

/// Where a child of size `child` sits in `size` when placed by `alignment`, as `fit` places it.
func origin(of child: CellSize, in size: CellSize, alignment: Alignment) -> (x: Int, y: Int) {
    let width = max(0, size.width - child.width)
    let height = max(0, size.height - child.height)
    let x = switch alignment.horizontal {
    case .leading: 0
    case .center: width / 2
    case .trailing: width
    }
    let y = switch alignment.vertical {
    case .top: 0
    case .center: height / 2
    case .bottom: height
    }
    return (x, y)
}

/// Draws `layer` over `lines` with its top-left corner at `origin`, covering every cell of the
/// layer, spaces included. Styles on either side of the layer are kept, and wide characters cut by
/// its edges become spaces. Each line of `lines` is `width` columns, and each of `layer` is
/// `layerWidth`.
func composite(_ layer: [String], layerWidth: Int, over lines: [String], at origin: (x: Int, y: Int), width: Int) -> [String] {
    var lines = lines
    for (row, line) in layer.enumerated() {
        let y = origin.y + row
        guard lines.indices.contains(y), origin.x < width else { continue }
        let end = min(width, origin.x + layerWidth)
        guard end > origin.x else { continue }
        let base = lines[y]
        lines[y] = TextBlock.slice(base, from: 0, to: origin.x)
            + TextBlock.slice(line, from: 0, to: end - origin.x)
            + TextBlock.slice(base, from: end, to: width)
    }
    return lines
}

// MARK: Mouse regions

/// A rectangle of cells.
package struct CellRect: Hashable, Sendable {
    package var x: Int
    package var y: Int
    package var width: Int
    package var height: Int

    package init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ size: CellSize, at origin: (x: Int, y: Int) = (0, 0)) {
        self.init(x: origin.x, y: origin.y, width: size.width, height: size.height)
    }

    package var isEmpty: Bool { width <= 0 || height <= 0 }

    package func contains(column: Int, row: Int) -> Bool {
        (x..<(x + width)).contains(column) && (y..<(y + height)).contains(row)
    }

    func offset(by origin: (x: Int, y: Int)) -> CellRect {
        CellRect(x: x + origin.x, y: y + origin.y, width: width, height: height)
    }

    func intersection(_ other: CellRect) -> CellRect {
        let left = max(x, other.x), top = max(y, other.y)
        let right = min(x + width, other.x + other.width), bottom = min(y + height, other.y + other.height)
        return CellRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
    }

    /// What's left of this rectangle outside `other`, as up to four rectangles.
    func subtracting(_ other: CellRect) -> [CellRect] {
        let overlap = intersection(other)
        guard !overlap.isEmpty else { return [self] }
        let pieces = [
            CellRect(x: x, y: y, width: width, height: overlap.y - y),
            CellRect(x: x, y: overlap.y + overlap.height, width: width, height: y + height - overlap.y - overlap.height),
            CellRect(x: x, y: overlap.y, width: overlap.x - x, height: overlap.height),
            CellRect(x: overlap.x + overlap.width, y: overlap.y, width: x + width - overlap.x - overlap.width, height: overlap.height),
        ]
        return pieces.filter { !$0.isEmpty }
    }
}

/// Where a view tagged with ``View/mouseRegion(_:)`` was drawn: one or more rectangles, more when
/// a layer above covers part of it.
package struct Region: Hashable, Sendable {
    package var id: RegionID
    package var rects: [CellRect]

    package init(id: RegionID, rects: [CellRect]) {
        self.id = id
        self.rects = rects
    }

    package func contains(column: Int, row: Int) -> Bool {
        rects.contains { $0.contains(column: column, row: row) }
    }
}

extension [Region] {
    /// The regions moved by `origin` and cut to `bounds`.
    func placed(at origin: (x: Int, y: Int), within bounds: CellSize) -> [Region] {
        let bounds = CellRect(bounds)
        return compactMap { region in
            let rects = region.rects.map { $0.offset(by: origin).intersection(bounds) }.filter { !$0.isEmpty }
            return rects.isEmpty ? nil : Region(id: region.id, rects: rects)
        }
    }

    /// The regions with the cells under an opaque layer at `rect` removed.
    func covered(by rect: CellRect) -> [Region] {
        guard !rect.isEmpty else { return self }
        return compactMap { region in
            let rects = region.rects.flatMap { $0.subtracting(rect) }
            return rects.isEmpty ? nil : Region(id: region.id, rects: rects)
        }
    }

    /// The tags of the regions at a cell, innermost first.
    package func ids(atColumn column: Int, row: Int) -> [RegionID] {
        filter { $0.contains(column: column, row: row) }.map(\.id)
    }
}
