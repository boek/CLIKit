import Foundation

/// The kitty graphics protocol, using Unicode placeholders to position images.
///
/// An image is transmitted once with a *virtual placement* of `columns` × `rows` cells. It then
/// appears wherever the text contains its placeholder cells, so it scrolls, redraws, and erases like
/// ordinary text. Supported by kitty and Ghostty.
/// See https://sw.kovidgoyal.net/kitty/graphics-protocol/#unicode-placeholders
public enum KittyGraphics {
    /// The largest placement, in cells, that ``placeholder(imageID:columns:rows:)`` can address.
    public static var maximumCells: Int { diacritics.count }

    /// Image IDs are encoded in a 24-bit foreground color.
    public static let maximumImageID: UInt32 = 0xFF_FFFF

    /// Escape sequences that upload the image and create a virtual placement for it, replacing any
    /// existing image with the same ID. The terminal is asked not to reply.
    public static func transmit(_ bitmap: Bitmap, imageID: UInt32, columns: Int, rows: Int) -> String {
        let payload = Data(bitmap.rgb).base64EncodedString()
        let control = "a=T,U=1,f=24,s=\(bitmap.width),v=\(bitmap.height),i=\(imageID),p=\(placementID),c=\(columns),r=\(rows),q=2"
        // Payloads are sent in chunks of at most 4096 bytes; only the first carries the keys.
        let chunkSize = 4096
        var sequences = ""
        var start = payload.startIndex
        repeat {
            let end = payload.index(start, offsetBy: chunkSize, limitedBy: payload.endIndex) ?? payload.endIndex
            let more = end < payload.endIndex ? 1 : 0
            let keys = start == payload.startIndex ? control + ",m=\(more)" : "q=2,m=\(more)"
            sequences += command(keys, payload: payload[start..<end])
            start = end
        } while start < payload.endIndex
        return sequences
    }

    /// Each image has one virtual placement, always with this ID, so placing again replaces it
    /// rather than adding a second placement that placeholders might resolve to.
    static let placementID = 1

    /// Replaces the image's virtual placement with one of a different size, without re-uploading it.
    public static func place(imageID: UInt32, columns: Int, rows: Int) -> String {
        command("a=p,U=1,i=\(imageID),p=\(placementID),c=\(columns),r=\(rows),q=2")
    }

    /// Frees the image and its placements.
    public static func delete(imageID: UInt32) -> String {
        command("a=d,d=I,i=\(imageID),q=2")
    }

    /// Text that shows the image, one line per row. Each line ends by resetting the foreground color.
    public static func placeholder(imageID: UInt32, columns: Int, rows: Int) -> [String] {
        precondition(imageID <= maximumImageID, "Image IDs must fit in 24 bits")
        precondition(columns <= maximumCells && rows <= maximumCells, "Placement too large to address")
        let color = "\u{1B}[38;2;\((imageID >> 16) & 0xFF);\((imageID >> 8) & 0xFF);\(imageID & 0xFF)m"
        return (0..<rows).map { row in
            var line = color
            for column in 0..<columns {
                // Every cell names its row and column, rather than relying on inheritance rules.
                line.unicodeScalars.append(placeholderCharacter)
                line.unicodeScalars.append(diacritics[row])
                line.unicodeScalars.append(diacritics[column])
            }
            return line + "\u{1B}[39m"
        }
    }

    private static func command(_ keys: String, payload: Substring = "") -> String {
        "\u{1B}_G" + keys + (payload.isEmpty ? "" : ";" + payload) + "\u{1B}\\"
    }

    static let placeholderCharacter: Unicode.Scalar = "\u{10EEEE}"

    /// Combining marks that number rows and columns, from kitty's rowcolumn-diacritics.txt.
    static let diacritics: [Unicode.Scalar] = [
        0x0305, 0x030D, 0x030E, 0x0310, 0x0312, 0x033D, 0x033E, 0x033F,
        0x0346, 0x034A, 0x034B, 0x034C, 0x0350, 0x0351, 0x0352, 0x0357,
        0x035B, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369,
        0x036A, 0x036B, 0x036C, 0x036D, 0x036E, 0x036F, 0x0483, 0x0484,
        0x0485, 0x0486, 0x0487, 0x0592, 0x0593, 0x0594, 0x0595, 0x0597,
        0x0598, 0x0599, 0x059C, 0x059D, 0x059E, 0x059F, 0x05A0, 0x05A1,
        0x05A8, 0x05A9, 0x05AB, 0x05AC, 0x05AF, 0x05C4, 0x0610, 0x0611,
        0x0612, 0x0613, 0x0614, 0x0615, 0x0616, 0x0617, 0x0657, 0x0658,
    ].map { Unicode.Scalar($0)! }
}
