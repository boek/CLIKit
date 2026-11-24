/// A question for the terminal, answered by a ``TerminalReply`` on its input.
///
/// Terminals ignore queries they don't understand, so the runtime follows each one with a device
/// attributes request, which nearly every terminal answers in order. If that answer arrives first,
/// the query went unanswered and the terminal doesn't support it.
public enum TerminalQuery: Hashable, Sendable {
    /// The primary device attributes.
    case deviceAttributes
    /// Whether the kitty graphics protocol works, by asking it to check a 1×1 image.
    case kittyGraphics
    case foregroundColor
    case backgroundColor
    /// Whether a DEC private mode, such as 2026 (synchronized output), is supported.
    case mode(Int)

    /// The image ID used by the kitty graphics query.
    public static let kittyQueryImageID = 31

    public var request: String {
        switch self {
        case .deviceAttributes: ANSI.requestDeviceAttributes
        case .kittyGraphics: "\u{1B}_Gi=\(Self.kittyQueryImageID),s=1,v=1,a=q,t=d,f=24;AAAA\u{1B}\\"
        case .foregroundColor: "\u{1B}]10;?\u{1B}\\"
        case .backgroundColor: "\u{1B}]11;?\u{1B}\\"
        case .mode(let mode): ANSI.requestMode(mode)
        }
    }

    /// Whether `reply` is the answer to this query.
    public func isAnswered(by reply: TerminalReply) -> Bool {
        switch (self, reply) {
        case (.deviceAttributes, .deviceAttributes): true
        case (.kittyGraphics, .kittyGraphics(let imageID, _)): imageID == Self.kittyQueryImageID
        case (.foregroundColor, .color(.foreground, _)): true
        case (.backgroundColor, .color(.background, _)): true
        case (.mode(let mode), .mode(let reported, _)): mode == reported
        default: false
        }
    }
}
