public import LibTUI
import Markdown

/// CLIKit's styled text, rather than swift-markdown's text node, which is written `Markdown.Text`.
typealias Text = LibTUI.Text

/// The styles a ``MarkdownRenderer`` draws with.
public struct MarkdownTheme: Hashable, Sendable {
    public var heading1 = Style().bold().foregroundColor(.brightWhite).background(.ansi256(62))
    public var heading2 = Style().bold().foregroundColor(.ansi256(75))
    public var heading = Style().bold().foregroundColor(.ansi256(110))
    public var inlineCode = Style().foregroundColor(.ansi256(203)).background(.ansi256(236))
    public var codeBlock = Style().foregroundColor(.ansi256(250))
    public var codeGutter = Style().foregroundColor(.ansi256(240))
    public var link = Style().underline().foregroundColor(.ansi256(39))
    public var linkDestination = Style().faint()
    public var quoteBar = Style().foregroundColor(.ansi256(240))
    public var quoteText = Style().italic()
    public var rule = Style().foregroundColor(.ansi256(240))
    public var bullet = Style().foregroundColor(.ansi256(75))
    public var openTask = Style().foregroundColor(.ansi256(75))
    public var doneTask = Style().foregroundColor(.ansi256(71))
    public var doneText = Style().faint().strikethrough()
    public var tableBorder = Style().foregroundColor(.ansi256(240))
    public var tableHeader = Style().bold()
    public var html = Style().faint()
    /// Wikilinks: `[[Page]]`, `[[Page|Alias]]`.
    public var wikiLink = Style().bold().foregroundColor(.yellow)

    public init() {}

    public static let `default` = MarkdownTheme()
}

/// Draws Markdown as lines of styled ``Text``, in the spirit of Glow: headings, paragraphs,
/// emphasis, links, wikilinks, lists, task checkboxes, block quotes, code blocks, tables, and rules,
/// wrapped to a width with Unicode-aware measuring.
///
///     let lines = MarkdownRenderer().render(note, width: width)
///     Viewport(lines, position: $position)
///
/// The lines carry their styles as `Text`, not escape sequences, so they can be measured, cut, and
/// joined further, and drawn by any view. Each line is at most `width` columns, except code that
/// can't wrap.
///
/// Wikilinks, `[[Page]]`, are drawn as their page name in ``MarkdownTheme/wikiLink``, and
/// `[[Page|Alias]]` as the alias. They're found within runs of plain text, so code stays literal,
/// and so does a link that other markup splits, such as `[[a *b*]]`. Markdown resolves escapes
/// before the renderer sees the text, so `\[\[Page]]` is drawn as a link too.
public struct MarkdownRenderer: Sendable {
    public var theme: MarkdownTheme
    /// Whether `[[…]]` is drawn as a wikilink rather than literally.
    public var parsesWikiLinks = true
    /// The style text inherits, such as italics inside a block quote.
    private var base = Style()

    public init(theme: MarkdownTheme = .default) {
        self.theme = theme
    }

    /// The document as lines no wider than `width` columns, except code that can't wrap. Widths
    /// under 10 are treated as 10.
    @MainActor
    public func render(_ markdown: String, width: Int) -> [LibTUI.Text] {
        let document = Document(parsing: markdown, options: [.parseBlockDirectives])
        return blocks(Array(document.children), width: max(width, 10), separated: true)
    }

    // MARK: Blocks

    @MainActor
    private func blocks(_ children: [Markup], width: Int, separated: Bool) -> [Text] {
        var lines: [Text] = []
        for child in children {
            let rendered = block(child, width: width)
            if separated, !lines.isEmpty, !rendered.isEmpty { lines.append(Text("")) }
            lines += rendered
        }
        return lines
    }

    @MainActor
    private func block(_ markup: Markup, width: Int) -> [Text] {
        switch markup {
        case let heading as Heading:
            return self.heading(heading, width: width)
        case let paragraph as Paragraph:
            return inlines(paragraph, style: base).wrapped(toWidth: width)
        case let list as UnorderedList:
            return self.list(Array(list.listItems), start: nil, width: width)
        case let list as OrderedList:
            return self.list(Array(list.listItems), start: Int(list.startIndex), width: width)
        case let quote as BlockQuote:
            let bar = Text("│ ").style(theme.quoteBar)
            var quoted = self
            quoted.base = base.adding(theme.quoteText)
            return quoted.blocks(Array(quote.children), width: width - 2, separated: true).map { bar + $0 }
        case let code as CodeBlock:
            return codeBlock(code, width: width)
        case is ThematicBreak:
            return [Text(String(repeating: "─", count: width)).style(theme.rule)]
        case let table as Table:
            return self.table(table, width: width)
        case let html as HTMLBlock:
            return Text(html.rawHTML.trimmingTrailingNewlines).style(theme.html).wrapped(toWidth: width)
        default:
            return Text(markup.format().trimmingTrailingNewlines).style(base).wrapped(toWidth: width)
        }
    }

