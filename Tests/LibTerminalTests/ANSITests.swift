import Testing
import LibTerminal

@Test func measuresDisplayWidthIgnoringEscapes() {
    #expect(ANSI.displayWidth("hello") == 5)
    #expect(ANSI.displayWidth("\u{1B}[1;31mred\u{1B}[0m") == 3)
    #expect(ANSI.displayWidth("\u{1B}]8;;https://example.com\u{07}link\u{1B}]8;;\u{1B}\\") == 4)
    #expect(ANSI.displayWidth("漢字") == 4)
    #expect(ANSI.displayWidth("🙂👍🏽") == 4)
    #expect(ANSI.displayWidth("e\u{301}") == 1)
    #expect(ANSI.displayWidth("🇺🇸") == 2)
}

@Test func measuresASCIIAndMixedTextAlike() {
    // ASCII text takes a byte-by-byte path; it must agree with the character-by-character one.
    #expect(ANSI.displayWidth("tab\there") == 7, "Control characters take no columns")
    #expect(ANSI.displayWidth("del\u{7F}") == 3)
    #expect(ANSI.displayWidth("a\r\nb") == 2)
    #expect(ANSI.displayWidth("\u{1B}Xstring\u{1B}\\after") == 5, "SOS strings end at ST")
    #expect(ANSI.displayWidth("\u{1B}7saved") == 5, "Two-character escapes take no columns")
    #expect(ANSI.displayWidth("unterminated \u{1B}[31") == 13)
    for text in ["plain", "\u{1B}[1mbold\u{1B}[0m", "\u{1B}]2;title\u{07}x"] {
        #expect(ANSI.displayWidth(text + "│") == ANSI.displayWidth(text) + 1, "Same width for \(text.debugDescription) with non-ASCII after it")
    }
}

@Test func truncatesVisibleTextAndKeepsEscapes() {
    #expect(ANSI.truncate("hello", toWidth: 3) == "hel")
    #expect(ANSI.truncate("\u{1B}[31mhello\u{1B}[0m", toWidth: 2) == "\u{1B}[31mhe\u{1B}[0m")
    #expect(ANSI.truncate("a漢b", toWidth: 2) == "a")
    #expect(ANSI.truncate("short", toWidth: 10) == "short")
}

@Test func stripsEscapeSequences() {
    #expect(ANSI.strip("plain") == "plain")
    #expect(ANSI.strip("\u{1B}[1;31mred\u{1B}[0m and \u{1B}[4mline\u{1B}[24m") == "red and line")
    #expect(ANSI.strip("\u{1B}]8;;https://example.com\u{1B}\\link\u{1B}]8;;\u{1B}\\") == "link", "Hyperlinks keep their text")
    #expect(ANSI.strip("漢\u{1B}[2m字\u{1B}[0m") == "漢字")
}

@Test func walksStyledTextBySegment() {
    let segments = ANSI.segments("a\u{1B}[1m漢\u{1B}[0m")
    #expect(segments == [.character("a", width: 1), .escape("\u{1B}[1m"), .character("漢", width: 2), .escape("\u{1B}[0m")])
    var columns = 0
    for case .character(_, let width) in segments { columns += width }
    #expect(columns == 3)
}
