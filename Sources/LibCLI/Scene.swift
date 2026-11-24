public import LibTerminal
public import LibTUI

/// A part of an app's interface, like SwiftUI's `Scene`. A terminal app has one: a ``Window``, with
/// modifiers that say how it runs.
///
///     var body: some Scene {
///         Window { PagerView(path: path) }
///             .presentation(.fullScreen)
///             .mouseTracking(.clicks)
///     }
@MainActor
public protocol Scene {
    associatedtype Body: Scene
    @SceneBuilder var body: Body { get }
}

extension Never: Scene {}

extension Scene where Body == Never {
    public var body: Never { fatalError("\(Self.self) is a built-in scene and has no body") }
}

/// Builds an app's scene from the statement in a closure.
@MainActor
@resultBuilder
public enum SceneBuilder {
    public static func buildBlock<Content: Scene>(_ content: Content) -> Content { content }
}

/// How a scene is drawn and what it asks of the terminal.
public struct SceneConfiguration: Sendable {
    /// Where the window draws.
    public enum Presentation: Hashable, Sendable {
        /// Below the prompt, taking only the lines it needs, and leaving the final frame behind.
        case inline
        /// In the alternate screen, which is restored on exit. Views are offered the whole window.
        case fullScreen
    }

    public var presentation: Presentation = .inline
    /// The maximum frame rate, capped at 120. Zero or less draws after every change.
    public var framesPerSecond = 60
    /// Handles window resizes, SIGINT (interrupt), and SIGTERM or SIGHUP (quit).
    public var handlesSignals = true
    /// Delivers pastes whole to ``LibTUI/View/onPaste(perform:)`` instead of as one key per character.
    public var bracketedPaste = true
    /// Mouse events to report. Nil leaves the mouse to the terminal, so text can be selected as usual.
    public var mouse: MouseTracking?
    /// Reports when the terminal window gains and loses focus, to ``LibTUI/EnvironmentValues/isWindowFocused``.
    public var reportsFocus = false
    /// The colors the terminal can show. When nil, it's detected from the environment.
    public var colorProfile: ColorProfile?
    /// Called with each input, action, and frame, for logging or a debug console, on a task of its
    /// own so it never holds up the app.
    public var trace: (@Sendable (TraceEvent) -> Void)?

    public init() {}
}

/// A scene the runtime runs: its configuration and the root view, built again for each frame.
@MainActor
package struct ResolvedScene {
    package var configuration: SceneConfiguration
    package let content: () -> AnyView
}

@MainActor
protocol PrimitiveScene {
    func resolve() -> ResolvedScene
}

extension Scene {
    func resolved() -> ResolvedScene {
        if let primitive = self as? any PrimitiveScene { return primitive.resolve() }
        return body.resolved()
    }
}

/// The terminal window an app draws in. Its content is a view built again for each frame, like a
/// SwiftUI `WindowGroup`'s.
public struct Window<Content: View>: Scene, PrimitiveScene {
    public typealias Body = Never
    let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    func resolve() -> ResolvedScene {
        let content = content
        return ResolvedScene(configuration: SceneConfiguration(), content: { AnyView(content()) })
    }
}

struct ConfiguredScene<Base: Scene>: Scene, PrimitiveScene {
    typealias Body = Never
    let base: Base
    let change: (inout SceneConfiguration) -> Void

    func resolve() -> ResolvedScene {
        var resolved = base.resolved()
        change(&resolved.configuration)
        return resolved
    }
}

extension Scene {
    /// Changes how the scene runs.
    public func configuration(_ change: @escaping (inout SceneConfiguration) -> Void) -> some Scene {
        ConfiguredScene(base: self, change: change)
    }

    /// Draws inline, below the prompt, or full screen, in the alternate screen.
    public func presentation(_ presentation: SceneConfiguration.Presentation) -> some Scene {
        configuration { $0.presentation = presentation }
    }

    /// Reports mouse events at a level, for ``LibTUI/View/onTapGesture(perform:)`` and
    /// ``LibTUI/View/onMouse(_:perform:)``.
    public func mouseTracking(_ tracking: MouseTracking?) -> some Scene {
        configuration { $0.mouse = tracking }
    }

    public func framesPerSecond(_ framesPerSecond: Int) -> some Scene {
        configuration { $0.framesPerSecond = framesPerSecond }
    }

    public func handlesSignals(_ handlesSignals: Bool) -> some Scene {
        configuration { $0.handlesSignals = handlesSignals }
    }

    public func bracketedPaste(_ isOn: Bool) -> some Scene {
        configuration { $0.bracketedPaste = isOn }
    }

    public func reportsFocus(_ isOn: Bool = true) -> some Scene {
        configuration { $0.reportsFocus = isOn }
    }

    public func colorProfile(_ profile: ColorProfile?) -> some Scene {
        configuration { $0.colorProfile = profile }
    }

    /// Calls `hook` with each input, action, and frame:
    ///
    ///     Window { ContentView() }.trace { event in Log.write("\(event)") }
    public func trace(_ hook: (@Sendable (TraceEvent) -> Void)?) -> some Scene {
        configuration { $0.trace = hook }
    }
}

/// Which mouse events the terminal reports. Every level includes presses, releases, and the wheel.
public enum MouseTracking: Hashable, Sendable {
    /// Presses, releases, and wheel turns.
    case clicks
    /// Also motion while a button is held.
    case drags
    /// Also motion with no button held.
    case allMotion

    /// The sequence that turns this level on, with SGR encoding for coordinates past column 223.
    var enable: String {
        let mode = switch self {
        case .clicks: 1000
        case .drags: 1002
        case .allMotion: 1003
        }
        return "\u{1B}[?\(mode)h\u{1B}[?1006h"
    }
}