    @MainActor
    private func heading(_ heading: Heading, width: Int) -> [Text] {
        let (prefix, suffix, style): (String, String, Style) = switch heading.level {
        case 1: (" ", " ", theme.heading1)
        case 2: ("## ", "", theme.heading2)
        default: (String(repeating: "#", count: heading.level) + " ", "", theme.heading)
        }
        let text = Text(prefix).style(style) + inlines(heading, style: style) + Text(suffix).style(style)
        return text.wrapped(toWidth: width)
    }

    @MainActor
    private func list(_ items: [ListItem], start: Int?, width: Int) -> [Text] {
        let markerWidth = start.map { String($0 + items.count - 1).count + 2 } ?? 2
        var lines: [Text] = []
        for (index, item) in items.enumerated() {
            var marker: Text? = if let start {
                padded(Text("\(start + index).").style(theme.bullet), toWidth: markerWidth - 1, alignment: .trailing) + Text(" ")
            } else {
                Text("•").style(theme.bullet) + Text(" ")
            }
            var children = Array(item.children)
            if let checkbox = item.checkbox {
                let done = checkbox == .checked
                let box = done ? Text("[x]").style(theme.doneTask) : Text("[ ]").style(theme.openTask)
                marker = (start == nil ? box : marker! + box) + Text(" ")
                // Strike through a finished task's own text, not its nested items.
                if done, let first = children.first as? Paragraph, let prefix = marker {
                    children.removeFirst()
                    let indent = prefix.width
                    let body = inlines(first, style: base.adding(theme.doneText)).wrapped(toWidth: width - indent)
                    lines += prefixed(body, first: prefix, rest: spaces(indent))
                    marker = nil
                }
            }
            let indent = max(marker?.width ?? 0, checkboxIndent(item, ordered: start != nil, markerWidth: markerWidth))
            let body = blocks(children, width: width - indent, separated: false)
            if let marker {
                lines += prefixed(body.isEmpty ? [Text("")] : body, first: marker, rest: spaces(indent))
            } else {
                lines += body.map { spaces(indent) + $0 }
            }
        }
        return lines
    }

    private func checkboxIndent(_ item: ListItem, ordered: Bool, markerWidth: Int) -> Int {
        item.checkbox == nil ? markerWidth : (ordered ? markerWidth + 4 : 4)
    }

    @MainActor
    private func codeBlock(_ code: CodeBlock, width: Int) -> [Text] {
        let gutter = Text("│ ").style(theme.codeGutter)
        return TextBlock.lines(code.code.trimmingTrailingNewlines).map {
            gutter + Text($0).style(theme.codeBlock).truncated(toWidth: width - 2)
        }
    }

    // MARK: Tables

    @MainActor
    private func table(_ table: Table, width: Int) -> [Text] {
        let header = Array(table.head.cells).map { inlines($0, style: theme.tableHeader) }
        let rows = table.body.rows.map { row in Array(row.cells).map { inlines($0, style: Style()) } }
        let columns = max(header.count, rows.map(\.count).max() ?? 0)
        guard columns > 0 else { return [] }
        let alignments: [HorizontalAlignment] = (0..<columns).map { index in
            guard index < table.columnAlignments.count else { return .leading }
            switch table.columnAlignments[index] {
            case .center: return .center
            case .right: return .trailing
            default: return .leading
            }
        }

        var widths = (0..<columns).map { column in
            ([header] + rows).map { column < $0.count ? $0[column].width : 0 }.max() ?? 0
        }.map { max($0, 1) }
        // Each column takes its content plus " │ ", and the table one more "│".
        let available = width - (3 * columns + 1)
        while widths.reduce(0, +) > available, let widest = widths.indices.max(by: { widths[$0] < widths[$1] }),
              widths[widest] > 3 {
            widths[widest] -= 1
        }

        let border = theme.tableBorder
        func rule(_ left: String, _ middle: String, _ right: String) -> Text {
            Text(left + widths.map { String(repeating: "─", count: $0 + 2) }.joined(separator: middle) + right).style(border)
        }
        func line(_ cells: [Text]) -> Text {
            let bar = Text("│").style(border)
            var line = bar
            for column in 0..<columns {
                let cell = column < cells.count ? cells[column] : Text("")
                let fitted = cell.truncated(toWidth: widths[column])
                line = line + Text(" ") + padded(fitted, toWidth: widths[column], alignment: alignments[column]) + Text(" ") + bar
            }
            return line
        }

        var lines = [rule("┌", "┬", "┐"), line(header), rule("├", "┼", "┤")]
        lines += rows.map(line)
        lines.append(rule("└", "┴", "┘"))
        return lines
    }

