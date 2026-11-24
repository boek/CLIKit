import CLIKit

/// The smallest useful app: a number you change with keys, and a timer that counts on its own.
///
///     swift run Counter
@main
struct Counter: App {
    static let configuration = CommandConfiguration(abstract: "Count up and down with the arrow keys.")

    var body: some Scene {
        Window { CounterView() }
    }
}

struct CounterView: View {
    @State private var count = 0
    @State private var isCounting = false
    @Environment(\.quit) private var quit

    enum Keys {
        static let up = KeyBinding(.up, .character("+"), help: "↑/+", "up")
        static let down = KeyBinding(.down, .character("-"), help: "↓/-", "down")
        static let toggle = KeyBinding(.character(" "), help: "space", "auto")
        static let reset = KeyBinding(.character("r"), help: "r", "reset")
        static let quit = KeyBinding(.character("q"), .ctrl("c"), help: "q", "quit")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text("Count: ")
                Text("\(count)").bold().foregroundColor(.ansi256(204))
                if isCounting {
                    Text("  counting…").faint()
                }
            }
            Self.help.view([Keys.up, Keys.down, Keys.toggle, Keys.reset, Keys.quit])
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .onKeyPress(Keys.up) { count += 1 }
        .onKeyPress(Keys.down) { count -= 1 }
        .onKeyPress(Keys.reset) { count = 0 }
        .onKeyPress(Keys.toggle) { isCounting.toggle() }
        .onKeyPress(Keys.quit) { quit() }
        // Restarts whenever counting turns on or off, cancelling the run before.
        .task(id: isCounting) {
            guard isCounting else { return }
            while true {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                count += 1
            }
        }
    }

    static let help: Help = {
        var help = Help()
        help.descriptionStyle = Style().faint()
        return help
    }()
}
