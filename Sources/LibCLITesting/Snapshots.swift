public import Foundation

/// Compares text, such as ``Screen/text``, with reference files kept next to your tests.
///
/// Reference files live in `__Snapshots__/<test file name>/<name>.txt` beside the test file. A
/// missing reference is written and reported as ``Result/recorded(_:)``, so the first run fails and
/// shows you what was saved. Set `SNAPSHOT_RECORD=1` to rewrite every reference instead of comparing.
///
/// Exclude the directory from the test target so SwiftPM doesn't treat references as resources:
/// `.testTarget(name: "AppTests", dependencies: […], exclude: ["__Snapshots__"])`.
///
///     let snapshots = Snapshots()
///     #expect(try snapshots.verify(terminal.screen.text, named: "results") == .matched)
public struct Snapshots: Sendable {
    public enum Result: Equatable, Sendable, CustomStringConvertible {
        case matched
        /// No reference existed, or recording was on; the text was saved at this path.
        case recorded(String)
        case mismatched(path: String, expected: String, actual: String)

        public var description: String {
            switch self {
            case .matched:
                return "Matched the snapshot."
            case .recorded(let path):
                return "Recorded a new snapshot at \(path). Check it, then run the test again."
            case .mismatched(let path, let expected, let actual):
                return "Doesn't match \(path) (- expected, + actual):\n" + Self.diff(expected, actual)
            }
        }

        static func diff(_ expected: String, _ actual: String) -> String {
            let old = expected.split(separator: "\n", omittingEmptySubsequences: false)
            let new = actual.split(separator: "\n", omittingEmptySubsequences: false)
            var lines: [String] = []
            for index in 0..<max(old.count, new.count) {
                let before = index < old.count ? old[index] : nil
                let after = index < new.count ? new[index] : nil
                if before == after {
                    lines.append("  " + (before ?? ""))
                } else {
                    if let before { lines.append("- " + before) }
                    if let after { lines.append("+ " + after) }
                }
            }
            return lines.joined(separator: "\n")
        }
    }

    public let directory: URL
    /// Writes references instead of comparing with them.
    public var isRecording: Bool

    /// Snapshots for the test file that creates them.
    public init(file: String = #filePath) {
        let test = URL(fileURLWithPath: file)
        self.init(directory: test.deletingLastPathComponent()
            .appendingPathComponent("__Snapshots__")
            .appendingPathComponent(test.deletingPathExtension().lastPathComponent))
    }

    public init(directory: URL) {
        self.directory = directory
        isRecording = ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1"
    }

    public func verify(_ text: String, named name: String) throws -> Result {
        let url = directory.appendingPathComponent(name).appendingPathExtension("txt")
        let reference = isRecording ? nil : try? String(contentsOf: url, encoding: .utf8)
        guard let reference else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try (text + "\n").write(to: url, atomically: true, encoding: .utf8)
            return .recorded(url.path)
        }
        let expected = reference.hasSuffix("\n") ? String(reference.dropLast()) : reference
        return expected == text ? .matched : .mismatched(path: url.path, expected: expected, actual: text)
    }
}
