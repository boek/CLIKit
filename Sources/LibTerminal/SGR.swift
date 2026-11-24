/// Parsing for SGR ("select graphic rendition") sequences, `ESC [ parameters m`, which set colors
/// and text attributes.
package enum SGR {
    package enum Piece: Equatable {
        /// Visible text, possibly containing escape sequences other than SGR.
        case text(String)
        /// The parameters of one SGR sequence; an empty list is a reset.
        case sequence([Parameter])
    }

    package enum Parameter: Equatable {
        case color(Color.Layer, Color)
        /// Any other parameter, verbatim, such as `"1"` (bold) or `"0"` (reset).
        case other(String)

        /// Whether this parameter turns off everything (an empty parameter means 0).
        package var isReset: Bool {
            if case .other(let value) = self { value.isEmpty || Int(value) == 0 } else { false }
        }
    }

    /// Splits text into SGR sequences and the text between them.
    package static func pieces(_ text: String) -> [Piece] {
        var pieces: [Piece] = []
        var plain = ""
        var scalars = text.unicodeScalars[...]
        while let escape = scalars.firstIndex(of: "\u{1B}") {
            plain.unicodeScalars.append(contentsOf: scalars[..<escape])
            let afterEscape = scalars.index(after: escape)
            guard afterEscape < scalars.endIndex, scalars[afterEscape] == "[" else {
                plain.unicodeScalars.append("\u{1B}")
                scalars = scalars[afterEscape...]
                continue
            }
            var end = scalars.index(after: afterEscape)
            while end < scalars.endIndex, (0x30...0x3F).contains(scalars[end].value) {
                end = scalars.index(after: end)
            }
            guard end < scalars.endIndex else {
                plain.unicodeScalars.append(contentsOf: scalars[escape...])
                scalars = scalars[scalars.endIndex...]
                break
            }
            if scalars[end] == "m" {
                if !plain.isEmpty { pieces.append(.text(plain)) }
                plain = ""
                pieces.append(.sequence(parameters(String(String.UnicodeScalarView(scalars[scalars.index(after: afterEscape)..<end])))))
            } else {
                plain.unicodeScalars.append(contentsOf: scalars[escape...end])
            }
            scalars = scalars[scalars.index(after: end)...]
        }
        plain.unicodeScalars.append(contentsOf: scalars)
        if !plain.isEmpty { pieces.append(.text(plain)) }
        return pieces
    }

    /// Parses `"1;38;5;204"` into parameters, grouping extended colors into single values.
    package static func parameters(_ text: String) -> [Parameter] {
        guard !text.isEmpty else { return [] }
        let fields = text.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        var result: [Parameter] = []
        var index = 0
        func field(_ offset: Int) -> Int? { index + offset < fields.count ? Int(fields[index + offset]) : nil }
        while index < fields.count {
            let value = fields[index]
            let code = Int(value)
            switch code {
            case let code? where (30...37).contains(code):
                result.append(.color(.foreground, .ansi(UInt8(code - 30))))
            case let code? where (90...97).contains(code):
                result.append(.color(.foreground, .ansi(UInt8(code - 90 + 8))))
            case let code? where (40...47).contains(code):
                result.append(.color(.background, .ansi(UInt8(code - 40))))
            case let code? where (100...107).contains(code):
                result.append(.color(.background, .ansi(UInt8(code - 100 + 8))))
            case 38, 48, 58:
                let layer: Color.Layer = code == 38 ? .foreground : code == 48 ? .background : .underline
                if field(1) == 5, let color = field(2), (0...255).contains(color) {
                    result.append(.color(layer, .ansi256(UInt8(color))))
                    index += 2
                } else if field(1) == 2, let red = field(2), let green = field(3), let blue = field(4),
                          [red, green, blue].allSatisfy({ (0...255).contains($0) }) {
                    result.append(.color(layer, .rgb(red: UInt8(red), green: UInt8(green), blue: UInt8(blue))))
                    index += 4
                } else {
                    result.append(.other(value))
                }
            default:
                result.append(.other(value))
            }
            index += 1
        }
        return result
    }

    /// The escape sequence for parameters; nil for an empty list, which would otherwise reset.
    package static func sequence(_ parameters: [Parameter]) -> String? {
        guard !parameters.isEmpty else { return nil }
        let text = parameters.map { parameter in
            switch parameter {
            case .color(let layer, let color): color.parameters(for: layer)
            case .other(let value): value
            }
        }.joined(separator: ";")
        return "\u{1B}[" + text + "m"
    }
}
