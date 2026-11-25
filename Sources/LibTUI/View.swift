/// A piece of a terminal interface, described declaratively like a SwiftUI view.
///
/// Write your own views by composing others in ``body``:
///
///     struct AlbumRow: View {
///         let album: Album
///         let isSelected: Bool
///
///         var body: some View {
///             HStack(spacing: 2) {
///                 Text(album.title).bold(isSelected)
///                 Spacer()
///                 Text(album.artist).faint()
///             }
///         }
///     }
///
/// Views are measured in terminal cells. A parent proposes a size, each child chooses its own, and
/// the parent places it, the same way SwiftUI lays out views. Render a view to text with
/// ``render(width:height:)``, or return it from a LibCLI program's `view`.
@MainActor
public protocol View {
    associatedtype Body: View
    @ViewBuilder var body: Body { get }
}

extension Never: View {
    public typealias Body = Never
    public var body: Never { fatalError("Never has no body") }
}

extension View where Body == Never {
    /// Built-in views lay themselves out and have no body.
    public var body: Never { fatalError("\(Self.self) is a built-in view and has no body") }
}

extension View {
    /// Lays the view out in `width` × `height` cells and draws it. A nil dimension lets the view
    /// choose its own size along it. Every line of the result is exactly as wide as the view.
    public func render(width: Int? = nil, height: Int? = nil) -> String {
        ViewGraph(live: false).frame { renderInFrame(width: width, height: height) }
    }

    /// Draws the view in the graph frame being built, as a running program does.
    package func renderInFrame(width: Int? = nil, height: Int? = nil) -> String {
        let node = makeNode(self)
        let size = node.size(for: Proposal(width: width, height: height))
        return node.render(size).joined(separator: "\n")
    }

    /// Like ``render(width:height:)``, also returning where each mouse region was drawn, relative
    /// to the top-left corner.
    package func renderWithRegions(width: Int? = nil, height: Int? = nil) -> (text: String, regions: [Region]) {
        ViewGraph(live: false).frame { renderWithRegionsInFrame(width: width, height: height) }
    }

    /// Like ``renderWithRegions(width:height:)``, in the graph frame being built.
    package func renderWithRegionsInFrame(width: Int? = nil, height: Int? = nil) -> (text: String, regions: [Region]) {
        let node = makeNode(self)
        let size = node.size(for: Proposal(width: width, height: height))
        return (node.render(size).joined(separator: "\n"), node.regions(size))
    }
}

/// A view that does nothing and takes no space.
public struct EmptyView: View {
    public typealias Body = Never
    public init() {}
}

extension EmptyView: ViewList {
    func makeNodes() -> [any LayoutNode] { [] }
}

/// A sized area in terminal cells.
public struct CellSize: Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public static let zero = CellSize(width: 0, height: 0)
}

/// How content lines up across a width.
public enum HorizontalAlignment: Hashable, Sendable {
    case leading, center, trailing
}

/// How content lines up across a height.
public enum VerticalAlignment: Hashable, Sendable {
    case top, center, bottom
}

/// Where to place content in a larger area.
public struct Alignment: Hashable, Sendable {
    public var horizontal: HorizontalAlignment
    public var vertical: VerticalAlignment

    public init(horizontal: HorizontalAlignment, vertical: VerticalAlignment) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    public static let topLeading = Alignment(horizontal: .leading, vertical: .top)
    public static let top = Alignment(horizontal: .center, vertical: .top)
    public static let topTrailing = Alignment(horizontal: .trailing, vertical: .top)
    public static let leading = Alignment(horizontal: .leading, vertical: .center)
    public static let center = Alignment(horizontal: .center, vertical: .center)
    public static let trailing = Alignment(horizontal: .trailing, vertical: .center)
    public static let bottomLeading = Alignment(horizontal: .leading, vertical: .bottom)
    public static let bottom = Alignment(horizontal: .center, vertical: .bottom)
    public static let bottomTrailing = Alignment(horizontal: .trailing, vertical: .bottom)
}

/// The sides of a view, for padding.
public enum Edge: Hashable, Sendable {
    case top, leading, bottom, trailing

    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let top = Set(rawValue: 1 << 0)
        public static let leading = Set(rawValue: 1 << 1)
        public static let bottom = Set(rawValue: 1 << 2)
        public static let trailing = Set(rawValue: 1 << 3)
        public static let horizontal: Set = [.leading, .trailing]
        public static let vertical: Set = [.top, .bottom]
        public static let all: Set = [.horizontal, .vertical]
    }
}

/// Space around the four sides of a view, in columns (leading, trailing) or lines (top, bottom).
public struct EdgeInsets: Hashable, Sendable {
    public var top, leading, bottom, trailing: Int

    public init(top: Int = 0, leading: Int = 0, bottom: Int = 0, trailing: Int = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(_ all: Int) { self.init(top: all, leading: all, bottom: all, trailing: all) }

    public init(horizontal: Int = 0, vertical: Int = 0) {
        self.init(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
    }
}
