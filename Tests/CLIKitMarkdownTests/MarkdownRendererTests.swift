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
