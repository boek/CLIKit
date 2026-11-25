import LibTerminal

/// Draws views in place, rewriting only the lines that changed since the previous frame.
///
/// The cursor stays on the last line of the frame between renders, so each render moves up
/// relative to it. This works both inline (below the shell prompt) and in the alternate screen.
struct Renderer {
    private let output: Terminal.Output
    private(set) var isAltScreen = false
    private(set) var isCursorHidden = false
    private(set) var size: Terminal.Size

    /// Lines currently on screen, used to skip unchanged lines. Empty forces a full repaint.
    private var screenLines: [String] = []
    /// How many lines the current frame occupies, so stale lines can be erased.
    private var linesRendered = 0
    private var inlineLinesBeforeAltScreen = 0
    private var pendingPrints: [String] = []

    /// Colors in views and printed text are converted to this profile.
    private let colorProfile: ColorProfile

    init(output: Terminal.Output, size: Terminal.Size, colorProfile: ColorProfile = .trueColor) {
        self.output = output
        self.size = size
        self.colorProfile = colorProfile
    }

    private var bracketedPaste = false
    private var mouse: MouseTracking?
    private var reportsFocus = false

    mutating func start(altScreen: Bool, bracketedPaste: Bool = false, mouse: MouseTracking? = nil, reportsFocus: Bool = false) throws {
        if altScreen { try enterAltScreen() }
        try hideCursor()
        var modes = ""
        if bracketedPaste { modes += ANSI.enableBracketedPaste }
        if reportsFocus { modes += ANSI.enableFocusReporting }
        if let mouse { modes += mouse.enable }
        self.bracketedPaste = bracketedPaste
        self.reportsFocus = reportsFocus
        self.mouse = mouse
        try output.write(modes)
    }

    mutating func setMouseTracking(_ tracking: MouseTracking?) throws {
        guard tracking != mouse else { return }
        try output.write(ANSI.disableMouse + (tracking?.enable ?? ""))
        mouse = tracking
    }

    /// Leaves the final frame visible (inline) and returns the cursor to the shell.
    mutating func stop() throws {
        // Turn off input modes first, so the shell gets ordinary input back.
        var text = ""
        if mouse != nil { text += ANSI.disableMouse }
        if reportsFocus { text += ANSI.disableFocusReporting }
        if bracketedPaste { text += ANSI.disableBracketedPaste }
        mouse = nil
        reportsFocus = false
        bracketedPaste = false
        if isAltScreen {
            text += ANSI.exitAltScreen
            isAltScreen = false
            linesRendered = inlineLinesBeforeAltScreen
        }
        if linesRendered > 0 { text += "\r\n" }
        text += ANSI.showCursor
        isCursorHidden = false
        try output.write(text)
    }

    /// The modes in effect before ``suspend()``, which ``resume()`` turns back on.
    private var suspendedModes: (altScreen: Bool, cursorHidden: Bool, bracketedPaste: Bool, mouse: MouseTracking?, reportsFocus: Bool)?

    /// Hands the screen back as ``stop()`` does, for another process to use, remembering the
    /// modes to turn back on in ``resume()``.
    mutating func suspend() throws {
        guard suspendedModes == nil else { return }
        let modes = (isAltScreen, isCursorHidden, bracketedPaste, mouse, reportsFocus)
        try stop()
        suspendedModes = modes
    }

    /// Takes the screen back after ``suspend()``. What another process drew can't be known, so the
    /// next frame is drawn in full: inline, below where the cursor was left; full screen, on a
    /// cleared screen.
    mutating func resume() throws {
        guard let modes = suspendedModes else { return }
        suspendedModes = nil
        screenLines = []
        linesRendered = 0
        inlineLinesBeforeAltScreen = 0
        try start(altScreen: modes.altScreen, bracketedPaste: modes.bracketedPaste, mouse: modes.mouse, reportsFocus: modes.reportsFocus)
        if !modes.cursorHidden { try showCursor() }
    }

