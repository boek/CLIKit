import LibTerminal
import LibTUI
import Testing

private let esc = "\u{1B}"

@Test func wrappedTextKeepsItsStyles() {
    let text = Text("bold words").bold() + Text(" plain here")
    let lines = text.wrapped(toWidth: 10)
    #expect(lines.map(\.plainText) == ["bold words", "plain here"])
    #expect(lines[0] == Text("bold words").bold(), "A line of one style is one part")
    #expect(lines[1].render() == "plain here")
    #expect(text.wrapped(toWidth: 40) == [text], "Text that fits is one line, as it was")
}

@Test func wrappingMatchesTextsOwnLayout() {
    let samples: [Text] = [
        Text("the quick brown fox jumps over the lazy dog"),
        Text("a   b") + Text(" cc ddd").italic(),
        Text("abcdefghij klm").underline(),
        Text("日本語の文字 and more"),
        Text("first line\nsecond line is longer").bold() + Text("\ttabbed"),
    ]
    for text in samples {
        // From 2, where every character fits: offered 1, Text lays out double-width characters at 2.
        for width in [2, 3, 4, 5, 7, 10, 16, 80] {
            let laidOut = ANSI.strip(text.render(width: width)).split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).replacing(/\ +$/, with: "") }
            let wrapped = text.wrapped(toWidth: width).map(\.plainText)
            #expect(wrapped == laidOut, "\(text.plainText.debugDescription) at \(width)")
        }
    }
}

@Test func measuringText() {
    let text = Text("ab\n") + Text("漢字x").bold()
    #expect(text.width == 5)
    #expect(text.plainText == "ab\n漢字x")
    #expect(Text("\(esc)[31mred\(esc)[0m").plainText == "red", "Escapes inside the text aren't text")
    #expect(Text("").width == 0)
}

@Test func truncatedTextEndsInTheStyleItWasCutIn() {
    let text = Text("hello ") + Text("world").bold()
    let cut = text.truncated(toWidth: 8)
    #expect(cut == Text("hello ") + Text("w…").bold())
    #expect(text.truncated(toWidth: 20) == text)
    #expect(text.truncated(toWidth: 3, ellipsis: "").plainText == "hel")
    #expect((Text("long line\nok")).truncated(toWidth: 4).plainText == "lon…\nok", "Each line is cut on its own")
}
