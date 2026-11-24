/// How many colors a terminal can show, from none to 24-bit.
public enum ColorProfile: Int, Comparable, Hashable, Sendable {
    case noColor
    case ansi16
    case ansi256
    case trueColor

    public static func < (lhs: ColorProfile, rhs: ColorProfile) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Guesses the profile from the environment. Output that isn't a terminal gets no color unless
    /// `FORCE_COLOR` or `CLICOLOR_FORCE` is set; `NO_COLOR` always turns color off.
    public static func detect(environment: [String: String], isTTY: Bool) -> ColorProfile {
        if let noColor = environment["NO_COLOR"], !noColor.isEmpty { return .noColor }
        let forced = [environment["FORCE_COLOR"], environment["CLICOLOR_FORCE"]].contains { $0 != nil && $0 != "0" && $0 != "" }
        guard isTTY || forced else { return .noColor }

        let term = environment["TERM"] ?? ""
        if term == "dumb" { return forced ? .ansi16 : .noColor }
        let colorTerm = environment["COLORTERM"]?.lowercased() ?? ""
        if colorTerm == "truecolor" || colorTerm == "24bit" { return .trueColor }
        if ["kitty", "ghostty", "alacritty", "wezterm", "foot", "-direct"].contains(where: term.contains) { return .trueColor }
        switch environment["TERM_PROGRAM"] {
        case "iTerm.app", "WezTerm", "vscode", "ghostty", "Hyper": return .trueColor
        case "Apple_Terminal": return .ansi256
        default: break
        }
        if term.contains("256color") { return .ansi256 }
        return .ansi16
    }

    /// The color as this profile can show it, or nil if it can't show colors.
    public func convert(_ color: Color) -> Color? {
        switch self {
        case .trueColor: color
        case .ansi256: if case .rgb = color { .ansi256(color.nearestAnsi256) } else { color }
        case .ansi16: .ansi(color.nearestAnsi16)
        case .noColor: nil
        }
    }

    /// Rewrites the colors in text's SGR sequences for this profile, leaving other attributes alone.
    /// True color text is returned unchanged.
    public func convert(_ text: String) -> String {
        guard self != .trueColor, text.contains("\u{1B}[") else { return text }
        var result = ""
        for piece in SGR.pieces(text) {
            switch piece {
            case .text(let text):
                result += text
            case .sequence(let parameters):
                guard !parameters.isEmpty else {
                    result += "\u{1B}[m"
                    continue
                }
                let converted = parameters.compactMap { parameter -> SGR.Parameter? in
                    guard case .color(let layer, let color) = parameter else { return parameter }
                    // Few 16-color terminals support underline colors.
                    if layer == .underline && self < .ansi256 { return nil }
                    return convert(color).map { .color(layer, $0) }
                }
                // Dropping every parameter would leave `ESC[m`, which resets; drop the sequence instead.
                result += SGR.sequence(converted) ?? ""
            }
        }
        return result
    }
}
