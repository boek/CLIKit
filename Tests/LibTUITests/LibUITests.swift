import Foundation
import LibStyle
import LibTerminal
import LibTUI
import Testing

private let esc = "\u{1B}"

private func plain(_ text: String) -> String {
    text.replacing(/\u{1B}\[[0-9;]*m/, with: "")
}

// MARK: Text

@Test func textTakesTheSpaceItNeedsAndWraps() {
    #expect(Text("hello").render() == "hello")
    #expect(Text("hello world").render(width: 5) == "hello\nworld")
    #expect(Text("hello world").render(width: 20) == "hello world", "Offered more, text stays its own width")
    #expect(Text("abcdefgh").render(width: 3) == "abc\ndef\ngh ", "Long words are split")
    #expect(Text("two\nlines").render() == "two  \nlines")
    #expect(VStack { Text("a"); Text(""); Text("b") }.render() == "a\n \nb", "Empty text is a blank line")
    #expect(VStack(alignment: .leading) { Text("one"); Text("two"); Text("three") }.frame(height: 2, alignment: .topLeading).render()
        == "one  \ntwo  ", "Too little room keeps the first lines and clips the rest")
}

@Test func textTruncatesWhenLimited() {
    #expect(Text("one two three").lineLimit(1).render(width: 7) == "one tw…")
    #expect(Text("one two three").render(width: 3, height: 2) == "one\ntw…")
    #expect(Text("one two").lineLimit(1).render() == "one two", "Fits, so nothing is cut")
    #expect(Text("Hello wonderful").lineLimit(1).render(width: 10) == "Hello won…", "Cut by character, not at a word")
}

@Test func textStylesRunsAndJoinsThem() {
    #expect(Text("hi").bold().render() == "\(esc)[1mhi\(esc)[0m")
    #expect((Text("a").bold() + Text("b")).render() == "\(esc)[1ma\(esc)[0mb")
    #expect(Text("x").foregroundColor(.ansi256(204)).render() == "\(esc)[38;5;204mx\(esc)[0m")
    #expect(Text("a b c").multilineTextAlignment(.trailing).render(width: 3) == "a b\n  c")
}

// MARK: Stacks

@Test func vStacksCenterByDefaultAndAlign() {
    #expect(VStack { Text("a"); Text("bbb") }.render() == " a \nbbb")
    #expect(VStack(alignment: .leading) { Text("a"); Text("bbb") }.render() == "a  \nbbb")
    #expect(VStack(alignment: .trailing) { Text("a"); Text("bbb") }.render() == "  a\nbbb")
    #expect(VStack(spacing: 1) { Text("a"); Text("b") }.render() == "a\n \nb")
}

@Test func hStacksPlaceSideBySide() {
    #expect(HStack { Text("a"); Text("bb") }.render() == "abb")
    #expect(HStack(spacing: 1) { Text("a"); Text("bb") }.render() == "a bb")
    #expect(HStack(alignment: .top) { Text("a\nb"); Text("c") }.render() == "ac\nb ")
    #expect(HStack(alignment: .bottom) { Text("a\nb"); Text("c") }.render() == "a \nbc")
}

@Test func spacersPushViewsApart() {
    #expect(HStack { Text("a"); Spacer(); Text("b") }.render(width: 5) == "a   b")
    #expect(VStack { Text("top"); Spacer(); Text("end") }.render(width: 3, height: 4) == "top\n   \n   \nend")
    #expect(VStack { Text("top"); Spacer(); Text("end") }.render() == "top\nend", "With no height to fill, spacers collapse")
    #expect(HStack { Text("a"); Spacer(minLength: 2); Text("b") }.render() == "a  b")
}

@Test func stacksShareSpaceRigidViewsFirst() {
    // Equally flexible children split the width.
    #expect(HStack { Text("aaaa"); Text("bbbb") }.render(width: 6) == "aaabbb\na  b  ")
    // The short, less flexible text keeps its size; the long one wraps into the rest.
    #expect(HStack(alignment: .top) { Text("hi"); Text("a long sentence here") }.render(width: 12) == "hia long  \n  sentence\n  here    ")
    // Short of room, a spacer keeps its minimum and the title gets everything else.
    #expect(HStack { Text("a long title").lineLimit(1); Spacer(minLength: 2); Text("12") }.render(width: 10) == "a lon…  12", "The title continues, so it ends in an ellipsis")
    // Exactly enough room: everyone gets their ideal size and the spacer gets nothing.
    #expect(VStack { Text("top"); Spacer(); Text("end") }.render(width: 3, height: 2) == "top\nend")
}

@Test func dividersSpanTheirStack() {
    #expect(VStack { Text("a"); Divider(); Text("b") }.render(width: 3) == " a \n───\n b ")
}

