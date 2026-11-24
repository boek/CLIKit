import Foundation
import CLIKit

/// Read a text file one screen at a time, like `less`.
///
///     swift run Pager README.md
@main
struct Pager: MainProgram {
    static let configuration = CommandConfiguration(
        abstract: "Read a text file one screen at a time.",
        discussion: "Scroll with the arrow keys, page keys, or the mouse wheel. Press q to quit."
    )

    @Argument(help: "The file to read.") var path: String

    var name: String { URL(fileURLWithPath: path).lastPathComponent }

    struct Model {
        var viewport: Viewport
    }

    enum Message: Sendable {
        case key(Key)
        case mouse(MouseEvent)
        case resized(Terminal.Size)
        case loaded(String)
        case failed(String)
    }

    static let quit = KeyBinding(.character("q"), .escape, .ctrl("c"), help: "q", "quit")

    var options: ProgramOptions { ProgramOptions(altScreen: true, mouse: .clicks) }

    var subscriptions: [Subscription<Message>] {
        [.keys(Message.key), .mouse(Message.mouse), .windowSize(Message.resized)]
    }

    /// Starts empty and reads the file in a command, so the side effect stays out of `update`.
    func initialize() -> (Model, Command<Message>?) {
        (Model(viewport: Viewport()), read(path))
    }

    private func read(_ path: String) -> Command<Message> {
        Command {
            do {
                return .loaded(try String(contentsOfFile: path, encoding: .utf8))
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

    func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
        switch message {
        case .key(Self.quit):
            return .quit
        case .key(let key):
            _ = model.viewport.handle(key)
        case .mouse(let event) where event.button == .wheelUp:
            model.viewport.scroll(by: -3)
        case .mouse(let event) where event.button == .wheelDown:
            model.viewport.scroll(by: 3)
        case .mouse:
            break
        case .loaded(let content):
            model.viewport.content = content
        case .failed(let reason):
            return .exit(1, message: "Can't read \(path): \(reason)")
        case .resized(let size):
            // Everything but the title, the border's top and bottom, and help.
            model.viewport.height = max(1, size.rows - 4)
        }
        return nil
    }

    func view(_ model: Model) -> some View {
        let percent = Int((model.viewport.scrollFraction * 100).rounded())
        let keys = model.viewport.keys
        VStack(alignment: .leading) {
            (Text(name).bold() + Text("  \(percent)%").faint())
                .padding(.leading, 1)
            model.viewport.view()
                .frame(maxWidth: .max, alignment: .topLeading)
                .border(.rounded, color: .brightBlack)
            Self.help.view([keys.down, keys.up, keys.pageDown, keys.top, keys.bottom], pinned: [Self.quit])
                .padding(.leading, 1)
        }
    }

    static let help: Help = {
        var help = Help()
        help.keyStyle = Style().faint()
        help.descriptionStyle = Style().faint()
        return help
    }()
}
