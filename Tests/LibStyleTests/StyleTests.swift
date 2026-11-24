import LibStyle
import LibTerminal
import Testing

private let esc = "\u{1B}"

/// Removes escape sequences, for checking layout without colors.
private func plain(_ text: String) -> String {
    text.replacing(/\u{1B}\[[0-9;]*m/, with: "")
}

private func plainLines(_ text: String) -> [String] {
    plain(text).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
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

@Test func widthAlignsAndOverflows() {
    #expect(Style().width(6).render("ab") == "ab    ")
    #expect(Style().width(6).align(.trailing).render("ab") == "    ab")
    #expect(Style().width(6).align(.center).render("ab\nabcd") == "  ab  \n abcd ")
    #expect(Style().width(5).render("one two three") == "one  \ntwo  \nthree")
    #expect(Style().width(5).overflow(.truncate()).render("one two three") == "one …")
    #expect(Style().width(5).overflow(.truncate(ellipsis: "")).render("one two three") == "one t")
}

@Test func heightAlignsVertically() {
    #expect(Style().height(3).render("a") == "a\n \n ")
    #expect(Style().height(3).align(vertical: .bottom).render("a") == " \n \na")
    #expect(Style().height(3).align(vertical: .center).render("a") == " \na\n ")
    #expect(Style().height(2).render("a\nb\nc") == "a\nb")
}

@Test func paddingUsesTheBackground() {
    #expect(Style().padding(horizontal: 2, vertical: 1).render("ab") == "      \n  ab  \n      ")
    #expect(Style().padding(leading: 1).width(4).render("ab") == " ab ", "Width includes padding")

    let filled = Style().background(.blue).padding(horizontal: 1).render("x")
    #expect(filled == "\(esc)[44m \(esc)[0m\(esc)[44mx\(esc)[0m\(esc)[44m \(esc)[0m")
}

@Test func drawsBordersAroundPadding() {
    let box = Style().border(.rounded).padding(horizontal: 1).render("hi\nthere")
    #expect(plainLines(box) == ["╭───────╮", "│ hi    │", "│ there │", "╰───────╯"])

    let lines = Style().border(.normal, sides: .horizontal).render("ab")
    #expect(lines == "──\nab\n──")

    let colored = Style().border(.ascii, color: .green).render("x")
    #expect(colored.hasPrefix("\(esc)[32m+-+\(esc)[0m"))
}

@Test func marginsAreUnstyled() {
    let block = Style().background(.red).margin(horizontal: 2, vertical: 1).render("x")
    #expect(block == "     \n  \(esc)[41mx\(esc)[0m  \n     ")
}

@Test func maxWidthAndHeightClipTheFinishedBlock() {
    let box = Style().border(.normal).maxWidth(3).maxHeight(2).render("hello")
    #expect(plainLines(box) == ["┌──", "│he"])
}

// MARK: Layout

@Test func joinsBlocksHorizontally() {
    #expect(Layout.horizontal("a\nb\nc", "xy") == "axy\nb  \nc  ")
    #expect(Layout.horizontal(alignment: .bottom, "a\nb\nc", "xy") == "a  \nb  \ncxy")
    #expect(Layout.horizontal(alignment: .center, spacing: 1, "a\nb\nc", "x") == "a  \nb x\nc  ")
    #expect(Layout.horizontal([String]()) == "")

    let styled = Layout.horizontal(Style().bold().render("ab\nc"), "!")
    #expect(plainLines(styled) == ["ab!", "c  "])
}

@Test func stacksBlocksVertically() {
    #expect(Layout.vertical("ab", "c") == "ab\nc")
    #expect(Layout.vertical(spacing: 1, "ab", "c") == "ab\n\nc")
    #expect(Layout.vertical(alignment: .trailing, "abc", "d") == "abc\n  d")
    #expect(Layout.vertical(alignment: .center, "abcd", "ab") == "abcd\n ab ")
}

@Test func placesBlocksInABox() {
    #expect(Layout.place("ab", width: 4, height: 3, alignment: .center, vertical: .center) == "    \n ab \n    ")
    #expect(Layout.place("abcdef\n1\n2\n3", width: 3, height: 2) == "abc\n1  ")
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
