public import LibStyle
public import LibTerminal

extension View {
    // MARK: Spacing and size

    /// Adds space around the view.
    public func padding(_ edges: Edge.Set = .all, _ length: Int = 1) -> some View {
        PaddedView(content: self, insets: EdgeInsets(
            top: edges.contains(.top) ? length : 0,
            leading: edges.contains(.leading) ? length : 0,
            bottom: edges.contains(.bottom) ? length : 0,
            trailing: edges.contains(.trailing) ? length : 0
        ))
    }

    public func padding(_ length: Int) -> some View {
        padding(.all, length)
    }

    public func padding(_ insets: EdgeInsets) -> some View {
        PaddedView(content: self, insets: insets)
    }

    /// Gives the view a fixed width or height, placing it by `alignment` when it's smaller.
    public func frame(width: Int? = nil, height: Int? = nil, alignment: Alignment = .center) -> some View {
        FrameView(content: self, width: width, height: height, alignment: alignment)
    }

    /// Lets the view grow or shrink within limits. Use `.max` to fill whatever is offered:
    /// `.frame(maxWidth: .max, alignment: .leading)`.
    public func frame(
        minWidth: Int? = nil,
        maxWidth: Int? = nil,
        minHeight: Int? = nil,
        maxHeight: Int? = nil,
        alignment: Alignment = .center
    ) -> some View {
        FrameView(content: self, minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment)
    }

    // MARK: Style

    /// Colors the view's text. Styles set inside the view take precedence.
    public func foregroundColor(_ color: Color?) -> some View { styled(Style().foregroundColor(color)) }
    /// Fills the view's area, including its padding and spaces, with a color.
    public func background(_ color: Color?) -> some View { styled(Style().background(color)) }
    public func bold(_ on: Bool = true) -> some View { styled(Style().bold(on)) }
    public func faint(_ on: Bool = true) -> some View { styled(Style().faint(on)) }
    public func italic(_ on: Bool = true) -> some View { styled(Style().italic(on)) }
    public func underline(_ on: Bool = true) -> some View { styled(Style().underline(on)) }
    public func strikethrough(_ on: Bool = true) -> some View { styled(Style().strikethrough(on)) }
    /// Swaps foreground and background colors, as for a highlighted row.
    public func reverse(_ on: Bool = true) -> some View { styled(Style().reverse(on)) }

    /// Applies a LibStyle text style (colors and attributes) to everything in the view.
    public func style(_ style: Style) -> some View { styled(style) }

    private func styled(_ style: Style) -> StyledView<Self> {
        StyledView(content: self, style: style)
    }

    // MARK: Decoration

    /// Draws a border around the view, outside its padding.
    public func border(_ border: Border = .rounded, sides: Border.Sides = .all, color: Color? = nil) -> some View {
        BorderedView(content: self, border: border, sides: sides, color: color)
    }

    /// Tags the cells the view is drawn in, so mouse events over them carry `id` in
    /// `MouseEvent.regions`. Regions nest: an event lists every region under the pointer, innermost
    /// first. Regions hidden by a layer drawn on top, such as an ``View/overlay(alignment:content:)``,
    /// don't receive the pointer. Most views only need ``View/onTapGesture(perform:)``; tag regions
    /// to tell views apart in one window-wide handler:
    ///
    ///     tabBar
    ///         .onMouse(.window) { event in
    ///             if event.action == .press, let tab = event.region(Tab.self) { selectedTab = tab }
    ///         }
    ///
    ///     Text(" Results ").mouseRegion(Tab.results)
    ///
    /// Regions are found from the frame last drawn in the full screen presentation. Inline, where
    /// the app can't tell which screen row its view starts on, events have no regions.
    public func mouseRegion(_ id: some Hashable & Sendable) -> some View {
        RegionView(content: self, id: RegionID(id))
    }

    /// Keeps the view's space but draws nothing.
    public func hidden(_ isHidden: Bool = true) -> some View {
        HiddenView(content: self, isHidden: isHidden)
    }
}

// MARK: Padding

struct PaddedView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let insets: EdgeInsets

    func makeNode() -> any LayoutNode {
        PaddedNode(child: LibTUI.makeNode(content), insets: insets)
    }
}

struct PaddedNode: LayoutNode {
    let child: any LayoutNode
    let insets: EdgeInsets

