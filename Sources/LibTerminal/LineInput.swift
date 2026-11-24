import Foundation

package struct LineInput {
    package init() {}

    private var pending = Data()
    private var reachedEOF = false

    package mutating func nextLine(from input: Terminal.Input) throws -> String? {
        var line = Data()
        while true {
            if let newline = pending.firstIndex(of: 0x0a) {
                line.append(contentsOf: pending[..<newline])
                pending = pending.suffix(from: pending.index(after: newline))
                if line.last == 0x0d { line.removeLast() }
                return String(decoding: line, as: UTF8.self)
            }

            line.append(pending)
            if reachedEOF {
                return line.isEmpty ? nil : String(decoding: line, as: UTF8.self)
            }

            pending = try input.read(upToCount: 4096)
            reachedEOF = pending.isEmpty
        }
    }
}
