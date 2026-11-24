public import LibTerminal

extension Key {
    /// The bytes a terminal sends for this key, as LibCLI's decoder reads them. Modified special keys
    /// use the xterm `ESC [ 1 ; m X` form; Alt on its own prefixes ESC.
    public var inputSequence: String {
        let modifierCode = 1
            + (modifiers.contains(.shift) ? 1 : 0)
            + (modifiers.contains(.alt) ? 2 : 0)
            + (modifiers.contains(.control) ? 4 : 0)
        let altPrefix = modifiers.contains(.alt) ? "\u{1B}" : ""

        func csi(_ final: String) -> String {
            modifierCode == 1 ? "\u{1B}[" + final : "\u{1B}[1;\(modifierCode)" + final
        }
        func tilde(_ number: Int) -> String {
            modifierCode == 1 ? "\u{1B}[\(number)~" : "\u{1B}[\(number);\(modifierCode)~"
        }

        switch code {
        case .character(let scalar):
            guard modifiers.contains(.control) else { return altPrefix + String(scalar) }
            let value = scalar.value
            let control: UInt32? = switch value {
            case 0x20, 0x40: 0x00 // ctrl+space, ctrl+@
            case 0x61...0x7a: value - 0x60 // ctrl+a … ctrl+z
            case 0x5b...0x5f: value - 0x40 // ctrl+[ … ctrl+_
            default: nil
            }
            guard let control, let byte = Unicode.Scalar(control) else {
                // No control byte exists: use the kitty keyboard protocol form.
                return "\u{1B}[\(value);\(modifierCode)u"
            }
            return altPrefix + String(byte)
        case .enter: return altPrefix + "\r"
        case .tab: return modifiers.contains(.shift) ? "\u{1B}[Z" : altPrefix + "\t"
        case .backspace: return altPrefix + "\u{7F}"
        case .escape: return altPrefix + "\u{1B}"
        case .up: return csi("A")
        case .down: return csi("B")
        case .right: return csi("C")
        case .left: return csi("D")
        case .home: return csi("H")
        case .end: return csi("F")
        case .insert: return tilde(2)
        case .delete: return tilde(3)
        case .pageUp: return tilde(5)
        case .pageDown: return tilde(6)
        case .function(let number):
            switch number {
            case 1...4:
                let final = ["P", "Q", "R", "S"][number - 1]
                return modifierCode == 1 ? "\u{1B}O" + final : csi(final)
            case 5...12:
                return tilde([15, 17, 18, 19, 20, 21, 23, 24][number - 5])
            default:
                return ""
            }
        }
    }
}

extension MouseEvent {
    /// The SGR (1006) sequence a terminal sends for this event.
    public var inputSequence: String {
        var code = switch button {
        case .left: 0
        case .middle: 1
        case .right: 2
        case .none: 3
        case .wheelUp: 64
        case .wheelDown: 65
        case .wheelLeft: 66
        case .wheelRight: 67
        case .backward: 128
        case .forward: 129
        }
        if modifiers.contains(.shift) { code += 4 }
        if modifiers.contains(.alt) { code += 8 }
        if modifiers.contains(.control) { code += 16 }
        if action == .motion { code += 32 }
        return "\u{1B}[<\(code);\(column + 1);\(row + 1)" + (action == .release ? "m" : "M")
    }
}
