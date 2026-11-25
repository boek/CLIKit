public import LibTerminal

/// Describes how to draw a block of text: colors and attributes, padding, size, alignment,
/// border, and margin. Styles are values; each modifier returns a changed copy.
///
///     let card = Style().bold().foregroundColor(.ansi256(204)).padding(horizontal: 1).border(.rounded)
///     card.render("Now Playing")
///
/// Every rendered line is self-contained, starting its own styles and resetting at the end, so lines
/// can be drawn, joined, and redrawn independently. Styled text nested inside another style keeps
/// the outer style around it: when the inner text resets an attribute, the outer one is restored.
///
/// Colors are written at full fidelity; the program's renderer converts them for the terminal.
public struct Style: Hashable, Sendable {
    public struct Attributes: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let bold = Attributes(rawValue: 1 << 0)
        public static let faint = Attributes(rawValue: 1 << 1)
        public static let italic = Attributes(rawValue: 1 << 2)
        public static let underline = Attributes(rawValue: 1 << 3)
        public static let reverse = Attributes(rawValue: 1 << 4)
        public static let strikethrough = Attributes(rawValue: 1 << 5)
    }

    /// What to do with lines wider than the style's width.
    public enum Overflow: Hashable, Sendable {
        /// Break lines at spaces, splitting words that don't fit.
        case wrap
        /// Cut lines, ending them with `ellipsis` (use `""` to just clip).
        case truncate(ellipsis: String = "…")
    }

    private(set) var textColor: Color?
    private(set) var fillColor: Color?
    private(set) var attributes: Attributes = []
    private(set) var paddingEdges = EdgeInsets()
    private(set) var marginEdges = EdgeInsets()
    private(set) var fixedWidth: Int?
    private(set) var fixedHeight: Int?
    private(set) var maximumWidth: Int?
    private(set) var maximumHeight: Int?
    private(set) var horizontalAlignment = HorizontalAlignment.leading
    private(set) var verticalAlignment = VerticalAlignment.top
    private(set) var borderStyle: Border?
    private(set) var borderSides: Border.Sides = .all
    private(set) var borderColor: Color?
    private(set) var overflowMode = Overflow.wrap

    public init() {}

    // MARK: Text

    public func foregroundColor(_ color: Color?) -> Style { with { $0.textColor = color } }
    public func background(_ color: Color?) -> Style { with { $0.fillColor = color } }
    public func bold(_ on: Bool = true) -> Style { attribute(.bold, on) }
    public func faint(_ on: Bool = true) -> Style { attribute(.faint, on) }
    public func italic(_ on: Bool = true) -> Style { attribute(.italic, on) }
    public func underline(_ on: Bool = true) -> Style { attribute(.underline, on) }
    public func reverse(_ on: Bool = true) -> Style { attribute(.reverse, on) }
    public func strikethrough(_ on: Bool = true) -> Style { attribute(.strikethrough, on) }

    // MARK: Box

    /// Space inside the border, filled with the background color.
    public func padding(_ edges: EdgeInsets) -> Style { with { $0.paddingEdges = edges } }
    public func padding(_ all: Int) -> Style { padding(EdgeInsets(all)) }
    public func padding(horizontal: Int = 0, vertical: Int = 0) -> Style { padding(EdgeInsets(horizontal: horizontal, vertical: vertical)) }
    public func padding(top: Int = 0, leading: Int = 0, bottom: Int = 0, trailing: Int = 0) -> Style {
        padding(EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing))
    }

    /// Unstyled space outside the border.
    public func margin(_ edges: EdgeInsets) -> Style { with { $0.marginEdges = edges } }
    public func margin(_ all: Int) -> Style { margin(EdgeInsets(all)) }
    public func margin(horizontal: Int = 0, vertical: Int = 0) -> Style { margin(EdgeInsets(horizontal: horizontal, vertical: vertical)) }
    public func margin(top: Int = 0, leading: Int = 0, bottom: Int = 0, trailing: Int = 0) -> Style {
        margin(EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing))
    }

    /// The block's width including padding, but not border or margin. Narrower text is aligned within
    /// it; wider text overflows as set by ``overflow(_:)``.
    public func width(_ columns: Int?) -> Style { with { $0.fixedWidth = columns } }
    /// The block's height including padding, but not border or margin. Shorter text is aligned within
    /// it; extra lines are dropped from the bottom.
    public func height(_ lines: Int?) -> Style { with { $0.fixedHeight = lines } }
    /// Clips the finished block, including border and margin, to this many columns.
    public func maxWidth(_ columns: Int?) -> Style { with { $0.maximumWidth = columns } }
    /// Clips the finished block, including border and margin, to this many lines.
    public func maxHeight(_ lines: Int?) -> Style { with { $0.maximumHeight = lines } }

    public func align(_ horizontal: HorizontalAlignment) -> Style { with { $0.horizontalAlignment = horizontal } }
    public func align(vertical: VerticalAlignment) -> Style { with { $0.verticalAlignment = vertical } }
    public func align(_ horizontal: HorizontalAlignment, vertical: VerticalAlignment) -> Style {
        with {
            $0.horizontalAlignment = horizontal
            $0.verticalAlignment = vertical
        }
    }

    public func border(_ border: Border?, sides: Border.Sides = .all, color: Color? = nil) -> Style {
        with {
            $0.borderStyle = border
            $0.borderSides = sides
            $0.borderColor = color
        }
    }

    public func overflow(_ overflow: Overflow) -> Style { with { $0.overflowMode = overflow } }

    // MARK: Rendering

    public func callAsFunction(_ text: String) -> String { render(text) }

    public func render(_ text: String) -> String {
        var lines = TextBlock.lines(text)

        // Fit the text to the content width.
        let contentWidth = fixedWidth.map { max(0, $0 - paddingEdges.horizontal) }
        if let contentWidth {
            lines = lines.flatMap { line -> [String] in
                switch overflowMode {
                case .wrap: TextBlock.wrap(line, toWidth: contentWidth)
                case .truncate(let ellipsis): [TextBlock.truncate(line, toWidth: contentWidth, ellipsis: ellipsis)]
                }
            }
        }
        let blockWidth = contentWidth ?? lines.map(ANSI.displayWidth).max() ?? 0
        lines = lines.map { TextBlock.pad($0, toWidth: blockWidth, alignment: horizontalAlignment) }

        if let fixedHeight {
            lines = fit(lines, height: max(0, fixedHeight - paddingEdges.vertical), width: blockWidth)
        }

        lines = lines.map(styled)
        lines = padded(lines, width: blockWidth)
        lines = bordered(lines)
        lines = margined(lines)

        if let maximumWidth { lines = lines.map { ANSI.truncate($0, toWidth: max(0, maximumWidth)) } }
        if let maximumHeight { lines = Array(lines.prefix(max(0, maximumHeight))) }
        return lines.joined(separator: "\n")
    }

    /// Applies only the style's colors and attributes to one line, as ``render(_:)`` does for a
    /// style with no box settings (padding, size, border, margin), without measuring the line.
    package func renderLine(_ line: String) -> String {
        styled(line)
    }

    /// The SGR sequence that sets `color` as the foreground, or nil for no color.
    package static func foregroundSequence(_ color: Color?) -> String? {
        color.flatMap { SGR.sequence([.color(.foreground, $0)]) }
    }

    // MARK: Helpers

    private func with(_ change: (inout Style) -> Void) -> Style {
        var copy = self
        change(&copy)
        return copy
    }

    private func attribute(_ attribute: Attributes, _ on: Bool) -> Style {
        with { if on { $0.attributes.insert(attribute) } else { $0.attributes.remove(attribute) } }
    }

    /// The SGR parameters that turn this style's colors and attributes on.
    private var parameters: [SGR.Parameter] {
        var parameters: [SGR.Parameter] = []
        let codes: [(Attributes, String)] = [
            (.bold, "1"), (.faint, "2"), (.italic, "3"), (.underline, "4"), (.reverse, "7"), (.strikethrough, "9"),
        ]
        for (attribute, code) in codes where attributes.contains(attribute) { parameters.append(.other(code)) }
        if let textColor { parameters.append(.color(.foreground, textColor)) }
        if let fillColor { parameters.append(.color(.background, fillColor)) }
        return parameters
    }

    /// Applies the text style to a line, restoring it after any nested sequence that resets part of it.
    private func styled(_ line: String) -> String {
        let open = parameters
        guard let opening = SGR.sequence(open) else { return line }
        var result = opening
        for piece in SGR.pieces(line) {
            switch piece {
            case .text(let text):
                result += text
            case .sequence(let nested):
                guard let reset = nested.isEmpty ? -1 : nested.lastIndex(where: \.isReset) else {
                    result += SGR.sequence(nested) ?? ""
                    result += SGR.sequence(restoring(after: nested)) ?? ""
                    continue
                }
                // A reset turns everything off: restore this style, then apply what follows the reset.
                let after = reset < 0 ? [] : Array(nested[(reset + 1)...])
                result += ANSI.reset + opening + (SGR.sequence(after) ?? "") + (SGR.sequence(restoring(after: after)) ?? "")
            }
        }
        return result + ANSI.reset
    }

    /// The parts of this style that `nested` switched off without a full reset.
    private func restoring(after nested: [SGR.Parameter]) -> [SGR.Parameter] {
        var restored: [SGR.Parameter] = []
        for parameter in nested {
            guard case .other(let value) = parameter, let code = Int(value) else { continue }
            switch code {
            case 22:
                if attributes.contains(.bold) { restored.append(.other("1")) }
                if attributes.contains(.faint) { restored.append(.other("2")) }
            case 23 where attributes.contains(.italic): restored.append(.other("3"))
            case 24 where attributes.contains(.underline): restored.append(.other("4"))
            case 27 where attributes.contains(.reverse): restored.append(.other("7"))
            case 29 where attributes.contains(.strikethrough): restored.append(.other("9"))
            case 39: if let textColor { restored.append(.color(.foreground, textColor)) }
            case 49: if let fillColor { restored.append(.color(.background, fillColor)) }
            default: break
            }
        }
        return restored
    }

    /// Pads or cuts lines to `height`, placing them by the vertical alignment.
    private func fit(_ lines: [String], height: Int, width: Int) -> [String] {
        guard lines.count < height else { return Array(lines.prefix(height)) }
        let blank = TextBlock.spaces(width)
        let extra = height - lines.count
        let above = switch verticalAlignment {
        case .top: 0
        case .center: extra / 2
        case .bottom: extra
        }
        return Array(repeating: blank, count: above) + lines + Array(repeating: blank, count: extra - above)
    }

    /// Spaces in the background color, if there is one.
    private func fill(_ width: Int) -> String {
        let spaces = TextBlock.spaces(width)
        guard !spaces.isEmpty, let fillColor, let open = SGR.sequence([.color(.background, fillColor)]) else {
            return spaces
        }
        return open + spaces + ANSI.reset
    }

    private func padded(_ lines: [String], width: Int) -> [String] {
        let edges = paddingEdges
        guard edges != EdgeInsets() else { return lines }
        let blank = fill(width + edges.horizontal)
        let leading = fill(edges.leading)
        let trailing = fill(edges.trailing)
        return Array(repeating: blank, count: edges.top)
            + lines.map { leading + $0 + trailing }
            + Array(repeating: blank, count: edges.bottom)
    }

    private func bordered(_ lines: [String]) -> [String] {
        guard let border = borderStyle, !borderSides.isEmpty else { return lines }
        let width = lines.map(ANSI.displayWidth).max() ?? 0
        let paint: (String) -> String = { text in
            guard let borderColor, let open = SGR.sequence([.color(.foreground, borderColor)]) else { return text }
            return open + text + ANSI.reset
        }
        let sides = borderSides
        func edge(_ left: String, _ fill: String, _ right: String) -> String {
            paint((sides.contains(.leading) ? left : "") + String(repeating: fill, count: width) + (sides.contains(.trailing) ? right : ""))
        }
        var result: [String] = []
        if sides.contains(.top) { result.append(edge(border.topLeading, border.top, border.topTrailing)) }
        for line in lines {
            result.append(
                (sides.contains(.leading) ? paint(border.leading) : "")
                    + TextBlock.pad(line, toWidth: width)
                    + (sides.contains(.trailing) ? paint(border.trailing) : "")
            )
        }
        if sides.contains(.bottom) { result.append(edge(border.bottomLeading, border.bottom, border.bottomTrailing)) }
        return result
    }

    private func margined(_ lines: [String]) -> [String] {
        let edges = marginEdges
        guard edges != EdgeInsets() else { return lines }
        let width = lines.map(ANSI.displayWidth).max() ?? 0
        let blank = TextBlock.spaces(width + edges.horizontal)
        return Array(repeating: blank, count: edges.top)
            + lines.map { TextBlock.spaces(edges.leading) + TextBlock.pad($0, toWidth: width) + TextBlock.spaces(edges.trailing) }
            + Array(repeating: blank, count: edges.bottom)
    }
}

