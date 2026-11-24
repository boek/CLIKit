import CLIKit

/// The smallest useful program: a number you change with keys, and a timer that counts on its own.
///
///     swift run Counter
@main
struct Counter: MainProgram {
    static let configuration = CommandConfiguration(abstract: "Count up and down with the arrow keys.")

    struct Model {
        var count = 0
        var isCounting = false
    }

    enum Message: Sendable {
        case key(Key)
        case tick
    }

    enum Keys {
        static let up = KeyBinding(.up, .character("+"), help: "↑/+", "up")
        static let down = KeyBinding(.down, .character("-"), help: "↓/-", "down")
        static let toggle = KeyBinding(.character(" "), help: "space", "auto")
        static let reset = KeyBinding(.character("r"), help: "r", "reset")
        static let quit = KeyBinding(.character("q"), .ctrl("c"), help: "q", "quit")
    }

    var subscriptions: [Subscription<Message>] { [.keys(Message.key)] }

    func initialize() -> (Model, Command<Message>?) {
        (Model(), nil)
    }

    func update(_ model: inout Model, _ message: Message) -> Command<Message>? {
        switch message {
        case .key(Keys.up): model.count += 1
        case .key(Keys.down): model.count -= 1
        case .key(Keys.reset): model.count = 0
        case .key(Keys.toggle):
            model.isCounting.toggle()
            return model.isCounting ? tick : nil
        case .key(Keys.quit): return .quit
        case .key: break
        case .tick:
            // Each tick schedules the next while counting is on.
            guard model.isCounting else { break }
            model.count += 1
            return tick
        }
        return nil
    }

    func view(_ model: Model) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text("Count: ")
                Text("\(model.count)").bold().foregroundColor(.ansi256(204))
                if model.isCounting {
                    Text("  counting…").faint()
                }
            }
            Self.help.view([Keys.up, Keys.down, Keys.toggle, Keys.reset, Keys.quit])
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
    }

    static let help: Help = {
        var help = Help()
        help.descriptionStyle = Style().faint()
        return help
    }()

    private var tick: Command<Message> {
        .tick(.milliseconds(250)) { _ in .tick }
    }
}
