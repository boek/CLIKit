/// The characters that draw a box around a view, as LibTUI's `border(_:sides:color:)` draws them.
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