    private var horizontal: Int { insets.leading + insets.trailing }
    private var vertical: Int { insets.top + insets.bottom }

    func size(for proposal: Proposal) -> CellSize {
        let inner = child.size(for: Proposal(
            width: proposal.width.map { max(0, $0 - horizontal) },
            height: proposal.height.map { max(0, $0 - vertical) }
        ))
        return CellSize(width: inner.width + horizontal, height: inner.height + vertical)
    }

    func render(_ size: CellSize) -> [String] {
        let inner = CellSize(width: max(0, size.width - horizontal), height: max(0, size.height - vertical))
        let leading = String(repeating: " ", count: insets.leading)
        let trailing = String(repeating: " ", count: insets.trailing)
        let width = inner.width + horizontal
        let lines = blank(CellSize(width: width, height: insets.top))
            + child.render(inner).map { leading + $0 + trailing }
            + blank(CellSize(width: width, height: insets.bottom))
        return fit(lines, width: width, in: size)
    }

    func regions(_ size: CellSize) -> [Region] {
        let inner = CellSize(width: max(0, size.width - horizontal), height: max(0, size.height - vertical))
        return child.regions(inner).placed(at: (insets.leading, insets.top), within: size)
    }
}

// MARK: Frames

struct FrameView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    var width: Int?
    var height: Int?
    var minWidth: Int?
    var maxWidth: Int?
    var minHeight: Int?
    var maxHeight: Int?
    let alignment: Alignment

    init(content: Content, width: Int? = nil, height: Int? = nil, minWidth: Int? = nil, maxWidth: Int? = nil,
         minHeight: Int? = nil, maxHeight: Int? = nil, alignment: Alignment) {
        self.content = content
        self.width = width
        self.height = height
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.alignment = alignment
    }

    func makeNode() -> any LayoutNode {
        FrameNode(child: LibTUI.makeNode(content), width: Limits(fixed: width, minimum: minWidth, maximum: maxWidth),
                  height: Limits(fixed: height, minimum: minHeight, maximum: maxHeight), alignment: alignment)
    }
}

/// A frame's rule for one dimension.
struct Limits {
    let fixed: Int?
    let minimum: Int?
    let maximum: Int?

    /// What to offer the content, given what the frame was offered.
    func offer(_ proposed: Int?) -> Int? {
        if let fixed { return fixed }
        guard let proposed else { return nil }
        return min(max(proposed, minimum ?? 0), maximum ?? .max)
    }

    /// The frame's own length, given what it was offered and the size the content chose.
    func resolve(_ proposed: Int?, content: Int) -> Int {
        if let fixed { return fixed }
        // A frame with a maximum fills what it's offered, up to that maximum.
        var length = content
        if let maximum, let proposed { length = max(content, min(proposed, maximum)) }
        if let maximum { length = min(length, maximum) }
        return max(length, minimum ?? 0)
    }
}

struct FrameNode: LayoutNode {
    let child: any LayoutNode
    let width: Limits
    let height: Limits
    let alignment: Alignment

    func size(for proposal: Proposal) -> CellSize {
        let content = child.size(for: Proposal(width: width.offer(proposal.width), height: height.offer(proposal.height)))
        return CellSize(width: width.resolve(proposal.width, content: content.width),
                        height: height.resolve(proposal.height, content: content.height))
    }

    func render(_ size: CellSize) -> [String] {
        let content = child.size(for: Proposal(width: size.width, height: size.height))
        let fitted = CellSize(width: min(content.width, size.width), height: min(content.height, size.height))
        return fit(child.render(fitted), width: fitted.width, in: size, alignment: alignment)
    }

    func regions(_ size: CellSize) -> [Region] {
        let content = child.size(for: Proposal(width: size.width, height: size.height))
        let fitted = CellSize(width: min(content.width, size.width), height: min(content.height, size.height))
        return child.regions(fitted).placed(at: origin(of: fitted, in: size, alignment: alignment), within: size)
    }
}

// MARK: Style

struct StyledView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let style: Style

    func makeNode() -> any LayoutNode {
        StyledNode(child: LibTUI.makeNode(content), style: style)
    }
}

struct StyledNode: LayoutNode {
    let child: any LayoutNode
    let style: Style

    func size(for proposal: Proposal) -> CellSize { child.size(for: proposal) }