    mutating func render(_ view: String) throws {
        let (lines, widths) = layout(view)
        guard lines != screenLines || !pendingPrints.isEmpty else { return }

        var text = ""
        if !pendingPrints.isEmpty {
            text += moveToFrameTop() + ANSI.eraseBelow
            for line in pendingPrints {
                text += line + "\r\n"
            }
            pendingPrints.removeAll()
            screenLines = []
            linesRendered = 0
        } else {
            // Erase lines the new frame no longer covers, from the bottom up.
            let excess = max(0, linesRendered - lines.count)
            for _ in 0..<excess {
                text += ANSI.eraseLine + ANSI.cursorUp()
            }
            text += ANSI.cursorUp(min(linesRendered, lines.count) - 1) + "\r"
        }

        for (index, line) in lines.enumerated() {
            if index > 0 { text += "\r\n" }
            if index < screenLines.count && index < linesRendered && screenLines[index] == line { continue }
            text += line
            // Skip the erase when the line fills the row; it would delete the last column.
            if size.columns <= 0 || widths[index] < size.columns {
                text += ANSI.eraseLineRight
            }
        }

        try output.write(text)
        screenLines = lines
        linesRendered = lines.count
    }

    mutating func resize(_ size: Terminal.Size) {
        self.size = size
        screenLines = []
    }

    mutating func println(_ text: String) {
        guard !isAltScreen else { return }
        pendingPrints += splitLines(colorProfile.convert(text)).map { truncateToWidth(String($0)) }
    }

    mutating func enterAltScreen() throws {
        guard !isAltScreen else { return }
        inlineLinesBeforeAltScreen = linesRendered
        isAltScreen = true
        linesRendered = 0
        screenLines = []
        // Some terminals reset cursor visibility when switching screens.
        try output.write(ANSI.enterAltScreen + ANSI.clearScreen + (isCursorHidden ? ANSI.hideCursor : ""))
    }

    mutating func exitAltScreen() throws {
        guard isAltScreen else { return }
        isAltScreen = false
        linesRendered = inlineLinesBeforeAltScreen
        screenLines = []
        try output.write(ANSI.exitAltScreen + (isCursorHidden ? ANSI.hideCursor : ""))
    }

    mutating func clearScreen() throws {
        linesRendered = 0
        screenLines = []
        try output.write(ANSI.clearScreen)
    }

    mutating func hideCursor() throws {
        isCursorHidden = true
        try output.write(ANSI.hideCursor)
    }

    mutating func showCursor() throws {
        isCursorHidden = false
        try output.write(ANSI.showCursor)
    }

    func writeControlSequence(_ sequence: String) throws {
        try output.write(sequence)
    }

    func setWindowTitle(_ title: String) throws {
        try output.write(ANSI.setWindowTitle(title))
    }

    private func moveToFrameTop() -> String {
        ANSI.cursorUp(linesRendered - 1) + "\r"
    }

    /// The frame's lines, cut to the window, and each one's width.
    private func layout(_ view: String) -> (lines: [String], widths: [Int]) {
        var split = splitLines(colorProfile.convert(view))
        // Lines above the top of the screen can't be reached to redraw, so keep the bottom.
        if size.rows > 0 && split.count > size.rows {
            split.removeFirst(split.count - size.rows)
        }
        var lines: [String] = []
        var widths: [Int] = []
        lines.reserveCapacity(split.count)
        widths.reserveCapacity(split.count)
        for piece in split {
            // Views are laid out in the window's width, so lines rarely need cutting: measure first.
            var line = String(piece)
            var width = ANSI.displayWidth(line)
            if size.columns > 0 && width > size.columns {
                line = ANSI.truncate(line, toWidth: size.columns)
                width = ANSI.displayWidth(line)
            }
            lines.append(line)
            widths.append(width)
        }
        return (lines, widths)
    }

    private func splitLines(_ text: String) -> [Substring] {
        // "\r\n" is a single Character, so normalize it before splitting on "\n".
        let normalized = text.utf8.contains(UInt8(ascii: "\r")) && text.contains("\r\n") ? text.replacing("\r\n", with: "\n") : text
        return normalized.split(separator: "\n", omittingEmptySubsequences: false)
    }

    private func truncateToWidth(_ line: String) -> String {
        size.columns > 0 ? ANSI.truncate(line, toWidth: size.columns) : line
    }
}
