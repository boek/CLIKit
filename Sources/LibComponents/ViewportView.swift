import LibTerminal
public import LibTUI

/// Shows a ``ViewportState``: exactly its height in lines, as written, with lines wider than the
/// view clipped rather than wrapped. It scrolls with the state's keys and the mouse wheel, whether
/// or not it has focus, after the focused view has had a chance at them.
///
///     @State private var log = ViewportState(height: 10)
///
///     Viewport($log)
///         .task { for await line in lines { log.append(line) } }
public struct Viewport: View {
    @Binding var state: ViewportState
    let wheelLines: Int

    /// - Parameter wheelLines: How far one turn of the mouse wheel scrolls.
    public init(_ state: Binding<ViewportState>, wheelLines: Int = 3) {
        _state = state
        self.wheelLines = wheelLines
    }

    public var body: some View {
        state.visibleText
            .onKeyPress { key in
                var scrolled = state
                guard scrolled.handle(key) else { return .ignored }
                state = scrolled
                return .handled
            }
            .onMouse { event in
                switch event.button {
                case .wheelUp: state.scroll(by: -wheelLines)
                case .wheelDown: state.scroll(by: wheelLines)
                default: break
                }
            }
    }
}
