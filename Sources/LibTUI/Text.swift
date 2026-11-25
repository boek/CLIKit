public import LibStyle
public import LibTerminal

/// Text that wraps to the width it's offered.
///
/// Style text with modifiers, and join differently styled pieces with `+`:
///
///     Text("Now playing: ").faint() + Text(track.title).bold()
///
/// Text takes no more width than it needs. Offered less, it wraps at spaces; offered fewer lines than
/// it needs, or limited with ``lineLimit(_:)``, it ends with an ellipsis.
public struct Text: View, Hashable, Sendable {
    public typealias Body = Never

    struct Run: Hashable, Sendable {
        var string: String
        var style: Style
    }

    var runs: [Run]
    var limit: Int?
    var alignment = HorizontalAlignment.leading

    public init(_ string: some StringProtocol) {
        runs = [Run(string: String(string), style: Style())]
    }

    public static func + (lhs: Text, rhs: Text) -> Text {
        var text = lhs
        text.runs += rhs.runs
        return text
    }

    // MARK: Styling

    public func foregroundColor(_ color: Color?) -> Text { styled { $0.foregroundColor(color) } }
    public func background(_ color: Color?) -> Text { styled { $0.background(color) } }
    public func bold(_ on: Bool = true) -> Text { styled { $0.bold(on) } }
    public func faint(_ on: Bool = true) -> Text { styled { $0.faint(on) } }
    public func italic(_ on: Bool = true) -> Text { styled { $0.italic(on) } }
    public func underline(_ on: Bool = true) -> Text { styled { $0.underline(on) } }
    public func strikethrough(_ on: Bool = true) -> Text { styled { $0.strikethrough(on) } }
    public func reverse(_ on: Bool = true) -> Text { styled { $0.reverse(on) } }

    /// The most lines to show; the last one ends with an ellipsis when there's more.
    public func lineLimit(_ lines: Int?) -> Text {
        var text = self
        text.limit = lines
        return text
    }

    /// How lines of wrapped text line up with each other.
    public func multilineTextAlignment(_ alignment: HorizontalAlignment) -> Text {
        var text = self
        text.alignment = alignment
        return text
    }

    private func styled(_ change: (Style) -> Style) -> Text {
        var text = self
        text.runs = runs.map { Run(string: $0.string, style: change($0.style)) }
        return text
    }

    /// The text with each run's style applied, line by line so runs don't pad each other.
    var styledString: String {
        runs.map { run in
            run.string.split(separator: "\n", omittingEmptySubsequences: false)
                .map { run.style.render(String($0)) }
                .joined(separator: "\n")
        }.joined()
    }
}

extension Text: PrimitiveView {
    func makeNode() -> any LayoutNode {
        TextNode(text: styledString, limit: limit, alignment: alignment)
    }
}

/// Text laid out. Stacks measure their children at several sizes, so the text is split into lines
/// once and wrapped once for each width it's offered.
final class TextNode: LayoutNode {
    let text: String
    let limit: Int?
    let alignment: HorizontalAlignment
    private let paragraphs: [String]
    private let idealWidth: Int
    private var wrapped: [Int: [String]] = [:]

    init(text: String, limit: Int?, alignment: HorizontalAlignment) {
        self.text = text
        self.limit = limit
        self.alignment = alignment
        paragraphs = TextBlock.lines(text)
        idealWidth = paragraphs.map(ANSI.displayWidth).max() ?? 0
    }

    private func wrap(toWidth width: Int) -> [String] {
        if let lines = wrapped[width] { return lines }
        let lines = width >= idealWidth ? paragraphs : paragraphs.flatMap { TextBlock.wrap($0, toWidth: width) }
        wrapped[width] = lines
        return lines
    }

    /// The lines at `width`, wrapped and limited.
    private func lines(width: Int?, height: Int?) -> [String] {
        // Offered no width, text shows nothing (empty text is still a blank line). Offered no
        // height, it still takes one line, as in SwiftUI: stacks short of room overflow and are
        // clipped rather than dropping text.
        if width == 0 && !text.isEmpty { return [] }
        let height = height.map { max(1, $0) }
        var lines = width.map(wrap(toWidth:)) ?? paragraphs
        let maximum = [limit, height].compactMap { $0 }.min()
        if let maximum, lines.count > maximum {
            let keep = max(0, maximum)
            guard keep > 0 else { return [] }
            // The last line holds the rest of the text, cut at the width with an ellipsis.
            let rest = lines[(keep - 1)...].joined(separator: " ")
            lines = Array(lines.prefix(keep - 1))
            lines.append(width.map { TextBlock.truncate(rest, toWidth: $0) } ?? rest)
        }
        return lines
    }

    func size(for proposal: Proposal) -> CellSize {
        let width = proposal.width.map { min($0, idealWidth) } ?? idealWidth
        let lines = lines(width: width, height: proposal.height)
        // Unwrapped and unlimited, the lines are as wide as the widest paragraph.
        let lineWidth = lines.count == paragraphs.count && width == idealWidth ? idealWidth : lines.map(ANSI.displayWidth).max() ?? 0
        return CellSize(width: lineWidth, height: lines.count)
    }

    func render(_ size: CellSize) -> [String] {
        fit(lines(width: size.width, height: size.height), in: size, alignment: Alignment(horizontal: alignment, vertical: .top))
    }
}

// MARK: Strings

/// A string is a view of its lines as they are: no wrapping, clipped if it's offered less space.
/// It's how existing string-based views, and text with its own escape sequences, join a layout.
extension String: View {
    public typealias Body = Never
}

extension String: PrimitiveView {
    func makeNode() -> any LayoutNode {
        VerbatimNode(lines: TextBlock.lines(self))
    }
}

struct VerbatimNode: LayoutNode {
    let lines: [String]

    func size(for proposal: Proposal) -> CellSize {
        let width = lines.map(ANSI.displayWidth).max() ?? 0
        return CellSize(width: proposal.width.map { min($0, width) } ?? width,
                        height: proposal.height.map { min($0, lines.count) } ?? lines.count)
    }

    func render(_ size: CellSize) -> [String] {
        fit(lines, in: size)
    }
}

// MARK: Spacer and Divider

/// Flexible space that grows along the axis of the stack it's in, pushing its neighbors apart.
public struct Spacer: View, Hashable, Sendable {
    public typealias Body = Never
    public var minLength: Int

    public init(minLength: Int = 0) {
        self.minLength = minLength
    }
}

extension Spacer: PrimitiveView {
    func makeNode() -> any LayoutNode { SpacerNode(minLength: minLength) }
}

struct SpacerNode: LayoutNode {
    let minLength: Int

    /// Outside a stack, a spacer takes whatever it's offered.
    func size(for proposal: Proposal) -> CellSize {
        CellSize(width: proposal.width ?? minLength, height: proposal.height ?? minLength)
    }

    func render(_ size: CellSize) -> [String] { blank(size) }
}

/// A horizontal line across the width it's offered, for separating sections of a vertical stack.
public struct Divider: View, Hashable, Sendable {
    public typealias Body = Never
    public var character: String

    public init(_ character: String = "─") {
        self.character = character
    }
}

extension Divider: PrimitiveView {
    func makeNode() -> any LayoutNode { DividerNode(character: character) }
}

struct DividerNode: LayoutNode {
    let character: String

    func size(for proposal: Proposal) -> CellSize {
        CellSize(width: proposal.width ?? 1, height: 1)
    }

    func render(_ size: CellSize) -> [String] {
        let width = max(1, ANSI.displayWidth(character))
        return fit([String(repeating: character, count: max(0, size.width) / width)], in: size)
    }
}
