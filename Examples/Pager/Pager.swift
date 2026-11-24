import Foundation
import CLIKit

/// Read a text file one screen at a time, like `less`.
///
///     swift run Pager README.md
@main
struct Pager: MainProgram {
    @Argument(help: "The file to read.") var path: String
    /// The file's text, read by `prepare`.
    var content = ""

    /// Only `path` comes from the command line.
    private enum CodingKeys: CodingKey {
        case path
    }

    var name: String { URL(fileURLWithPath: path).lastPathComponent }

    struct Model {
        var viewport: Viewport
    }

    enum Message: Sendable {
        case key(Key)
        case mouse(MouseEvent)
        case resized(Terminal.Size)
    }

    static let quit = KeyBinding(.character("q"), .escape, .ctrl("c"), help: "q", "quit")

    init() {}

    init(name: String, content: String) {
        self.path = name
        self.content = content
    }

    mutating func prepare(terminal: Terminal) throws {
        do {
            content = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw Exit(1, message: "Can't read \(path): \(error.localizedDescription)")
        }
    }

    func options(terminal: Terminal) -> ProgramOptions {
        ProgramOptions(terminal: terminal, altScreen: true, mouse: .clicks)
    }

    var subscriptions: [Subscription<Message>] {
        [.keys(Message.key), .mouse(Message.mouse), .windowSize(Message.resized)]
    }

    func initialize() -> (Model, Command<Message>?) {
        (Model(viewport: Viewport(content)), nil)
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
