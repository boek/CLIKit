import Testing
@testable import LibTerminal

private func decode(_ chunks: [UInt8]..., flush: Bool = true) -> [Key] {
    var decoder = KeyDecoder()
    var keys = chunks.flatMap { decoder.decode($0) }
    if flush { keys += decoder.flush() }
    return keys
}

@Test func decodesPrintableAndControlKeys() {
    #expect(decode(Array("aZ ".utf8)) == [.character("a"), .character("Z"), .character(" ")])
    #expect(decode([0x03, 0x01, 0x1a, 0x00]) == [.ctrl("c"), .ctrl("a"), .ctrl("z"), .ctrl(" ")])
    #expect(decode([0x0d, 0x0a, 0x09, 0x7f, 0x08]) == [.enter, .enter, .tab, .backspace, .backspace])
}

@Test func decodesCursorAndEditingSequences() {
    #expect(decode(Array("\u{1B}[A\u{1B}[B\u{1B}OC\u{1B}[D".utf8)) == [.up, .down, .right, .left])
    #expect(decode(Array("\u{1B}[H\u{1B}[4~\u{1B}[5~\u{1B}[6~\u{1B}[3~\u{1B}[2~".utf8))
        == [.home, .end, .pageUp, .pageDown, .delete, .insert])
    #expect(decode(Array("\u{1B}OP\u{1B}[15~\u{1B}[24~".utf8)) == [.function(1), .function(5), .function(12)])
    #expect(decode(Array("\u{1B}[Z".utf8)) == [Key(.tab, modifiers: .shift)])
}

@Test func decodesModifiers() {
    #expect(decode(Array("\u{1B}[1;5A".utf8)) == [Key(.up, modifiers: .control)])
    #expect(decode(Array("\u{1B}[1;2C".utf8)) == [Key(.right, modifiers: .shift)])
    #expect(decode(Array("\u{1B}[3;3~".utf8)) == [Key(.delete, modifiers: .alt)])
    #expect(decode(Array("\u{1B}x".utf8)) == [.alt("x")])
    #expect(decode([0x1b, 0x0d]) == [Key(.enter, modifiers: .alt)])
    #expect(decode(Array("\u{1B}\u{1B}[A".utf8)) == [Key(.up, modifiers: .alt)])
    #expect(decode(Array("\u{1B}[99;5u".utf8)) == [.ctrl("c")])
}

@Test func waitsForSplitSequencesAndResolvesLoneEscape() {
    var decoder = KeyDecoder()
    #expect(decoder.decode([0x1b]).isEmpty)
    #expect(decoder.hasPending)
    #expect(decoder.decode([0x5b]).isEmpty)
    #expect(decoder.decode([0x41, 0xc3]) == [.up])
    #expect(decoder.decode([0xa9]) == [.character("é")])
    #expect(!decoder.hasPending)

    #expect(decoder.decode([0x1b]).isEmpty)
    #expect(decoder.flush() == [.escape])
    #expect(decode([0x1b, 0x5b]) == [.alt("[")])
}

@Test func decodesUTF8AndSkipsInvalidBytes() {
    #expect(decode(Array("é漢🙂".utf8)) == [.character("é"), .character("漢"), .character("🙂")])
    #expect(decode([0xc3, 0x41]) == [.character("A")])
    #expect(decode([0xff, 0x41]) == [.character("A")])
}

@Test func describesKeysWithBubbleTeaNames() {
    #expect(Key.ctrl("c").description == "ctrl+c")
    #expect(Key.ctrl("C") == .ctrl("c"))
    #expect(Key.character("q").description == "q")
    #expect(Key.alt("x").description == "alt+x")
    #expect(Key(.tab, modifiers: .shift).description == "shift+tab")
    #expect(Key(.up, modifiers: [.control, .alt]).description == "alt+ctrl+up")
    #expect(Key.escape.description == "esc")
    #expect(Key.pageDown.description == "pgdown")
    #expect(Key.character("x").character == "x")
    #expect(Key.ctrl("x").character == nil)
}