// MARK: Modifiers

@Test func framesSizeAndAlign() {
    #expect(Text("hi").frame(width: 6).render() == "  hi  ")
    #expect(Text("hi").frame(width: 6, alignment: .leading).render() == "hi    ")
    #expect(Text("hi").frame(height: 3).render() == "  \nhi\n  ")
    #expect(Text("hi").frame(maxWidth: .max).render(width: 10) == "    hi    ")
    #expect(Text("hi").frame(maxWidth: .max, alignment: .leading).render(width: 10) == "hi        ")
    #expect(Text("hi").frame(maxWidth: .max).render() == "hi", "Nothing offered, so nothing to fill")
    #expect(Text("hi").frame(minWidth: 4).render() == " hi ")
    #expect(Text("hello world").frame(width: 5).render() == "hello\nworld", "Content is offered the frame's width")
}

@Test func paddingAddsSpace() {
    #expect(Text("hi").padding().render() == "    \n hi \n    ")
    #expect(Text("hi").padding(.horizontal, 2).render() == "  hi  ")
    #expect(Text("hi").padding(.leading, 1).render() == " hi")
    #expect(Text("hello world").padding(.horizontal, 1).render(width: 7) == " hello \n world ", "Padding comes out of the offered width")
}

@Test func bordersDrawAroundContent() {
    #expect(Text("hi").border().render() == "╭──╮\n│hi│\n╰──╯")
    #expect(Text("hi").padding(.horizontal, 1).border(.normal).render() == "┌────┐\n│ hi │\n└────┘")
    #expect(Text("hello world").border().render(width: 7) == "╭─────╮\n│hello│\n│world│\n╰─────╯")
    #expect(Text("hi").border(.normal, sides: .horizontal).render() == "──\nhi\n──")
}

@Test func bordersDrawOnlyTheirSides() {
    let text = Text("hi\nthere").frame(width: 5, alignment: .leading)
    #expect(text.border().render() == "╭─────╮\n│hi   │\n│there│\n╰─────╯")
    #expect(text.border(.thick, sides: [.top, .leading]).render() == "┏━━━━━\n┃hi   \n┃there")
    #expect(text.border(.ascii, sides: .vertical).render() == "|hi   |\n|there|")
    let red = "\u{1B}[31m", reset = "\u{1B}[0m"
    #expect(text.border(.ascii, sides: .vertical, color: .red).render()
        == "\(red)|\(reset)hi   \(red)|\(reset)\n\(red)|\(reset)there\(red)|\(reset)")
}

@Test func bordersOfWideCharactersFitTheirFrame() {
    let wide = Border(top: "＝", bottom: "＝", leading: "｜", trailing: "｜",
                      topLeading: "＋", topTrailing: "＋", bottomLeading: "＋", bottomTrailing: "＋")
    let lines = Text("abc").border(wide).frame(width: 5, height: 3).render().split(separator: "\n")
    #expect(lines.count == 3)
    #expect(lines.allSatisfy { ANSI.displayWidth($0) == 5 }, "Borders wider than the layout assumes are cut to the frame")
}

@Test func bordersShorterThanTheirEdgesKeepTheEdges() {
    #expect(Text("hi").border().frame(height: 2).render() == "╭──╮\n╰──╯")
}

/// Every line a view draws is exactly as wide as the view, which containers rely on to place lines
/// without measuring them, even when content overflows what it's offered.
@Test func overflowingContentStillFillsItsSizeExactly() {
    let cases: [(String, any View, Int, Int)] = [
        ("padding wider than the frame", "hi".padding(.horizontal, 3).frame(width: 4, height: 1), 4, 1),
        ("fixed frame wider than the stack", HStack { "ab".frame(width: 6); "cd" }.frame(width: 5, height: 1), 5, 1),
        ("wide characters cut by a stack", VStack { "漢字漢字" }.frame(width: 3, height: 1), 3, 1),
        ("border around a fixed frame", "x".frame(width: 8).border().frame(width: 6, height: 3), 6, 3),
        ("overlay larger than its base", "base".overlay { "a much longer layer" }.padding(.leading, 1), 5, 1),
    ]
    for (name, view, width, height) in cases {
        let lines = view.render().split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == height, "\(name)")
        #expect(lines.allSatisfy { ANSI.displayWidth($0) == width }, "\(name): \(lines)")
    }
}

@Test func styleModifiersApplyToEverything() {
    #expect(VStack { Text("a"); Text("b") }.bold().render() == "\(esc)[1ma\(esc)[0m\n\(esc)[1mb\(esc)[0m")
    #expect(Text("a").frame(width: 3).background(.blue).render() == "\(esc)[44m a \(esc)[0m", "Backgrounds fill the frame")
    let nested = HStack { Text("x").foregroundColor(.red) }.reverse().render()
    #expect(nested == "\(esc)[7m\(esc)[31mx\(esc)[0m\(esc)[7m\(esc)[0m", "The outer style resumes after the inner one ends")
    #expect(Text("secret").hidden().render() == "      ")
}

