import CLIKitMarkdown
import LibTerminal
import LibTUI
import Testing

/// The rendered lines without styles, trailing spaces trimmed.
private func plain(_ markdown: String, width: Int) -> [String] {
    MarkdownRenderer().render(markdown, width: width).map {
        String($0.plainText.reversed().drop { $0 == " " }.reversed())
    }
}

private let sample = """
# Wednesday

Slept well. Coffee at **Heart**, then *a long* walk with `the dog`.

## Tasks

- [ ] Call the bank about the card
- [x] Finish the plan
  - [ ] Nested follow-up
- Plain bullet

1. First
2. Second

> Do things because *you* want to.

```swift
let journal = Journal()
```

---

| Habit | Done |
| --- | :---: |
| Read | x |
| Exercise | - |
"""

@Test func rendersEveryBlock() {
    let lines = plain(sample, width: 60)
    #expect(lines.contains(" Wednesday"))
    #expect(lines.contains("Slept well. Coffee at Heart, then a long walk with the dog."))
    #expect(lines.contains("## Tasks"))
    #expect(lines.contains("[ ] Call the bank about the card"))
    #expect(lines.contains("[x] Finish the plan"))
    #expect(lines.contains("    [ ] Nested follow-up"))
    #expect(lines.contains("• Plain bullet"))
    #expect(lines.contains("1. First"))
    #expect(lines.contains("│ Do things because you want to."))
    #expect(lines.contains("│ let journal = Journal()"))
    #expect(lines.contains(String(repeating: "─", count: 60)))
    #expect(lines.contains("│ Habit    │ Done │"))
    #expect(lines.contains("│ Exercise │  -   │"))
}

@Test(arguments: [20, 40, 80])
func linesFitTheWidth(width: Int) {
    for line in MarkdownRenderer().render(sample, width: width) {
        #expect(line.width <= width, "\(line.plainText.debugDescription) is wider than \(width)")
    }
}

@Test func wrapsListItemsUnderTheirText() {
    #expect(plain("- [ ] one two three four five six seven", width: 16) == ["[ ] one two", "    three four", "    five six", "    seven"])
}

@Test func wrapsWideCharacters() {
    let lines = plain("日本語の文章を折り返すテストです", width: 12)
    #expect(lines.allSatisfy { ANSI.displayWidth($0) <= 12 })
    #expect(lines.joined() == "日本語の文章を折り返すテストです")
}

@Test func checkboxesInsideCodeArentTasks() {
    #expect(plain("```\n- [ ] not a task\n```", width: 40) == ["│ - [ ] not a task"])
}

@Test func linesAreStyledTextWithoutEscapes() {
    let line = MarkdownRenderer().render("**bold** and *it*", width: 40)[0]
    #expect(line == Text("bold").bold() + Text(" and ") + Text("it").italic())
    #expect(!line.plainText.contains("\u{1B}"))
}

@Test func styleInheritsIntoNestedMarkup() {
    var theme = MarkdownTheme()
    theme.link = Style().underline()
    theme.quoteBar = Style()
    let line = MarkdownRenderer(theme: theme).render("> see [**this**](#top)", width: 40)[0]
    #expect(line == Text("│ ") + Text("see ").italic() + Text("this").italic().underline().bold(),
            "A bold link in a quote is italic, underlined, and bold")
}

// MARK: Wikilinks

private let link = MarkdownTheme().wikiLink

@Test(arguments: [
    ("[[November 25, 2026]]", "November 25, 2026"),
    ("[[Projects/Bujo]]", "Projects/Bujo"),
    ("[[Bujo|the journal]]", "the journal"),
    ("[[Bujo#Plan]]", "Bujo#Plan"),
    ("[[Bujo#Plan|plan]]", "plan"),
])
func drawsWikiLinksWithoutBrackets(source: String, shown: String) {
    let line = MarkdownRenderer().render("see \(source) now", width: 60)[0]
    #expect(line == Text("see ") + Text(shown).style(link) + Text(" now"))
}

@Test(arguments: ["`[[x]]`", "[[]]", "[[|x]]", "[[x", "[[a *b*]]", "[[a\nb]]"])
func leavesNonLinksLiteral(source: String) {
    var literal = MarkdownRenderer()
    literal.parsesWikiLinks = false
    #expect(MarkdownRenderer().render(source, width: 60) == literal.render(source, width: 60))
    #expect(plain(source, width: 60).joined(separator: " ").contains("[["))
}

@Test func codeBlocksKeepWikiLinks() {
    #expect(plain("```\n[[x]]\n```", width: 40) == ["│ [[x]]"])
}

@Test func findsSeveralLinksAndKeepsTheBangOfAnEmbed() {
    #expect(plain("[[a]] and [[b]], ![[c.png]], [[d", width: 60) == ["a and b, !c.png, [[d"])
    #expect(plain("[[x [[y]]", width: 60) == ["[[x y"])
}

@Test func wikiLinksInheritTheirSurroundings() {
    var theme = MarkdownTheme()
    theme.quoteBar = Style()
    theme.doneTask = Style()
    theme.doneText = Style().strikethrough()
    let renderer = MarkdownRenderer(theme: theme)
    #expect(renderer.render("> [[Page]]", width: 40)[0] == Text("│ ") + Text("Page").italic().style(link))
    #expect(renderer.render("- [x] [[Page]]", width: 40)[0] == Text("[x]") + Text(" ") + Text("Page").strikethrough().style(link))
    #expect(renderer.render("## [[Page]]", width: 40)[0] == Text("## ").style(theme.heading2) + Text("Page").style(theme.heading2.adding(link)))
}

@Test func longAliasesWrapWithEveryPieceStyled() {
    let lines = MarkdownRenderer().render("[[Page|one two three four five six]]", width: 10)
    #expect(lines.map(\.plainText) == ["one two", "three four", "five six"])
    for line in lines {
        #expect(line.width <= 10)
        #expect(line == Text(line.plainText).style(link))
    }
}

@Test func wikiLinksCanBeTurnedOff() {
    var renderer = MarkdownRenderer()
    renderer.parsesWikiLinks = false
    #expect(renderer.render("[[Page|alias]]", width: 40) == [Text("[[Page|alias]]")])
}
