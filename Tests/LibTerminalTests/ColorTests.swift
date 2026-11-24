@testable import LibTerminal
import Testing

private let esc = "\u{1B}"

@Test func colorsProduceSGRParameters() {
    #expect(Color.red.parameters(for: .foreground) == "31")
    #expect(Color.brightRed.parameters(for: .foreground) == "91")
    #expect(Color.blue.parameters(for: .background) == "44")
    #expect(Color.brightWhite.parameters(for: .background) == "107")
    #expect(Color.ansi256(204).parameters(for: .foreground) == "38;5;204")
    #expect(Color.rgb(red: 1, green: 2, blue: 3).parameters(for: .background) == "48;2;1;2;3")
    #expect(Color.rgb(red: 1, green: 2, blue: 3).parameters(for: .underline) == "58;2;1;2;3")
}

@Test func parsesHexColors() {
    #expect(Color(hex: "#ff8800") == .rgb(red: 255, green: 136, blue: 0))
    #expect(Color(hex: "0a0B0c") == .rgb(red: 10, green: 11, blue: 12))
    #expect(Color(hex: "#f80") == .rgb(red: 255, green: 136, blue: 0))
    #expect(Color(hex: "#ff88") == nil)
    #expect(Color(hex: "zzzzzz") == nil)
}

@Test func findsTheNearestPaletteColors() {
    #expect(Color.rgb(red: 255, green: 0, blue: 0).nearestAnsi256 == 196)
    #expect(Color.rgb(red: 0, green: 0, blue: 0).nearestAnsi256 == 16)
    #expect(Color.rgb(red: 128, green: 128, blue: 128).nearestAnsi256 == 244)
    #expect(Color.ansi256(204).nearestAnsi256 == 204)

    #expect(Color.rgb(red: 250, green: 10, blue: 10).nearestAnsi16 == 9)
    #expect(Color.rgb(red: 0, green: 0, blue: 0).nearestAnsi16 == 0)
    #expect(Color.ansi256(196).nearestAnsi16 == 9)
    #expect(Color.ansi256(244).rgbValue == (128, 128, 128))
}

@Test func detectsColorProfiles() {
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-ghostty"], isTTY: true) == .trueColor)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-256color", "COLORTERM": "truecolor"], isTTY: true) == .trueColor)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-256color", "TERM_PROGRAM": "Apple_Terminal"], isTTY: true) == .ansi256)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-256color"], isTTY: true) == .ansi256)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm"], isTTY: true) == .ansi16)
    #expect(ColorProfile.detect(environment: ["TERM": "dumb"], isTTY: true) == .noColor)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-ghostty", "NO_COLOR": "1"], isTTY: true) == .noColor)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-ghostty"], isTTY: false) == .noColor)
    #expect(ColorProfile.detect(environment: ["TERM": "xterm-ghostty", "FORCE_COLOR": "1"], isTTY: false) == .trueColor)
}

@Test func convertsColorsInText() {
    let text = "\(esc)[1;38;2;255;0;0mred\(esc)[0m \(esc)[48;5;196mbg\(esc)[49m"

    #expect(ColorProfile.trueColor.convert(text) == text)
    #expect(ColorProfile.ansi256.convert(text) == "\(esc)[1;38;5;196mred\(esc)[0m \(esc)[48;5;196mbg\(esc)[49m")
    #expect(ColorProfile.ansi16.convert(text) == "\(esc)[1;91mred\(esc)[0m \(esc)[101mbg\(esc)[49m")
    #expect(ColorProfile.noColor.convert(text) == "\(esc)[1mred\(esc)[0m bg\(esc)[49m",
            "Color-only sequences are dropped rather than turned into resets")
    #expect(ColorProfile.ansi16.convert("\(esc)[58;5;3mx") == "x", "Underline colors need 256 colors")
    #expect(ColorProfile.ansi16.convert("\(esc)[mreset\(esc)[2K") == "\(esc)[mreset\(esc)[2K", "Other sequences are untouched")
}

@Test func parsesSGRPieces() {
    #expect(SGR.pieces("a\(esc)[1;38;5;9mb\(esc)[Kc") == [
        .text("a"),
        .sequence([.other("1"), .color(.foreground, .ansi256(9))]),
        .text("b\(esc)[Kc"),
    ])
    #expect(SGR.parameters("38;2;0;0;22") == [.color(.foreground, .rgb(red: 0, green: 0, blue: 22))],
            "Color components aren't mistaken for attribute codes")
    #expect(SGR.parameters("0").first?.isReset == true)
    #expect(SGR.sequence([]) == nil)
}
