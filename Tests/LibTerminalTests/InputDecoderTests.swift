@testable import LibTerminal
import Testing

private func events(_ chunks: String..., flush: Bool = true) -> [InputEvent] {
    var decoder = InputDecoder()
    var events = chunks.flatMap { decoder.decode(Array($0.utf8)) }
    if flush { events += decoder.flush() }
    return events
}

@Test func decodesBracketedPasteWhole() {
    #expect(events("a\u{1B}[200~hello world\u{1B}[201~b") == [
        .key(.character("a")), .paste("hello world"), .key(.character("b")),
    ])
    #expect(events("\u{1B}[200~line 1\r\nline 2\rline 3\u{1B}[201~") == [.paste("line 1\nline 2\nline 3")])
    #expect(events("\u{1B}[200~q\u{1B}[A\u{1B}[201~") == [.paste("q\u{1B}[A")], "Pasted escapes aren't keys")
}

@Test func waitsForTheEndOfAPasteAcrossReadsAndTimeouts() {
    var decoder = InputDecoder()
    #expect(decoder.decode(Array("\u{1B}[200~first ".utf8)).isEmpty)
    #expect(decoder.flush().isEmpty, "A timeout mid-paste keeps waiting")
    #expect(decoder.decode(Array("second\u{1B}[20".utf8)).isEmpty)
    #expect(decoder.decode(Array("1~".utf8)) == [.paste("first second")])
    #expect(!decoder.hasPending)
}

@Test func decodesSGRMouseEvents() {
    #expect(events("\u{1B}[<0;10;5M") == [.mouse(MouseEvent(.press, .left, column: 9, row: 4))])
    #expect(events("\u{1B}[<0;10;5m") == [.mouse(MouseEvent(.release, .left, column: 9, row: 4))])
    #expect(events("\u{1B}[<2;1;1M") == [.mouse(MouseEvent(.press, .right, column: 0, row: 0))])
    #expect(events("\u{1B}[<32;3;4M") == [.mouse(MouseEvent(.motion, .left, column: 2, row: 3))])
    #expect(events("\u{1B}[<35;3;4M") == [.mouse(MouseEvent(.motion, .none, column: 2, row: 3))])
    #expect(events("\u{1B}[<64;1;1M\u{1B}[<65;1;1M") == [
        .mouse(MouseEvent(.press, .wheelUp, column: 0, row: 0)),
        .mouse(MouseEvent(.press, .wheelDown, column: 0, row: 0)),
    ])
    #expect(events("\u{1B}[<20;1;1M") == [.mouse(MouseEvent(.press, .left, column: 0, row: 0, modifiers: [.shift, .control]))])
    #expect(events("\u{1B}[<128;1;1M") == [.mouse(MouseEvent(.press, .backward, column: 0, row: 0))])
    #expect(MouseEvent(.press, .wheelDown, column: 0, row: 0).isWheel)
}

@Test func decodesFocusChanges() {
    #expect(events("\u{1B}[I\u{1B}[O") == [.focus(true), .focus(false)])
}

@Test func decodesTerminalReplies() {
    #expect(events("\u{1B}[?62;22;52c") == [.reply(.deviceAttributes([62, 22, 52]))])
    #expect(events("\u{1B}_Gi=31;OK\u{1B}\\") == [.reply(.kittyGraphics(imageID: 31, message: "OK"))])
    #expect(events("\u{1B}_Gi=31,p=2;ENOENT:no such image\u{1B}\\") == [
        .reply(.kittyGraphics(imageID: 31, message: "ENOENT:no such image")),
    ])
    #expect(events("\u{1B}]11;rgb:1e1e/2020/ffff\u{07}") == [.reply(.color(.background, .rgb(red: 30, green: 32, blue: 255)))])
    #expect(events("\u{1B}]10;rgb:f/80/000\u{1B}\\") == [.reply(.color(.foreground, .rgb(red: 255, green: 128, blue: 0)))])
    #expect(events("\u{1B}[?2026;2$y") == [.reply(.mode(2026, .reset))])
    #expect(events("\u{1B}]52;c;aGk=\u{07}") == [.reply(.other("52;c;aGk="))])
    #expect(events("\u{1B}P>|ghostty 1.4\u{1B}\\") == [.reply(.other(">|ghostty 1.4"))])
}

@Test func repliesSplitAcrossReadsWaitForTheirEnd() {
    var decoder = InputDecoder()
    #expect(decoder.decode(Array("\u{1B}_Gi=1;O".utf8)).isEmpty)
    #expect(decoder.decode(Array("K\u{1B}\\x".utf8)) == [.reply(.kittyGraphics(imageID: 1, message: "OK")), .key(.character("x"))])
}

@Test func unterminatedStringsAtATimeoutAreAltKeys() {
    #expect(events("\u{1B}]") == [.key(.alt("]"))])
    #expect(events("\u{1B}P") == [.key(.alt("P"))])
    #expect(events("\u{1B}_") == [.key(.alt("_"))])
}

@Test func keyDecoderIgnoresOtherEvents() {
    var decoder = KeyDecoder()
    #expect(decoder.decode(Array("a\u{1B}[<0;1;1M\u{1B}[200~x\u{1B}[201~\u{1B}[?1c\u{1B}[Ib".utf8)) == [.character("a"), .character("b")])
}
