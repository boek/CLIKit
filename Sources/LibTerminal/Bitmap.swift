/// An opaque 8-bit RGB image, stored row by row from the top-left corner.
public struct Bitmap: Hashable, Sendable {
    public let width: Int
    public let height: Int
    /// `width * height * 3` bytes of red, green, blue.
    public let rgb: [UInt8]

    public init(width: Int, height: Int, rgb: [UInt8]) {
        precondition(width >= 0 && height >= 0 && rgb.count == width * height * 3, "RGB data doesn't match the size")
        self.width = width
        self.height = height
        self.rgb = rgb
    }

    public struct Color: Hashable, Sendable {
        public var red, green, blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public subscript(x: Int, y: Int) -> Color {
        let offset = (y * width + x) * 3
        return Color(red: rgb[offset], green: rgb[offset + 1], blue: rgb[offset + 2])
    }

    /// The average color of each block when the image is divided into a `columns` × `rows` grid.
    /// Grids larger than the image repeat pixels.
    public func averaged(columns: Int, rows: Int) -> [[Color]] {
        guard width > 0, height > 0, columns > 0, rows > 0 else { return [] }
        return (0..<rows).map { row in
            let top = row * height / rows
            let bottom = max(top + 1, (row + 1) * height / rows)
            return (0..<columns).map { column in
                let left = column * width / columns
                let right = max(left + 1, (column + 1) * width / columns)
                var red = 0, green = 0, blue = 0
                for y in top..<bottom {
                    var offset = (y * width + left) * 3
                    for _ in left..<right {
                        red += Int(rgb[offset])
                        green += Int(rgb[offset + 1])
                        blue += Int(rgb[offset + 2])
                        offset += 3
                    }
                }
                let count = (bottom - top) * (right - left)
                return Color(red: UInt8(red / count), green: UInt8(green / count), blue: UInt8(blue / count))
            }
        }
    }
}
