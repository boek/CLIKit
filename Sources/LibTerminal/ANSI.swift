/// Helpers for text that may contain ANSI escape sequences.
public enum ANSI {
    /// Turns off all colors and text attributes.
    public static let reset = "\u{1B}[0m"
    public static let hideCursor = "\u{1B}[?25l"
    public static let showCursor = "\u{1B}[?25h"
    public static let enterAltScreen = "\u{1B}[?1049h"
    public static let exitAltScreen = "\u{1B}[?1049l"
    public static let clearScreen = "\u{1B}[2J\u{1B}[H"
    public static let eraseLineRight = "\u{1B}[K"
    public static let eraseLine = "\u{1B}[2K"
    public static let eraseBelow = "\u{1B}[J"

    public static let enableBracketedPaste = "\u{1B}[?2004h"
    public static let disableBracketedPaste = "\u{1B}[?2004l"
    public static let enableFocusReporting = "\u{1B}[?1004h"
    public static let disableFocusReporting = "\u{1B}[?1004l"
    /// Turns off every mouse tracking mode and SGR encoding.
    public static let disableMouse = "\u{1B}[?1003l\u{1B}[?1002l\u{1B}[?1000l\u{1B}[?1006l"
    /// Asks for the primary device attributes, which almost every terminal answers.
    public static let requestDeviceAttributes = "\u{1B}[c"

    /// Asks whether a DEC private mode is supported and set (DECRQM).
    public static func requestMode(_ mode: Int) -> String { "\u{1B}[?\(mode)$p" }

    public static func cursorUp(_ count: Int = 1) -> String { count > 0 ? "\u{1B}[\(count)A" : "" }
    public static func setWindowTitle(_ title: String) -> String { "\u{1B}]2;\(title)\u{07}" }

    /// The number of terminal columns the text occupies, ignoring escape sequences.
    public static func displayWidth(_ text: some StringProtocol) -> Int {
        if let width = asciiWidth(text.utf8) { return width }
        var scanner = Scanner()
        var width = 0
        for character in text where scanner.isVisible(character) {
            width += displayWidth(of: character)
        }
        return width
    }

    /// Drops visible characters past `width` columns. Escape sequences are kept so styles still reset.
    public static func truncate(_ text: some StringProtocol, toWidth width: Int) -> String {
        if let textWidth = asciiWidth(text.utf8), textWidth <= width { return String(text) }
        var scanner = Scanner()
        var used = 0
        var result = ""
        var truncated = false
        for character in text {
            guard scanner.isVisible(character) else {
                result.append(character)
                continue
            }
            let characterWidth = displayWidth(of: character)
            if !truncated && used + characterWidth <= width {
                used += characterWidth
                result.append(character)
            } else {
                truncated = true
            }
        }
        return result
    }

    /// A piece of text that may contain escape sequences: a visible character, or the escape
    /// sequences between characters.
    public enum Segment: Hashable, Sendable {
        /// One or more consecutive escape sequences, which take no columns.
        case escape(String)
        /// A visible character and the columns it takes.
        case character(Character, width: Int)
    }

    /// Splits text into visible characters and the escape sequences between them, for walking styled
    /// text column by column:
    ///
    ///     for case .character(let character, let width) in ANSI.segments(line) { ... }
    ///
    /// Escape sequences are CSI sequences such as colors and cursor movement, OSC, DCS, and APC
    /// strings such as titles and hyperlinks, and two-character sequences.
    public static func segments(_ text: some StringProtocol) -> [Segment] {
        var scanner = Scanner()
        var segments: [Segment] = []
        var escape = ""
        for character in text {
            guard scanner.isVisible(character) else {
                escape.append(character)
                continue
            }
            if !escape.isEmpty {
                segments.append(.escape(escape))
                escape = ""
            }
            segments.append(.character(character, width: displayWidth(of: character)))
        }
        if !escape.isEmpty { segments.append(.escape(escape)) }
        return segments
    }

    /// The text without its escape sequences: what a terminal shows, without styles.
    public static func strip(_ text: some StringProtocol) -> String {
        guard text.utf8.contains(0x1B) else { return String(text) }
        var scanner = Scanner()
        return String(text.filter { scanner.isVisible($0) })
    }

    /// Tracks whether characters belong to CSI, OSC, DCS, or two-character escape sequences.
    private struct Scanner {
        private enum State { case text, escape, csi, string, stringEscape }
        private var state = State.text

        mutating func isVisible(_ character: Character) -> Bool {
            switch state {
            case .text:
                if character == "\u{1B}" { state = .escape; return false }
                return true
            case .escape:
                switch character {
                case "[": state = .csi
                case "]", "P", "_", "^", "X": state = .string
                default: state = .text
                }
            case .csi:
                if let value = character.unicodeScalars.first?.value, (0x40...0x7e).contains(value) {
                    state = .text
                }
            case .string:
                if character == "\u{07}" { state = .text } else if character == "\u{1B}" { state = .stringEscape }
            case .stringEscape:
                state = character == "\\" ? .text : .string
            }
            return false
        }
    }

    /// The width of text that's all ASCII, read byte by byte, skipping escape sequences as
    /// ``Scanner`` does; nil if any byte isn't ASCII. Most text is ASCII, and this avoids looking
    /// up Unicode properties for each character.
    private static func asciiWidth(_ bytes: some Collection<UInt8>) -> Int? {
        var width = 0
        var state = AsciiState.text
        for byte in bytes {
            guard byte < 0x80 else { return nil }
            switch state {
            case .text:
                if byte == 0x1B { state = .escape } else if byte >= 0x20 && byte != 0x7F { width += 1 }
            case .escape:
                switch byte {
                case UInt8(ascii: "["): state = .csi
                case UInt8(ascii: "]"), UInt8(ascii: "P"), UInt8(ascii: "_"), UInt8(ascii: "^"), UInt8(ascii: "X"): state = .string
                default: state = .text
                }
            case .csi:
                if (0x40...0x7e).contains(byte) { state = .text }
            case .string:
                if byte == 0x07 { state = .text } else if byte == 0x1B { state = .stringEscape }
            case .stringEscape:
                state = byte == UInt8(ascii: "\\") ? .text : .string
            }
        }
        return width
    }

    private enum AsciiState { case text, escape, csi, string, stringEscape }

    static func displayWidth(of character: Character) -> Int {
        if let ascii = character.asciiValue { return ascii >= 0x20 && ascii != 0x7F ? 1 : 0 }
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return 0 }
        let value = first.value
        if value < 0x20 || (0x7f..<0xa0).contains(value) { return 0 }
        if scalars.contains(where: { $0.value == 0xFE0F }) || first.properties.isEmojiPresentation { return 2 }
        if isWide(value) { return 2 }
        switch first.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format: return 0
        default: return 1
        }
    }

    private static func isWide(_ value: UInt32) -> Bool {
        switch value {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xA000...0xA4CF, 0xA960...0xA97F, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE10...0xFE19,
             0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1B000...0x1B2FF, 0x1F200...0x1F2FF,
             0x20000...0x2FFFD, 0x30000...0x3FFFD:
            true
        default:
            false
        }
    }
}
