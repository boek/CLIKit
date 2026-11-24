import Foundation
@testable import LibTerminal
import Testing

private func solid(_ width: Int, _ height: Int, _ color: (UInt8, UInt8, UInt8)) -> Bitmap {
    Bitmap(width: width, height: height, rgb: Array((0..<(width * height)).map { _ in [color.0, color.1, color.2] }.joined()))
}

/// A 2×2 image: red, green on top; blue, white below.
private let quadrants = Bitmap(width: 2, height: 2, rgb: [255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255])

@Test func averagesBlocksOfPixels() {
    let wide = Bitmap(width: 4, height: 1, rgb: [0, 0, 0, 100, 100, 100, 200, 0, 0, 0, 0, 200])
    #expect(wide.averaged(columns: 2, rows: 1) == [[
        Bitmap.Color(red: 50, green: 50, blue: 50),
        Bitmap.Color(red: 100, green: 0, blue: 100),
    ]])
    #expect(quadrants.averaged(columns: 4, rows: 2)[1][3] == Bitmap.Color(red: 255, green: 255, blue: 255),
            "Grids larger than the image repeat pixels")
    #expect(quadrants.averaged(columns: 0, rows: 2).isEmpty)
}

@Test func halfBlocksPutTwoPixelsInEachCell() {
    let lines = HalfBlocks.render(quadrants, columns: 2, rows: 1)

    #expect(lines == ["\u{1B}[38;2;255;0;0;48;2;0;0;255m▀\u{1B}[38;2;0;255;0;48;2;255;255;255m▀\u{1B}[39;49m"])
    #expect(ANSI.displayWidth(lines[0]) == 2)
}

@Test func halfBlocksSkipRepeatedColors() {
    let lines = HalfBlocks.render(solid(4, 4, (10, 20, 30)), columns: 3, rows: 2)

    #expect(lines.count == 2)
    #expect(lines.allSatisfy { $0 == "\u{1B}[38;2;10;20;30;48;2;10;20;30m▀▀▀\u{1B}[39;49m" })
}

@Test func transmitsImagesInChunksWithAVirtualPlacement() throws {
    let bitmap = solid(40, 40, (1, 2, 3)) // 4800 bytes, 6400 base64 characters: two chunks
    let output = KittyGraphics.transmit(bitmap, imageID: 7, columns: 10, rows: 5)

    let commands = output.split(separator: "\u{1B}\\").map { String($0) }
    #expect(commands.count == 2)
    #expect(commands.allSatisfy { $0.hasPrefix("\u{1B}_G") })

    let (firstKeys, firstPayload) = try #require(split(commands[0]))
    let (lastKeys, lastPayload) = try #require(split(commands[1]))
    #expect(firstKeys == "a=T,U=1,f=24,s=40,v=40,i=7,p=1,c=10,r=5,q=2,m=1")
    #expect(lastKeys == "q=2,m=0")
    #expect(firstPayload.count == 4096)
    #expect(Data(base64Encoded: firstPayload + lastPayload) == Data(bitmap.rgb))
}

private func split(_ command: String) -> (keys: String, payload: String)? {
    let body = command.dropFirst(3) // ESC _ G
    guard let separator = body.firstIndex(of: ";") else { return nil }
    return (String(body[..<separator]), String(body[body.index(after: separator)...]))
}

@Test func placesAndDeletesImages() {
    #expect(KittyGraphics.place(imageID: 7, columns: 4, rows: 2) == "\u{1B}_Ga=p,U=1,i=7,p=1,c=4,r=2,q=2\u{1B}\\")
    #expect(KittyGraphics.delete(imageID: 7) == "\u{1B}_Ga=d,d=I,i=7,q=2\u{1B}\\")
}

@Test func placeholdersEncodeTheImageIDRowsAndColumns() {
    let lines = KittyGraphics.placeholder(imageID: 0x01_02_03, columns: 3, rows: 2)

    #expect(lines.count == 2)
    #expect(lines.allSatisfy { $0.hasPrefix("\u{1B}[38;2;1;2;3m") && $0.hasSuffix("\u{1B}[39m") })
    #expect(lines.allSatisfy { ANSI.displayWidth($0) == 3 }, "Each placeholder cell is one column wide")

    let cells = lines[1].dropFirst("\u{1B}[38;2;1;2;3m".count).dropLast("\u{1B}[39m".count)
    #expect(cells.count == 3, "Each cell is a single grapheme")
    #expect(cells.map { Array($0.unicodeScalars) } == [
        ["\u{10EEEE}", "\u{030D}", "\u{0305}"],
        ["\u{10EEEE}", "\u{030D}", "\u{030D}"],
        ["\u{10EEEE}", "\u{030D}", "\u{030E}"],
    ])
}

@Test func diacriticsAreCombiningMarks() {
    #expect(KittyGraphics.maximumCells == 64)
    #expect(Set(KittyGraphics.diacritics).count == 64)
    #expect(KittyGraphics.diacritics.allSatisfy { $0.properties.generalCategory == .nonspacingMark })
}
