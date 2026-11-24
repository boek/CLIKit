/// Something that arrived on the terminal's input.
public enum InputEvent: Hashable, Sendable {
    case key(Key)
    /// Text pasted while bracketed paste is on, delivered whole. Line breaks are `"\n"`.
    case paste(String)
    case mouse(MouseEvent)
    /// The terminal window gained (true) or lost (false) focus, when focus reporting is on.
    case focus(Bool)
    /// The terminal's answer to a query.
    case reply(TerminalReply)
}

/// A mouse press, release, movement, or wheel turn, in SGR (1006) encoding.
public struct MouseEvent: Hashable, Sendable {
    public enum Action: Hashable, Sendable {
        case press, release, motion
    }

    public enum Button: Hashable, Sendable {
        /// Motion with no button held.
        case none
        case left, middle, right
        case wheelUp, wheelDown, wheelLeft, wheelRight
        case backward, forward
    }

    public var action: Action
    public var button: Button
    /// The cell, counting from 0 at the top-left corner.
    public var column: Int
    public var row: Int
    public var modifiers: Key.Modifiers
    /// The mouse regions under the pointer in the most recently drawn frame, innermost first, as
    /// tagged with LibTUI's `mouseRegion(_:)`. Filled in by the runtime before the event reaches
    /// `update`; empty when nothing tagged is under the pointer.
    public var regions: [RegionID]

    public init(_ action: Action, _ button: Button, column: Int, row: Int, modifiers: Key.Modifiers = [], regions: [RegionID] = []) {
        self.action = action
        self.button = button
        self.column = column
        self.row = row
        self.modifiers = modifiers
        self.regions = regions
    }

    public var isWheel: Bool {
        [.wheelUp, .wheelDown, .wheelLeft, .wheelRight].contains(button)
    }

    /// Whether the pointer is over the region tagged `id`.
    ///
    ///     if event.isOver(Tab.results) { ... }
    public func isOver(_ id: some Hashable & Sendable) -> Bool {
        regions.contains(RegionID(id))
    }

    /// The innermost region under the pointer whose tag is a `T`, for tags that carry a value:
    ///
    ///     if let tab = event.region(Tab.self) { selectedTab = tab }
    public func region<T: Hashable & Sendable>(_ type: T.Type) -> T? {
        regions.lazy.compactMap { $0.value as? T }.first
    }
}

/// The tag of a mouse region: any hashable, sendable value, compared by type and value.
public struct RegionID: Hashable, Sendable, CustomStringConvertible {
    public let value: any Hashable & Sendable

    public init(_ value: some Hashable & Sendable) {
        // Don't wrap a RegionID in another.
        self.value = (value as? RegionID)?.value ?? value
    }

    public static func == (lhs: RegionID, rhs: RegionID) -> Bool {
        AnyHashable(lhs.value) == AnyHashable(rhs.value)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(AnyHashable(value))
    }

    public var description: String { String(describing: value) }
}

/// An answer the terminal sends to a query.
public enum TerminalReply: Hashable, Sendable {
    /// The primary device attributes (`ESC [ ? … c`). Nearly every terminal answers this.
    case deviceAttributes([Int])
    /// A kitty graphics protocol response: `"OK"` or an error such as `"ENOENT:…"`.
    case kittyGraphics(imageID: Int?, message: String)
    /// The default foreground or background color, from `OSC 10`/`OSC 11`.
    case color(ColorSlot, Color)
    /// Whether a DEC private mode is supported and set, from `DECRQM`.
    case mode(Int, ModeState)
    /// Any other reply, as the text between its introducer and terminator.
    case other(String)

    public enum ColorSlot: Hashable, Sendable {
        case foreground, background
    }

    public enum ModeState: Int, Hashable, Sendable {
        case notRecognized = 0, set, reset, permanentlySet, permanentlyReset
    }
}