/// The characters that draw a box around a block.
public struct Border: Hashable, Sendable {
    public var top, bottom, leading, trailing: String
    public var topLeading, topTrailing, bottomLeading, bottomTrailing: String

    public init(
        top: String, bottom: String, leading: String, trailing: String,
        topLeading: String, topTrailing: String, bottomLeading: String, bottomTrailing: String
    ) {
        self.top = top
        self.bottom = bottom
        self.leading = leading
        self.trailing = trailing
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }

    public struct Sides: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let top = Sides(rawValue: 1 << 0)
        public static let bottom = Sides(rawValue: 1 << 1)
        public static let leading = Sides(rawValue: 1 << 2)
        public static let trailing = Sides(rawValue: 1 << 3)
        public static let all: Sides = [.top, .bottom, .leading, .trailing]
        public static let horizontal: Sides = [.top, .bottom]
        public static let vertical: Sides = [.leading, .trailing]
    }

    public static let normal = Border(top: "─", bottom: "─", leading: "│", trailing: "│",
                                      topLeading: "┌", topTrailing: "┐", bottomLeading: "└", bottomTrailing: "┘")
    public static let rounded = Border(top: "─", bottom: "─", leading: "│", trailing: "│",
                                       topLeading: "╭", topTrailing: "╮", bottomLeading: "╰", bottomTrailing: "╯")
    public static let thick = Border(top: "━", bottom: "━", leading: "┃", trailing: "┃",
                                     topLeading: "┏", topTrailing: "┓", bottomLeading: "┗", bottomTrailing: "┛")
    public static let double = Border(top: "═", bottom: "═", leading: "║", trailing: "║",
                                      topLeading: "╔", topTrailing: "╗", bottomLeading: "╚", bottomTrailing: "╝")
    public static let ascii = Border(top: "-", bottom: "-", leading: "|", trailing: "|",
                                     topLeading: "+", topTrailing: "+", bottomLeading: "+", bottomTrailing: "+")
    /// Takes up the same space as a border without drawing one.
    public static let hidden = Border(top: " ", bottom: " ", leading: " ", trailing: " ",
                                      topLeading: " ", topTrailing: " ", bottomLeading: " ", bottomTrailing: " ")
}

/// Space around the four sides of a block, in columns (leading, trailing) or lines (top, bottom).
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

    var horizontal: Int { leading + trailing }
    var vertical: Int { top + bottom }
}
