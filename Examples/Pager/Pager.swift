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
        var size = Terminal.Size(rows: 24, columns: 80)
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
        let height = Geometry(model).textHeight
        switch message {
        case .key(Self.quit):
            return .quit
        case .key(let key):
            _ = model.viewport.handle(key, height: height)
        case .mouse(let event) where event.button == .wheelUp:
            model.viewport.scroll(by: -3, height: height)
        case .mouse(let event) where event.button == .wheelDown:
            model.viewport.scroll(by: 3, height: height)
        case .mouse:
            break
        case .resized(let size):
            model.size = size
        }
        return nil
    }

    func view(_ model: Model) -> some View {
        let geometry = Geometry(model)
        let percent = Int((model.viewport.scrollFraction(height: geometry.textHeight) * 100).rounded())
        let keys = model.viewport.keys
        VStack(alignment: .leading) {
            (Text(name).bold() + Text("  \(percent)%").faint())
                .padding(.leading, 1)
            model.viewport.view(height: geometry.textHeight)
                .frame(width: geometry.textWidth, height: geometry.textHeight, alignment: .topLeading)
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

    /// The pager's geometry, derived from the window: a title line, the bordered text, and help.
    struct Geometry {
        let textHeight: Int
        let textWidth: Int

        init(_ model: Model) {
            textHeight = max(1, model.size.rows - 4) // title, two border lines, help
            textWidth = max(1, model.size.columns - 2) // the border's sides
        }
    }
}