// MARK: Composition

private struct Badge: View {
    let label: String
    var body: some View {
        Text(label).padding(.horizontal, 1).reverse()
    }
}

@Test func customViewsComposeTheirBody() {
    #expect(Badge(label: "new").render() == "\(esc)[7m new \(esc)[0m")
    #expect(plain(HStack(spacing: 1) { Badge(label: "a"); Badge(label: "b") }.render()) == " a   b ")
}

private func list(showing extra: Bool, mode: Int) -> some View {
    VStack(alignment: .leading) {
        Text("a")
        if extra { Text("b") }
        if mode == 0 { Text("zero") } else { Text("other") }
        ForEach(0..<2) { Text("\($0)") }
        for name in ["y", "z"] { Text(name) }
        Group {
            Text("g1")
            Text("g2")
        }
        AnyView(Text("any"))
        EmptyView()
    }
}

@Test func buildersHandleControlFlow() {
    #expect(plain(list(showing: true, mode: 0).render()).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        == ["a", "b", "zero", "0", "1", "y", "z", "g1", "g2", "any"])
    #expect(plain(list(showing: false, mode: 1).render()).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        == ["a", "other", "0", "1", "y", "z", "g1", "g2", "any"])
    #expect(EmptyView().render() == "")
}

private struct Item: Identifiable {
    let id: Int
    let name: String
}

@Test func forEachUsesIdentifiers() {
    let items = [Item(id: 1, name: "one"), Item(id: 2, name: "two")]
    #expect(VStack { ForEach(items) { Text($0.name) } }.render() == "one\ntwo")
    #expect(VStack { ForEach(items, id: \.name) { Text("\($0.id)") } }.render() == "1\n2")
}

@Test func geometryReadersSeeTheirSpace() {
    #expect(GeometryReader { size in Text("\(size.width)x\(size.height)") }.render(width: 6, height: 2) == "6x2   \n      ")
    let stacked = VStack { Text("top"); GeometryReader { size in Text("\(size.height)") } }.render(width: 4, height: 5)
    #expect(stacked == "top \n4   \n    \n    \n    ", "The reader gets what's left after the text")
}

@Test func stringsAreVerbatimViews() {
    #expect(VStack(alignment: .leading) { "line one\nline two"; Text("x") }.render() == "line one\nline two\nx       ")
    #expect("abcdef".render(width: 3) == "abc", "Strings clip rather than wrap")
    #expect(HStack { "\(esc)[1mbold\(esc)[0m"; Text("!") }.render() == "\(esc)[1mbold\(esc)[0m!", "Escape sequences take no space")
}

@Test func deepTreesLayOutQuickly() {
    func nest(_ depth: Int) -> AnyView {
        guard depth > 0 else { return AnyView(Text("leaf text")) }
        return depth.isMultiple(of: 2)
            ? AnyView(HStack { nest(depth - 1); Spacer(); nest(depth - 1) })
            : AnyView(VStack { nest(depth - 1); nest(depth - 1) })
    }
    let clock = ContinuousClock()
    let start = clock.now
    let output = nest(8).render(width: 120, height: 40)
    #expect(clock.now - start < .seconds(2))
    // The tree chooses its own size within the offer: 32 lines of leaves, spread across the width.
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    #expect(lines.count == 32)
    #expect(lines.allSatisfy { $0.count == 120 })
}

@Test func widthReaderSeesTheOfferedWidthButTakesOnlyWhatItNeeds() {
    let reader = WidthReader { width in Text(width.map { $0 < 10 ? "narrow" : "wide" } ?? "ideal") }
    #expect(reader.render() == "ideal")
    #expect(reader.render(width: 5) == "narro\nw    ")
    #expect(reader.render(width: 40) == "wide", "It doesn't fill the width like GeometryReader")
    let stacked = VStack(alignment: .leading) { reader; Text("below") }.render(width: 40, height: 3)
    #expect(stacked.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.dropFirst() == ["below"],
            "In a stack, it takes only its content's height")
}

@Test func textBackgroundColorsItsRunsWhileViewBackgroundFillsTheArea() {
    let run = Text("ab").background(.red) + Text("cd")
    #expect(run.render() == "\(esc)[41mab\(esc)[0mcd", "On text, it colors that run only, so runs can be joined")
    let filled = Text("ab").frame(width: 4, alignment: .leading).background(.red)
    #expect(filled.render() == "\(esc)[41mab  \(esc)[0m", "On a view, it fills the view's area")
}

