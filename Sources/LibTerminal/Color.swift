/// A terminal color, described at full fidelity. ``ColorProfile`` converts it for terminals that
/// show fewer colors.
public enum Color: Hashable, Sendable {
    /// One of the 16 standard colors: 0–7 normal, 8–15 bright. Terminals map these to their theme.
    case ansi(UInt8)
    /// An index into the xterm 256-color palette.
    case ansi256(UInt8)
    case rgb(red: UInt8, green: UInt8, blue: UInt8)

    /// Parses `#rrggbb`, `rrggbb`, `#rgb`, or `rgb`.
    public init?(hex: String) {
        var digits = Substring(hex)
        if digits.hasPrefix("#") { digits = digits.dropFirst() }
        if digits.count == 3 { digits = Substring(digits.map { "\($0)\($0)" }.joined()) }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self = .rgb(red: UInt8(value >> 16 & 0xFF), green: UInt8(value >> 8 & 0xFF), blue: UInt8(value & 0xFF))
    }

    public static let black = Color.ansi(0)
    public static let red = Color.ansi(1)
    public static let green = Color.ansi(2)
    public static let yellow = Color.ansi(3)
    public static let blue = Color.ansi(4)
    public static let magenta = Color.ansi(5)
    public static let cyan = Color.ansi(6)
    public static let white = Color.ansi(7)
    public static let brightBlack = Color.ansi(8)
    public static let brightRed = Color.ansi(9)
    public static let brightGreen = Color.ansi(10)
    public static let brightYellow = Color.ansi(11)
    public static let brightBlue = Color.ansi(12)
    public static let brightMagenta = Color.ansi(13)
    public static let brightCyan = Color.ansi(14)
    public static let brightWhite = Color.ansi(15)

    /// Where a color applies in an SGR sequence.
    public enum Layer: Hashable, Sendable {
        case foreground, background, underline
    }

    /// The SGR parameters that select this color, e.g. `"31"` or `"38;2;255;0;0"`.
    public func parameters(for layer: Layer) -> String {
        switch (self, layer) {
        case (.ansi(let index), .foreground):
            index % 16 < 8 ? "\(30 + Int(index % 16))" : "\(90 + Int(index % 16) - 8)"
        case (.ansi(let index), .background):
            index % 16 < 8 ? "\(40 + Int(index % 16))" : "\(100 + Int(index % 16) - 8)"
        case (.ansi(let index), .underline):
            "58;5;\(index % 16)"
        case (.ansi256(let index), _):
            "\(layer.extendedParameter);5;\(index)"
        case (.rgb(let red, let green, let blue), _):
            "\(layer.extendedParameter);2;\(red);\(green);\(blue)"
        }
    }

    /// The color's approximate RGB value, using xterm's default palette for indexed colors.
    public var rgbValue: (red: UInt8, green: UInt8, blue: UInt8) {
        switch self {
        case .rgb(let red, let green, let blue):
            return (red, green, blue)
        case .ansi(let index):
            return Self.standardColors[Int(index % 16)]
        case .ansi256(let index):
            switch index {
            case 0..<16:
                return Self.standardColors[Int(index)]
            case 16..<232:
                let cube = Int(index) - 16
                return (Self.cubeLevels[cube / 36], Self.cubeLevels[cube / 6 % 6], Self.cubeLevels[cube % 6])
            default:
                let level = UInt8(8 + (Int(index) - 232) * 10)
                return (level, level, level)
            }
        }
    }

    /// The closest color in the 256-color palette's 6×6×6 cube or 24-step gray ramp.
    public var nearestAnsi256: UInt8 {
        if case .ansi256(let index) = self { return index }
        if case .ansi(let index) = self { return index % 16 }
        let (red, green, blue) = rgbValue
        func nearestLevel(_ value: UInt8) -> Int {
            Self.cubeLevels.indices.min { abs(Int(Self.cubeLevels[$0]) - Int(value)) < abs(Int(Self.cubeLevels[$1]) - Int(value)) }!
        }
        let (r, g, b) = (nearestLevel(red), nearestLevel(green), nearestLevel(blue))
        let cube = UInt8(16 + 36 * r + 6 * g + b)

        let average = (Int(red) + Int(green) + Int(blue)) / 3
        let gray = UInt8(232 + min(23, max(0, (average - 8 + 5) / 10)))

        let target = (red, green, blue)
        return Self.distance(Color.ansi256(gray).rgbValue, target) < Self.distance(Color.ansi256(cube).rgbValue, target) ? gray : cube
    }

    /// The closest of the 16 standard colors, judged by xterm's default palette.
    public var nearestAnsi16: UInt8 {
        if case .ansi(let index) = self { return index % 16 }
        let target = rgbValue
        return UInt8(Self.standardColors.indices.min { Self.distance(Self.standardColors[$0], target) < Self.distance(Self.standardColors[$1], target) }!)
    }

    private static let cubeLevels: [UInt8] = [0, 95, 135, 175, 215, 255]

    /// xterm's default values for the 16 standard colors.
    private static let standardColors: [(UInt8, UInt8, UInt8)] = [
        (0, 0, 0), (205, 0, 0), (0, 205, 0), (205, 205, 0), (0, 0, 238), (205, 0, 205), (0, 205, 205), (229, 229, 229),
        (127, 127, 127), (255, 0, 0), (0, 255, 0), (255, 255, 0), (92, 92, 255), (255, 0, 255), (0, 255, 255), (255, 255, 255),
    ]

    private static func distance(_ a: (UInt8, UInt8, UInt8), _ b: (UInt8, UInt8, UInt8)) -> Int {
        let (dr, dg, db) = (Int(a.0) - Int(b.0), Int(a.1) - Int(b.1), Int(a.2) - Int(b.2))
        return dr * dr + dg * dg + db * db
    }
}

private extension Color.Layer {
    var extendedParameter: Int {
        switch self {
        case .foreground: 38
        case .background: 48
        case .underline: 58
        }
    }
}
