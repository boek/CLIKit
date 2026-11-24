internal import LibTerminal

/// Arranges blocks of text, which may be styled, side by side or one above another.
public enum Layout {
    /// Places blocks side by side. Shorter blocks are padded with blank lines by `alignment`, and
    /// every block is padded to its own width so the columns line up.
    public static func horizontal(_ blocks: [String], alignment: VerticalAlignment = .top, spacing: Int = 0) -> String {
        let columns = blocks.map(TextBlock.lines)
        let height = columns.map(\.count).max() ?? 0
        let widths = columns.map { $0.map(ANSI.displayWidth).max() ?? 0 }
        let gap = TextBlock.spaces(spacing)
        let placed = zip(columns, widths).map { lines, width -> [String] in
            let extra = height - lines.count
            let above = switch alignment {
            case .top: 0
            case .center: extra / 2
            case .bottom: extra
            }
            let blank = TextBlock.spaces(width)
            return Array(repeating: blank, count: above)
                + lines.map { TextBlock.pad($0, toWidth: width) }
                + Array(repeating: blank, count: extra - above)
        }
        return (0..<height).map { row in
            placed.map { $0[row] }.joined(separator: gap)
        }.joined(separator: "\n")
    }

    public static func horizontal(alignment: VerticalAlignment = .top, spacing: Int = 0, _ blocks: String...) -> String {
        horizontal(blocks, alignment: alignment, spacing: spacing)
    }

    /// Stacks blocks top to bottom with `spacing` blank lines between them. Centered and trailing
    /// alignments pad lines to the widest block; leading alignment leaves lines as they are.
    public static func vertical(_ blocks: [String], alignment: HorizontalAlignment = .leading, spacing: Int = 0) -> String {
        var lines: [String] = []
        for (index, block) in blocks.enumerated() {
            if index > 0 { lines += Array(repeating: "", count: spacing) }
            lines += TextBlock.lines(block)
        }
        guard alignment != .leading else { return lines.joined(separator: "\n") }
        let width = lines.map(ANSI.displayWidth).max() ?? 0
        return lines.map { TextBlock.pad($0, toWidth: width, alignment: alignment) }.joined(separator: "\n")
    }

    public static func vertical(alignment: HorizontalAlignment = .leading, spacing: Int = 0, _ blocks: String...) -> String {
        vertical(blocks, alignment: alignment, spacing: spacing)
    }

    /// Puts a block in a `width` × `height` box, padding with spaces and clipping whatever doesn't fit.
    public static func place(
        _ block: String,
        width: Int,
        height: Int,
        alignment: HorizontalAlignment = .leading,
        vertical: VerticalAlignment = .top
    ) -> String {
        Style().width(width).height(height).maxWidth(width).overflow(.truncate(ellipsis: ""))
            .align(alignment, vertical: vertical)
            .render(block)
    }
}