// MARK: Layers

@Test func zStacksAreAsLargeAsTheirLargestChildAndDrawBackToFront() {
    let stack = ZStack(alignment: .topLeading) {
        "abcdef\nabcdef"
        "XY"
    }
    #expect(stack.render() == "XYcdef\nabcdef")
    #expect(ZStack { "....."; "X" }.render() == "..X..", "Centered by default")
    #expect(ZStack(alignment: .bottomTrailing) { "...\n..."; "X" }.render() == "...\n..X")
}

@Test func laterLayersCoverTheirWholeFrameIncludingSpaces() {
    #expect(ZStack(alignment: .leading) { "abcdef"; "X  " }.render() == "X  def")
}

@Test func overlaysKeepTheirBasesSizeAndStyles() {
    let base = Text("abcdefghij").foregroundColor(.ansi256(204))
    let overlaid = base.overlay { Text("XY") }
    let red = "\(esc)[38;5;204m"
    #expect(overlaid.render() == "\(red)abcd\(esc)[0mXY\(red)ghij\(esc)[0m", "The base's style resumes after the overlay")

    let big = Text("ab").overlay(alignment: .leading) { Text("long overlay") }
    #expect(big.render() == "l…", "Adding an overlay never changes layout; the overlay is offered the base's size")
}

@Test func overlaysCutWideCharactersIntoSpaces() {
    #expect("漢字漢字漢".overlay(alignment: .leading) { "X" }.render() == "X 字漢字漢")
    #expect("漢字漢字漢".overlay { "XYZ" }.render() == "漢 XYZ字漢")
}

@Test func overlaysAlignInAllNinePositions() {
    let base = "...\n...\n..."
    let expected: [(Alignment, String)] = [
        (.topLeading, "X..\n...\n..."), (.top, ".X.\n...\n..."), (.topTrailing, "..X\n...\n..."),
        (.leading, "...\nX..\n..."), (.center, "...\n.X.\n..."), (.trailing, "...\n..X\n..."),
        (.bottomLeading, "...\n...\nX.."), (.bottom, "...\n...\n.X."), (.bottomTrailing, "...\n...\n..X"),
    ]
    for (alignment, result) in expected {
        #expect(base.overlay(alignment: alignment) { "X" }.render() == result, "\(alignment)")
    }
}

@Test func emptyOverlaysLeaveTheViewUnchanged() {
    let base = VStack(alignment: .leading) { Text("one").bold(); Text("two").faint() }.padding(1)
    let isOpen = false
    #expect(base.overlay(alignment: .bottom) { if isOpen { Text("console") } }.render(width: 10) == base.render(width: 10))
}

// MARK: Mouse regions

private func ids(_ view: some View, width: Int? = nil, height: Int? = nil, at column: Int, _ row: Int) -> [String] {
    view.renderWithRegions(width: width, height: height).regions.ids(atColumn: column, row: row).map(\.description)
}

@Test func regionsArePlacedThroughPaddingFramesAndStacks() {
    let view = VStack(alignment: .leading) {
        Text("title").mouseRegion("title")
        HStack(spacing: 1) {
            Text("a").mouseRegion("a")
            Text("bb").mouseRegion("b").padding(.leading, 2)
        }
        .frame(width: 10, alignment: .trailing)
    }
    .padding(1)
    .mouseRegion("all")

    #expect(ids(view, at: 1, 1) == ["title", "all"], "Innermost first")
    #expect(ids(view, at: 6, 1) == ["all"], "Past the end of the title")
    // The row is 6 wide (a, space, two of padding, bb), trailing in a frame of 10 that starts at
    // column 1: "a" is at column 5, "bb" at 8 and 9.
    #expect(ids(view, at: 5, 2) == ["a", "all"])
    #expect(ids(view, at: 7, 2) == ["all"], "Padding isn't the padded view's region")
    #expect(ids(view, at: 9, 2) == ["b", "all"])
    #expect(ids(view, at: 0, 0) == ["all"], "Padding inside a region is part of it")
    #expect(ids(view, width: 20, at: 15, 1).isEmpty, "Outside the view")
}

@Test func layersAboveBlockTheRegionsBeneathThem() {
    let view = Text("0123456789").mouseRegion("base")
        .overlay { Text("XY").mouseRegion("popup") }
        .mouseRegion("screen")
    #expect(ids(view, at: 4, 0) == ["popup", "screen"], "Regions around the stack still count")
    #expect(ids(view, at: 3, 0) == ["base", "screen"])
    #expect(ids(view, at: 6, 0) == ["base", "screen"])

    let hidden = Text("abc").mouseRegion("gone").hidden()
    #expect(ids(hidden, at: 0, 0).isEmpty, "Hidden views have no regions")
}
