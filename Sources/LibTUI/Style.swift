public import LibTerminal

/// Colors and attributes for text. Styles are values; each modifier returns a changed copy, and a
/// style can be called like a function to style text.
///
///     let title = Style().bold().foregroundColor(.ansi256(204))
///     title("Now Playing")
///
/// A style only colors text. Size, padding, borders, and alignment belong to views: use
/// ``View/padding(_:_:)``, ``View/frame(width:height:alignment:)``, and
/// ``View/border(_:sides:color:)``. Apply a style to a view with ``View/style(_:)``, or to text
/// with ``Text/style(_:)``.
///
/// Every styled line is self-contained, starting its own styles and resetting at the end, so lines
/// can be drawn, joined, and redrawn independently. Styled text nested inside another style keeps
/// the outer style around it: when the inner text resets an attribute, the outer one is restored.
///
/// Colors are written at full fidelity; the app's renderer converts them for the terminal.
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

    private(set) var textColor: Color?
    private(set) var fillColor: Color?
    private(set) var attributes: Attributes = []

    public init() {}

    public func foregroundColor(_ color: Color?) -> Style { with { $0.textColor = color } }
    public func background(_ color: Color?) -> Style { with { $0.fillColor = color } }
    public func bold(_ on: Bool = true) -> Style { attribute(.bold, on) }
    public func faint(_ on: Bool = true) -> Style { attribute(.faint, on) }
    public func italic(_ on: Bool = true) -> Style { attribute(.italic, on) }
    public func underline(_ on: Bool = true) -> Style { attribute(.underline, on) }
    public func reverse(_ on: Bool = true) -> Style { attribute(.reverse, on) }
    public func strikethrough(_ on: Bool = true) -> Style { attribute(.strikethrough, on) }

    /// This style with `other` on top: its attributes are added, and its colors replace these.
    public func adding(_ other: Style) -> Style {
        with {
            $0.attributes.formUnion(other.attributes)
            $0.textColor = other.textColor ?? textColor
            $0.fillColor = other.fillColor ?? fillColor
        }
    }

    // MARK: Rendering

    public func callAsFunction(_ text: String) -> String { render(text) }

    /// The text with this style applied to each line on its own. Nothing is padded or measured.
    public func render(_ text: String) -> String {
        guard !parameters.isEmpty else { return text }
        guard text.utf8.contains(UInt8(ascii: "\n")) else { return styled(text) }
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { styled(String($0)) }
            .joined(separator: "\n")
    }

    /// Applies the style to one line, without looking for line breaks.
    func renderLine(_ line: String) -> String {
        styled(line)
    }

    /// The SGR sequence that sets `color` as the foreground, or nil for no color.
    static func foregroundSequence(_ color: Color?) -> String? {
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
}