    func render(_ size: CellSize) -> [String] {
        // The style only has colors and attributes, which don't change a line's width.
        child.render(size).map { style.renderLine($0) }
    }

    func regions(_ size: CellSize) -> [Region] { child.regions(size) }
}

struct BorderedView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let border: Border
    let sides: Border.Sides
    let color: Color?

    func makeNode() -> any LayoutNode {
        BorderedNode(child: LibTUI.makeNode(content), border: border, sides: sides, color: color)
    }
}

struct BorderedNode: LayoutNode {
    let child: any LayoutNode
    let border: Border
    let sides: Border.Sides
    let color: Color?

    private var horizontal: Int { (sides.contains(.leading) ? 1 : 0) + (sides.contains(.trailing) ? 1 : 0) }
    private var vertical: Int { (sides.contains(.top) ? 1 : 0) + (sides.contains(.bottom) ? 1 : 0) }

    func size(for proposal: Proposal) -> CellSize {
        let inner = child.size(for: Proposal(
            width: proposal.width.map { max(0, $0 - horizontal) },
            height: proposal.height.map { max(0, $0 - vertical) }
        ))
        return CellSize(width: inner.width + horizontal, height: inner.height + vertical)
    }

    func render(_ size: CellSize) -> [String] {
        let inner = CellSize(width: max(0, size.width - horizontal), height: max(0, size.height - vertical))
        // The child draws exactly `inner`, so the border goes straight around its lines.
        let open = Style.foregroundSequence(color)
        func paint(_ text: String) -> String { open.map { $0 + text + ANSI.reset } ?? text }
        let leading = sides.contains(.leading) ? paint(border.leading) : ""
        let trailing = sides.contains(.trailing) ? paint(border.trailing) : ""
        func edge(_ start: String, _ fill: String, _ end: String) -> String {
            paint((sides.contains(.leading) ? start : "") + String(repeating: fill, count: inner.width)
                + (sides.contains(.trailing) ? end : ""))
        }
        var lines: [String] = []
        if sides.contains(.top) { lines.append(edge(border.topLeading, border.top, border.topTrailing)) }
        lines += child.render(inner).map { leading + $0 + trailing }
        if sides.contains(.bottom) { lines.append(edge(border.bottomLeading, border.bottom, border.bottomTrailing)) }
        // Borders of characters other than one column wide are measured.
        guard border.isSingleWidth else { return fit(lines, in: size) }
        return fit(lines, width: inner.width + horizontal, in: size)
    }

    func regions(_ size: CellSize) -> [Region] {
        let inner = CellSize(width: max(0, size.width - horizontal), height: max(0, size.height - vertical))
        let origin = (sides.contains(.leading) ? 1 : 0, sides.contains(.top) ? 1 : 0)
        return child.regions(inner).placed(at: origin, within: size)
    }
}

struct HiddenView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let isHidden: Bool

    func makeNode() -> any LayoutNode {
        let child = LibTUI.makeNode(content)
        return isHidden ? HiddenNode(child: child) : child
    }
}

struct HiddenNode: LayoutNode {
    let child: any LayoutNode
    func size(for proposal: Proposal) -> CellSize { child.size(for: proposal) }
    func render(_ size: CellSize) -> [String] { blank(size) }
}

// MARK: Mouse regions

struct RegionView<Content: View>: View, PrimitiveView {
    typealias Body = Never
    let content: Content
    let id: RegionID

    func makeNode() -> any LayoutNode {
        RegionNode(child: LibTUI.makeNode(content), id: id)
    }
}

struct RegionNode: LayoutNode {
    let child: any LayoutNode
    let id: RegionID

    func size(for proposal: Proposal) -> CellSize { child.size(for: proposal) }
    func render(_ size: CellSize) -> [String] { child.render(size) }

    func regions(_ size: CellSize) -> [Region] {
        let own = CellRect(size)
        return child.regions(size) + (own.isEmpty ? [] : [Region(id: id, rects: [own])])
    }
}

private extension Border {
    /// Whether every character of the border is one column wide, as the layout assumes.
    var isSingleWidth: Bool {
        [top, bottom, leading, trailing, topLeading, topTrailing, bottomLeading, bottomTrailing]
            .allSatisfy { ANSI.displayWidth($0) == 1 }
    }
}