/// Incrementally decodes terminal input bytes into events. Sequences may be split across reads;
/// call `flush()` when no more input arrives within the escape timeout to resolve a lone ESC.
package struct InputDecoder {
    private var pending: [UInt8] = []

    package init() {}

    package var hasPending: Bool { !pending.isEmpty }

    package mutating func decode(_ bytes: some Sequence<UInt8>) -> [InputEvent] {
        pending.append(contentsOf: bytes)
        return drain(final: false)
    }

    package mutating func flush() -> [InputEvent] {
        drain(final: true)
    }

    private enum Parse {
        case event(InputEvent?, length: Int)
        case incomplete
    }

    private mutating func drain(final: Bool) -> [InputEvent] {
        var events: [InputEvent] = []
        var index = pending.startIndex
        loop: while index < pending.endIndex {
            switch Self.parse(pending[index...], final: final) {
            case .event(let event, let length):
                if let event { events.append(event) }
                index += length
            case .incomplete:
                break loop
            }
        }
        pending.removeFirst(index - pending.startIndex)
        return events
    }

    private static func parse(_ bytes: ArraySlice<UInt8>, final: Bool) -> Parse {
        let byte = bytes[bytes.startIndex]
        switch byte {
        case 0x1b: return parseEscape(bytes, final: final)
        case 0x0d, 0x0a: return .event(.key(.enter), length: 1)
        case 0x09: return .event(.key(.tab), length: 1)
        case 0x08, 0x7f: return .event(.key(.backspace), length: 1)
        case 0x00: return .event(.key(.ctrl(" ")), length: 1)
        case 0x01...0x1a: return .event(.key(.ctrl(Unicode.Scalar(byte + 0x60))), length: 1)
        case 0x1c...0x1f: return .event(.key(.ctrl(Unicode.Scalar(byte + 0x40))), length: 1)
        case 0x20...0x7e: return .event(.key(.character(Unicode.Scalar(byte))), length: 1)
        case 0xc2...0xf4: return parseUTF8(bytes, final: final)
        default: return .event(nil, length: 1)
        }
    }

    private static func parseUTF8(_ bytes: ArraySlice<UInt8>, final: Bool) -> Parse {
        let start = bytes.startIndex
        let first = bytes[start]
        let length = first < 0xe0 ? 2 : first < 0xf0 ? 3 : 4
        let available = bytes.dropFirst().prefix(length - 1)
        if let invalid = available.firstIndex(where: { $0 & 0xc0 != 0x80 }) {
            return .event(nil, length: invalid - start)
        }
        guard available.count == length - 1 else {
            return final ? .event(nil, length: bytes.count) : .incomplete
        }
        let scalar = String(decoding: bytes.prefix(length), as: UTF8.self).unicodeScalars.first
        return .event(scalar.map { .key(.character($0)) }, length: length)
    }

    private static func parseEscape(_ bytes: ArraySlice<UInt8>, final: Bool) -> Parse {
        let start = bytes.startIndex
        guard bytes.count > 1 else { return final ? .event(.key(.escape), length: 1) : .incomplete }
        let introducer = bytes[start + 1]

        switch introducer {
        case 0x5b: // CSI: ESC [ parameters intermediates final
            return parseCSI(bytes, final: final)
        case 0x5d, 0x5f, 0x50: // OSC (]), APC (_), DCS (P): strings ended by ST or, for OSC, BEL
            if let string = parseString(bytes, introducer: introducer) { return string }
            // Replies arrive in one piece; an unterminated one at a timeout is Alt plus the key.
            if !final { return .incomplete }
        case 0x4f: // SS3: ESC O final
            guard bytes.count > 2 else { return final ? .event(.key(.alt("O")), length: 2) : .incomplete }
            return .event(ss3Key(bytes[start + 2]).map(InputEvent.key), length: 3)
        default:
            break
        }

        // ESC followed by another key is that key with Alt held.
        switch parse(bytes.dropFirst(), final: final) {
        case .incomplete: return .incomplete
        case .event(.key(let key), let length): return .event(.key(key.adding(.alt)), length: length + 1)
        case .event(_, let length): return .event(nil, length: length + 1)
        }
    }

    private static func parseCSI(_ bytes: ArraySlice<UInt8>, final: Bool) -> Parse {
        let start = bytes.startIndex
        var index = start + 2
        while index < bytes.endIndex, (0x20...0x3f).contains(bytes[index]) { index += 1 }
        guard index < bytes.endIndex else {
            return final ? .event(.key(.alt("[")), length: 2) : .incomplete
        }
        let terminator = bytes[index]
        guard (0x40...0x7e).contains(terminator) else { return .event(nil, length: index - start) }
        let parameters = String(decoding: bytes[(start + 2)..<index], as: UTF8.self)
        let length = index - start + 1

        switch (parameters.first, terminator) {
        case ("<", 0x4d), ("<", 0x6d): // SGR mouse: ESC [ < button ; column ; row M|m
            return .event(mouse(parameters.dropFirst(), released: terminator == 0x6d).map(InputEvent.mouse), length: length)
        case ("?", 0x63): // Primary device attributes: ESC [ ? attributes c
            return .event(.reply(.deviceAttributes(integers(parameters.dropFirst()))), length: length)
        case ("?", 0x79) where parameters.hasSuffix("$"): // DECRQM report: ESC [ ? mode ; state $ y
            let fields = integers(parameters.dropFirst().dropLast())
            guard fields.count == 2, let state = TerminalReply.ModeState(rawValue: fields[1]) else {
                return .event(.reply(.other(parameters)), length: length)
            }
            return .event(.reply(.mode(fields[0], state)), length: length)
        case (nil, 0x49): return .event(.focus(true), length: length) // ESC [ I
        case (nil, 0x4f): return .event(.focus(false), length: length) // ESC [ O
        default: break
        }

        if parameters == "200", terminator == 0x7e { // Bracketed paste: ESC [ 200 ~ text ESC [ 201 ~
            let end: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e]
            let body = bytes[(start + length)...]
            // Pastes can be long and arrive over several reads, so wait for the end even at a timeout.
            guard let close = body.firstRange(of: end) else { return .incomplete }
            var text = String(decoding: body[..<close.lowerBound], as: UTF8.self)
            if text.contains("\r") { text = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n") }
            return .event(.paste(text), length: close.upperBound - start)
        }
        return .event(csiKey(parameters: parameters, terminator: terminator).map(InputEvent.key), length: length)
    }

    /// An OSC, APC, or DCS string, or nil if its terminator hasn't arrived.
    private static func parseString(_ bytes: ArraySlice<UInt8>, introducer: UInt8) -> Parse? {
        let start = bytes.startIndex
        var index = start + 2
        while index < bytes.endIndex {
            let byte = bytes[index]
            let bell = byte == 0x07 && introducer == 0x5d
            let stringTerminator = byte == 0x1b && index + 1 < bytes.endIndex && bytes[index + 1] == 0x5c
            if bell || stringTerminator {
                let body = String(decoding: bytes[(start + 2)..<index], as: UTF8.self)
                let length = index - start + (bell ? 1 : 2)
                return .event(.reply(reply(introducer: introducer, body: body)), length: length)
            }
            index += 1
        }
        return nil
    }

    private static func reply(introducer: UInt8, body: String) -> TerminalReply {
        if introducer == 0x5f, body.hasPrefix("G") { // Kitty graphics: ESC _ G keys ; message ESC \
            let parts = body.dropFirst().split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            let keys = parts.first.map { $0.split(separator: ",") } ?? []
            let imageID = keys.first { $0.hasPrefix("i=") }.flatMap { Int($0.dropFirst(2)) }
            return .kittyGraphics(imageID: imageID, message: parts.count > 1 ? String(parts[1]) : "")
        }
        if introducer == 0x5d { // OSC 10/11 ; rgb:RRRR/GGGG/BBBB
            let parts = body.split(separator: ";", maxSplits: 1)
            if parts.count == 2, let slot = ["10": TerminalReply.ColorSlot.foreground, "11": .background][String(parts[0])],
               let color = xColor(parts[1]) {
                return .color(slot, color)
            }
        }
        return .other(body)
    }

    /// Parses `rgb:R/G/B` with 1–4 hex digits per component.
    private static func xColor(_ text: Substring) -> Color? {
        guard text.hasPrefix("rgb:") else { return nil }
        let components = text.dropFirst(4).split(separator: "/")
        guard components.count == 3 else { return nil }
        let values = components.compactMap { component -> UInt8? in
            guard (1...4).contains(component.count), let value = UInt32(component, radix: 16) else { return nil }
            let maximum = (UInt32(1) << (4 * UInt32(component.count))) - 1
            return UInt8((value * 255 + maximum / 2) / maximum)
        }
        guard values.count == 3 else { return nil }
        return .rgb(red: values[0], green: values[1], blue: values[2])
    }

    private static func mouse(_ parameters: Substring, released: Bool) -> MouseEvent? {
        let fields = integers(parameters)
        guard fields.count == 3 else { return nil }
        let code = fields[0]
        var modifiers: Key.Modifiers = []
        if code & 4 != 0 { modifiers.insert(.shift) }
        if code & 8 != 0 { modifiers.insert(.alt) }
        if code & 16 != 0 { modifiers.insert(.control) }

        let button: MouseEvent.Button
        if code & 128 != 0 {
            button = code & 3 == 0 ? .backward : code & 3 == 1 ? .forward : .none
        } else if code & 64 != 0 {
            button = [MouseEvent.Button.wheelUp, .wheelDown, .wheelLeft, .wheelRight][code & 3]
        } else {
            button = [MouseEvent.Button.left, .middle, .right, .none][code & 3]
        }
        let action: MouseEvent.Action = released ? .release : code & 32 != 0 ? .motion : .press
        return MouseEvent(action, button, column: max(0, fields[1] - 1), row: max(0, fields[2] - 1), modifiers: modifiers)
    }

    private static func integers(_ text: some StringProtocol) -> [Int] {
        text.split(separator: ";").compactMap { Int($0) }
    }

    private static func ss3Key(_ terminator: UInt8) -> Key? {
        switch terminator {
        case 0x41: .up
        case 0x42: .down
        case 0x43: .right
        case 0x44: .left
        case 0x48: .home
        case 0x46: .end
        case 0x50...0x53: .function(Int(terminator) - 0x50 + 1)
        default: nil
        }
    }

    private static func csiKey(parameters: String, terminator: UInt8) -> Key? {
        let fields = parameters.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) }
        let first = fields.first ?? nil
        let modifiers = fields.count > 1 ? modifiers(from: fields[1]) : []

        let code: Key.Code?
        switch terminator {
        case 0x41: code = .up
        case 0x42: code = .down
        case 0x43: code = .right
        case 0x44: code = .left
        case 0x48: code = .home
        case 0x46: code = .end
        case 0x50...0x53: code = .function(Int(terminator) - 0x50 + 1)
        case 0x5a: return Key(.tab, modifiers: modifiers.union(.shift))
        case 0x7e: // ~
            switch first {
            case 1, 7: code = .home
            case 2: code = .insert
            case 3: code = .delete
            case 4, 8: code = .end
            case 5: code = .pageUp
            case 6: code = .pageDown
            case let n? where (11...15).contains(n): code = .function(n - 10)
            case let n? where (17...21).contains(n): code = .function(n - 11)
            case let n? where (23...24).contains(n): code = .function(n - 12)
            default: code = nil
            }
        case 0x75: // u: CSI codepoint ; modifiers u
            switch first {
            case 9: code = .tab
            case 13: code = .enter
            case 27: code = .escape
            case 127: code = .backspace
            case let n?: code = Unicode.Scalar(UInt32(n)).map(Key.Code.character)
            case nil: code = nil
            }
        default: code = nil
        }
        return code.map { Key($0, modifiers: modifiers) }
    }

    private static func modifiers(from field: Int?) -> Key.Modifiers {
        guard let field, field > 1 else { return [] }
        let bits = field - 1
        var modifiers: Key.Modifiers = []
        if bits & 1 != 0 { modifiers.insert(.shift) }
        if bits & 2 != 0 || bits & 8 != 0 { modifiers.insert(.alt) }
        if bits & 4 != 0 { modifiers.insert(.control) }
        return modifiers
    }
}

/// Decodes only the keys from terminal input, ignoring other events.
package struct KeyDecoder {
    private var decoder = InputDecoder()

    package init() {}

    package var hasPending: Bool { decoder.hasPending }

    package mutating func decode(_ bytes: some Sequence<UInt8>) -> [Key] {
        decoder.decode(bytes).compactMap(\.key)
    }

    package mutating func flush() -> [Key] {
        decoder.flush().compactMap(\.key)
    }
}

extension InputEvent {
    /// The key, if this is a key press.
    public var key: Key? {
        if case .key(let key) = self { key } else { nil }
    }
}
