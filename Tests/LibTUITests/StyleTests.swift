@testable import LibTUI
import LibTerminal
import Testing

private let esc = "\u{1B}"

/// Removes escape sequences, for checking layout without colors.
private func plain(_ text: String) -> String {
    text.replacing(/\u{1B}\[[0-9;]*m/, with: "")
}

// MARK: Text

@Test func measuresBlocks() {
    #expect(TextBlock.width("ab\n\(esc)[1mabcd\(esc)[0m\n") == 4)
    #expect(TextBlock.height("a\nb\r\nc") == 3)
    #expect(TextBlock.lines("a\tb") == ["a    b"])
}

@Test func truncatesWithAnEllipsis() {
    #expect(TextBlock.truncate("Hello world", toWidth: 8) == "Hello w…")
    #expect(TextBlock.truncate("Hello", toWidth: 5) == "Hello")
    #expect(TextBlock.truncate("Hello", toWidth: 3, ellipsis: "") == "Hel")
    #expect(TextBlock.truncate("\(esc)[1mHello\(esc)[0m", toWidth: 3) == "\(esc)[1mHe\(esc)[0m…")
}

@Test func padsToAlignment() {
    #expect(TextBlock.pad("ab", toWidth: 5) == "ab   ")
    #expect(TextBlock.pad("ab", toWidth: 5, alignment: .trailing) == "   ab")
    #expect(TextBlock.pad("ab", toWidth: 5, alignment: .center) == " ab  ")
    #expect(TextBlock.pad("abcdef", toWidth: 5) == "abcdef")
}

@Test func wrapsAtSpacesAndSplitsLongWords() {
    #expect(TextBlock.wrap("the quick brown fox", toWidth: 10) == ["the quick", "brown fox"])
    #expect(TextBlock.wrap("short", toWidth: 10) == ["short"])
    #expect(TextBlock.wrap("abcdefghij klm", toWidth: 4) == ["abcd", "efgh", "ij", "klm"])
    #expect(TextBlock.wrap("a   b", toWidth: 2) == ["a", "b"], "Spaces at a break are dropped")
    #expect(TextBlock.wrap("日本語の文字", toWidth: 5) == ["日本", "語の", "文字"], "Wide characters count as two columns")
}

@Test func wrappedLinesCarryTheirStyles() {
    let lines = TextBlock.wrap("\(esc)[1mbold words here\(esc)[0m after", toWidth: 10)

    #expect(lines.map(plain) == ["bold words", "here after"])
    #expect(lines[0] == "\(esc)[1mbold words\(esc)[0m", "Active styles reset at the end of the line")
    #expect(lines[1] == "\(esc)[1mhere\(esc)[0m after", "…and resume on the next")
}

// MARK: Style

@Test func rendersTextAttributesAndColors() {
    #expect(Style().render("hi") == "hi")
    #expect(Style().bold().render("hi") == "\(esc)[1mhi\(esc)[0m")
    #expect(Style().foregroundColor(.ansi256(204)).background(.rgb(red: 1, green: 2, blue: 3)).italic().render("hi")
        == "\(esc)[3;38;5;204;48;2;1;2;3mhi\(esc)[0m")
    #expect(Style().foregroundColor(.red).bold().bold(false).render("x") == "\(esc)[31mx\(esc)[0m")
    #expect(Style().faint()("a\nb") == "\(esc)[2ma\(esc)[0m\n\(esc)[2mb\(esc)[0m", "Each line is styled on its own")
}

@Test func nestedStylesRestoreTheOuterStyle() {
    let inner = Style().foregroundColor(.red).render("red")
    let outer = Style().reverse().foregroundColor(.blue).render("a " + inner + " b")

    #expect(outer == "\(esc)[7;34ma \(esc)[31mred\(esc)[0m\(esc)[7;34m b\(esc)[0m",
            "The inner reset is followed by the outer style again")
    // Targeted resets restore only what they turned off.
    let partial = Style().bold().foregroundColor(.blue).render("x\(esc)[22my\(esc)[39mz")
    #expect(partial == "\(esc)[1;34mx\(esc)[22m\(esc)[1my\(esc)[39m\(esc)[34mz\(esc)[0m")
}

@Test func stylesOnlyColorAndNeverPad() {
    #expect(Style().bold()("ab\nc") == "\(esc)[1mab\(esc)[0m\n\(esc)[1mc\(esc)[0m", "Lines keep their own widths")
    #expect(Style()("a\tb\n") == "a\tb\n", "A plain style leaves text as it is")
}

@Test func addingStylesLayersAttributesAndColors() {
    let base = Style().bold().foregroundColor(.red).background(.blue)
    #expect(base.adding(Style().italic().foregroundColor(.green)) == Style().bold().italic().foregroundColor(.green).background(.blue))
    #expect(base.adding(Style()) == base)
}

// MARK: Slicing

@Test func slicesKeepTheStylesInEffectAndReset() {
    let line = "ab\(esc)[1mcd\(esc)[31mef\(esc)[0mgh"
    #expect(TextBlock.slice(line, from: 0, to: 2) == "ab", "No styles, no reset")
    #expect(TextBlock.slice(line, from: 3, to: 5) == "\(esc)[1md\(esc)[31me\(esc)[0m", "Starts with the style at the cut")
    #expect(TextBlock.slice(line, from: 5, to: 8) == "\(esc)[1m\(esc)[31mf\(esc)[0mgh", "A reset inside the slice is kept")
    #expect(TextBlock.slice(line, from: 6, to: 20) == "gh", "Narrower only when the line is")
    #expect(TextBlock.slice(line, from: 4, to: 4).isEmpty)
}

@Test func slicesReplaceCutWideCharactersWithSpaces() {
    #expect(TextBlock.slice("漢字漢", from: 1, to: 5) == " 字 ")
    #expect(TextBlock.slice("漢字漢", from: 2, to: 4) == "字")
    #expect(ANSI.displayWidth(TextBlock.slice("a漢b", from: 0, to: 2)) == 2)
}
