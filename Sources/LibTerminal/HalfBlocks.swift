/// Draws images with "▀" characters: the foreground color is the upper pixel and the background
/// the lower one, so each cell shows two pixels. Colors are 24-bit; ``ColorProfile/convert(_:)-(String)``
/// approximates them for terminals with fewer colors.
public enum HalfBlocks {
    /// One line per row, each `columns` cells wide. The image is stretched to fill the cells.
    public static func render(_ bitmap: Bitmap, columns: Int, rows: Int) -> [String] {
        let pixels = bitmap.averaged(columns: columns, rows: rows * 2)
        guard !pixels.isEmpty else { return [] }
        return (0..<rows).map { row in
            var line = ""
            var previous: (Bitmap.Color, Bitmap.Color)?
            for column in 0..<columns {
                let upper = pixels[row * 2][column]
                let lower = pixels[row * 2 + 1][column]
                if previous.map({ $0 != (upper, lower) }) ?? true {
                    line += "\u{1B}[" + Color(upper).parameters(for: .foreground) + ";" + Color(lower).parameters(for: .background) + "m"
                    previous = (upper, lower)
                }
                line += "▀"
            }
            return line + "\u{1B}[39;49m"
        }
    }
}

public extension Color {
    init(_ color: Bitmap.Color) {
        self = .rgb(red: color.red, green: color.green, blue: color.blue)
    }
}
