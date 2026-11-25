import Foundation
import CLIKit

/// Read a text file one screen at a time, like `less`.
///
///     swift run Pager README.md
@main
struct Pager: App {
    static let configuration = CommandConfiguration(
        abstract: "Read a text file one screen at a time.",
        discussion: "Scroll with the arrow keys, page keys, or the mouse wheel. Press q to quit."
    )

    @Argument(help: "The file to read.") var path: String

    var body: some Scene {
        Window { PagerView(path: path) }
            .presentation(.fullScreen)
            .mouseTracking(.clicks)
    }
}

struct PagerView: View {
    let path: String

    @State private var viewport = ViewportState()
    @Environment(\.windowSize) private var windowSize
    @Environment(\.quit) private var quit
    @Environment(\.exit) private var exit

    static let quit = KeyBinding(.character("q"), .escape, .ctrl("c"), help: "q", "quit")

    private var name: String { URL(fileURLWithPath: path).lastPathComponent }

    var body: some View {
        let percent = Int((viewport.scrollFraction * 100).rounded())
        let keys = viewport.keys
        VStack(alignment: .leading) {
            (Text(name).bold() + Text("  \(percent)%").faint())
                .padding(.leading, 1)
            Viewport($viewport)
                .frame(maxWidth: .max, alignment: .topLeading)
                .border(.rounded, color: .brightBlack)
            Self.help.view([keys.down, keys.up, keys.pageDown, keys.top, keys.bottom], pinned: [Self.quit])
                .padding(.leading, 1)
        }
        .onKeyPress(Self.quit) { quit() }
        // Everything but the title, the border's top and bottom, and help.
        .onChange(of: windowSize.rows, initial: true) { viewport.height = max(1, windowSize.rows - 4) }
        // Reads the file once the view is up, ending with an error if it can't. Reading and splitting
        // a large file takes a while, so it happens off the main actor, leaving keys responsive.
        .task {
            let path = path
            do {
                var loaded = try await Task.detached {
                    ViewportState(try String(contentsOfFile: path, encoding: .utf8))
                }.value
                loaded.height = viewport.height
                loaded.keys = viewport.keys
                viewport = loaded
            } catch {
                exit(1, message: "Can't read \(path): \(error.localizedDescription)")
            }
        }
    }

    static let help: Help = {
        var help = Help()
        help.keyStyle = Style().faint()
        help.descriptionStyle = Style().faint()
        return help
    }()
}