    // MARK: Inlines

    /// The markup's inline children as one text, with line breaks at hard breaks.
    @MainActor
    private func inlines(_ markup: Markup, style: Style) -> Text {
        markup.children.reduce(Text("")) { $0 + inline($1, style: style) }
    }

    @MainActor
    private func inline(_ markup: Markup, style: Style) -> Text {
        switch markup {
        case let text as Markdown.Text:
            return plainText(text.string, style: style)
        case is Emphasis:
            return inlines(markup, style: style.italic())
        case is Strong:
            return inlines(markup, style: style.bold())
        case is Strikethrough:
            return inlines(markup, style: style.strikethrough())
        case let code as InlineCode:
            return Text(code.code).style(style.adding(theme.inlineCode))
        case let link as Link:
            let text = inlines(link, style: style.adding(theme.link))
            if let destination = link.destination, link.plainText != destination, !destination.hasPrefix("#") {
                return text + Text(" (\(destination))").style(style.adding(theme.linkDestination))
            }
            return text
        case let image as Image:
            let alt = image.plainText
            return Text("[image\(alt.isEmpty ? "" : ": \(alt)")]").style(style.adding(theme.linkDestination))
        case is SoftBreak:
            return Text(" ").style(style)
        case is LineBreak:
            return Text("\n")
        case let html as InlineHTML:
            return Text(html.rawHTML).style(style.adding(theme.html))
        default:
            return inlines(markup, style: style)
        }
    }

    /// Text from the document, with its wikilinks drawn as links.
    @MainActor
    private func plainText(_ string: String, style: Style) -> Text {
        guard parsesWikiLinks else { return Text(string).style(style) }
        let links = WikiLinkMatch.all(in: string)
        guard !links.isEmpty else { return Text(string).style(style) }
        var text = Text("")
        var start = string.startIndex
        for link in links {
            if start < link.range.lowerBound { text = text + Text(string[start..<link.range.lowerBound]).style(style) }
            text = text + Text(link.title).style(style.adding(theme.wikiLink))
            start = link.range.upperBound
        }
        if start < string.endIndex { text = text + Text(string[start...]).style(style) }
        return text
    }

    // MARK: Helpers

    @MainActor
    private func prefixed(_ lines: [Text], first: Text, rest: Text) -> [Text] {
        lines.enumerated().map { ($0.offset == 0 ? first : rest) + $0.element }
    }

    @MainActor
    private func spaces(_ count: Int) -> Text {
        Text(String(repeating: " ", count: max(0, count)))
    }

    /// The text with spaces added to make it `width` columns, placed by `alignment`.
    @MainActor
    private func padded(_ text: Text, toWidth width: Int, alignment: HorizontalAlignment) -> Text {
        let extra = width - text.width
        guard extra > 0 else { return text }
        switch alignment {
        case .leading: return text + spaces(extra)
        case .trailing: return spaces(extra) + text
        case .center: return spaces(extra / 2) + text + spaces(extra - extra / 2)
        }
    }
}

/// A wikilink found in text: `[[target]]` or `[[target|alias]]`.
struct WikiLinkMatch: Equatable {
    /// From the opening `[[` to the closing `]]`.
    var range: Range<String.Index>
    /// The page, with any `#heading`.
    var target: Substring
    var alias: Substring?

    /// What's drawn: the alias when there is one, otherwise the target.
    var title: Substring {
        if let alias, !alias.isEmpty { alias } else { target }
    }

    /// The wikilinks in the text, in order: `[[`, then one or more characters other than `[`, `]`,
    /// or a line break, then `]]`. The first `|` separates the target from an alias; a link with no
    /// target isn't one.
    static func all(in string: String) -> [WikiLinkMatch] {
        var matches: [WikiLinkMatch] = []
        var index = string.startIndex
        while let open = string[index...].firstRange(of: "[[") {
            var end = open.upperBound
            while end < string.endIndex, string[end] != "[", string[end] != "]", !string[end].isNewline {
                end = string.index(after: end)
            }
            let inner = string[open.upperBound..<end]
            guard string[end...].hasPrefix("]]"), !inner.isEmpty else {
                // Not closed here; a later "[[" may still start a link.
                index = string.index(after: open.lowerBound)
                continue
            }
            let close = string.index(end, offsetBy: 2)
            let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            if !parts[0].isEmpty {
                matches.append(WikiLinkMatch(range: open.lowerBound..<close, target: parts[0], alias: parts.count > 1 ? parts[1] : nil))
            }
            index = close
        }
        return matches
    }
}

extension String {
    fileprivate var trimmingTrailingNewlines: String {
        var text = self
        while text.hasSuffix("\n") { text.removeLast() }
        return text
    }
}
