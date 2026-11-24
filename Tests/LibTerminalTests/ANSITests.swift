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

@Test func truncatesVisibleTextAndKeepsEscapes() {
    #expect(ANSI.truncate("hello", toWidth: 3) == "hel")
    #expect(ANSI.truncate("\u{1B}[31mhello\u{1B}[0m", toWidth: 2) == "\u{1B}[31mhe\u{1B}[0m")
    #expect(ANSI.truncate("a漢b", toWidth: 2) == "a")
    #expect(ANSI.truncate("short", toWidth: 10) == "short")
}
