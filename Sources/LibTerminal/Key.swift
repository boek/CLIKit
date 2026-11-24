/// A key press decoded from terminal input.
///
/// `description` uses Bubble Tea's names, e.g. `"q"`, `"ctrl+c"`, `"alt+enter"`, `"shift+tab"`, `"up"`.
public struct Key: Hashable, Sendable, CustomStringConvertible {
    public enum Code: Hashable, Sendable {
        case character(Unicode.Scalar)
        case enter, tab, backspace, escape
        case up, down, left, right
        case home, end, pageUp, pageDown, insert, delete
        case function(Int)
    }

    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let shift = Modifiers(rawValue: 1 << 0)
        public static let alt = Modifiers(rawValue: 1 << 1)
        public static let control = Modifiers(rawValue: 1 << 2)
    }

    public var code: Code
    public var modifiers: Modifiers

    public init(_ code: Code, modifiers: Modifiers = []) {
        self.code = code
        self.modifiers = modifiers
    }

    public static func character(_ scalar: Unicode.Scalar) -> Key { Key(.character(scalar)) }
    /// A control chord. Letters are normalized to lowercase, so `.ctrl("c")` matches Ctrl-C.
    public static func ctrl(_ scalar: Unicode.Scalar) -> Key {
        Key(.character(Unicode.Scalar(String(scalar).lowercased()) ?? scalar), modifiers: .control)
    }
    public static func alt(_ scalar: Unicode.Scalar) -> Key { Key(.character(scalar), modifiers: .alt) }
    public static func function(_ number: Int) -> Key { Key(.function(number)) }

    public static let enter = Key(.enter)
    public static let tab = Key(.tab)
    public static let backspace = Key(.backspace)
    public static let escape = Key(.escape)
    public static let up = Key(.up)
    public static let down = Key(.down)
    public static let left = Key(.left)
    public static let right = Key(.right)
    public static let home = Key(.home)
    public static let end = Key(.end)
    public static let pageUp = Key(.pageUp)
    public static let pageDown = Key(.pageDown)
    public static let insert = Key(.insert)
    public static let delete = Key(.delete)

    /// The printable character this key inserts, if any.
    public var character: Unicode.Scalar? {
        guard case .character(let scalar) = code, modifiers.isDisjoint(with: [.control, .alt]) else { return nil }
        return scalar
    }

    public var description: String {
        var name = ""
        if modifiers.contains(.alt) { name += "alt+" }
        if modifiers.contains(.control) { name += "ctrl+" }
        if modifiers.contains(.shift) { name += "shift+" }
        switch code {
        case .character(" ") where modifiers.contains(.control): name += "@"
        case .character(let scalar): name += String(scalar)
        case .enter: name += "enter"
        case .tab: name += "tab"
        case .backspace: name += "backspace"
        case .escape: name += "esc"
        case .up: name += "up"
        case .down: name += "down"
        case .left: name += "left"
        case .right: name += "right"
        case .home: name += "home"
        case .end: name += "end"
        case .pageUp: name += "pgup"
        case .pageDown: name += "pgdown"
        case .insert: name += "insert"
        case .delete: name += "delete"
        case .function(let number): name += "f\(number)"
        }
        return name
    }

    func adding(_ extra: Modifiers) -> Key {
        Key(code, modifiers: modifiers.union(extra))
    }
}
