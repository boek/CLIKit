import Foundation
import LibCLI
import LibCLITesting
import LibTerminal
import Testing

private func options(_ terminal: TestTerminal, mouse: MouseTracking? = nil, bracketedPaste: Bool = true) -> ProgramOptions {
    var options = terminal.options
    options.handlesSignals = false
    options.mouse = mouse
    options.bracketedPaste = bracketedPaste
    return options
}

/// Records every message and quits when `quitWhen` says so.
private struct Probe: Program {
    var start: Command<String>?
    var subscriptions: [Subscription<String>] = []
    var quitWhen: @Sendable (String) -> Bool

    func initialize() -> ([String], Command<String>?) { ([], start) }

    func update(_ messages: inout [String], _ message: String) -> Command<String>? {
        messages.append(message)
        return quitWhen(message) ? .quit : nil
    }

    func view(_ messages: [String]) -> String { messages.last ?? "" }
}

private let keysAndPastes: [Subscription<String>] = [.keys { "key \($0)" }, .paste { "paste \($0)" }]

@Test func pastesArriveWhole() async throws {
    let live = TestTerminal(answers: [])
    live.type("a\u{1B}[200~two\nlines\u{1B}[201~q")

    let messages = try await Probe(subscriptions: keysAndPastes, quitWhen: { $0 == "key q" }).run(options(live))

    #expect(messages == ["key a", "paste two\nlines", "key q"])
    #expect(live.text.contains(ANSI.enableBracketedPaste))
    let output = live.text
    #expect(output.range(of: ANSI.disableBracketedPaste)!.lowerBound > output.range(of: ANSI.enableBracketedPaste)!.lowerBound,
            "Turned off again on exit")
}

@Test func pastesTypeKeysWithoutAPasteSubscription() async throws {
    let live = TestTerminal(answers: [])
    live.type("\u{1B}[200~hi\nq\u{1B}[201~")

    let messages = try await Probe(subscriptions: [.keys { "key \($0)" }], quitWhen: { $0 == "key q" }).run(options(live))

    #expect(messages == ["key h", "key i", "key enter", "key q"])
}

@Test func bracketedPasteCanBeTurnedOff() async throws {
    let live = TestTerminal(answers: [])
    live.type("q")
    _ = try await Probe(subscriptions: keysAndPastes, quitWhen: { _ in true }).run(options(live, bracketedPaste: false))
    #expect(!live.text.contains(ANSI.enableBracketedPaste))
}

@Test func mouseTrackingIsEnabledReportedAndRestored() async throws {
    let live = TestTerminal(answers: [])
    live.type("\u{1B}[<0;5;3M\u{1B}[<65;5;3M")
    let program = Probe(subscriptions: [.mouse { "\($0.action) \($0.button) \($0.column),\($0.row)" }],
                        quitWhen: { $0.hasPrefix("press wheelDown") })

    let messages = try await program.run(options(live, mouse: .clicks))

    #expect(messages == ["press left 4,2", "press wheelDown 4,2"])
    let output = live.text
    #expect(output.contains("\u{1B}[?1000h\u{1B}[?1006h"))
    #expect(output.contains(ANSI.disableMouse), "Tracking is turned off on exit")
    #expect(output.range(of: ANSI.disableMouse)!.lowerBound > output.range(of: "\u{1B}[?1000h")!.lowerBound)
}

@Test func mouseTrackingCanChangeWhileRunning() async throws {
    let live = TestTerminal(answers: [])
    let program = Probe(start: .sequence(.setMouseTracking(.allMotion), .message("done")), quitWhen: { $0 == "done" })

    _ = try await program.run(options(live))

    #expect(live.text.contains(ANSI.disableMouse + "\u{1B}[?1003h\u{1B}[?1006h"))
}

// MARK: Queries

private let kittyOK = "\u{1B}_Gi=31;OK\u{1B}\\"
private let attributes = "\u{1B}[?62;22c"

@Test func queriesDeliverTheTerminalsAnswer() async throws {
    let live = TestTerminal(answers: [.init(request: TerminalQuery.kittyGraphics.request, reply: kittyOK + attributes)])
    let program = Probe(start: .query(.kittyGraphics) { "answer \(String(describing: $0))" }, quitWhen: { $0.hasPrefix("answer") })

    let messages = try await program.run(options(live))

    #expect(messages == ["answer Optional(LibTerminal.TerminalReply.kittyGraphics(imageID: Optional(31), message: \"OK\"))"])
    #expect(live.text.contains(TerminalQuery.kittyGraphics.request + ANSI.requestDeviceAttributes),
            "Each query is followed by the device attributes sentinel")
}

@Test func unsupportedQueriesResolveAtTheSentinelNotTheTimeout() async throws {
    // This terminal ignores the kitty query and answers only device attributes.
    let live = TestTerminal(answers: [.init(request: ANSI.requestDeviceAttributes, reply: attributes)])
    let program = Probe(start: .query(.kittyGraphics, timeout: .seconds(30)) { "answer \(String(describing: $0))" },
                        quitWhen: { $0.hasPrefix("answer") })

    let clock = ContinuousClock()
    let started = clock.now
    let messages = try await program.run(options(live))

    #expect(messages == ["answer nil"])
    #expect(clock.now - started < .seconds(5))
}

@Test func queriesTimeOutWhenTheTerminalIsSilent() async throws {
    let live = TestTerminal(answers: [])
    let program = Probe(start: .query(.backgroundColor, timeout: .milliseconds(100)) { "answer \(String(describing: $0))" },
                        quitWhen: { $0.hasPrefix("answer") })

    let messages = try await program.run(options(live))

    #expect(messages == ["answer nil"])
}

@Test func deviceAttributesAreTheirOwnAnswer() async throws {
    let live = TestTerminal(answers: [.init(request: ANSI.requestDeviceAttributes, reply: attributes)])
    let program = Probe(start: .query(.deviceAttributes) { "answer \(String(describing: $0))" }, quitWhen: { $0.hasPrefix("answer") })

    let messages = try await program.run(options(live))

    #expect(messages == ["answer Optional(LibTerminal.TerminalReply.deviceAttributes([62, 22]))"])
    #expect(!live.text.contains(ANSI.requestDeviceAttributes + ANSI.requestDeviceAttributes), "No extra sentinel")
}

@Test func queriesInFlightDontKeepTheProgramRunning() async throws {
    let live = TestTerminal(answers: [])
    let program = Probe(start: .batch(.query(.backgroundColor, timeout: .seconds(60)) { _ in "late" }, .message("quit")),
                        quitWhen: { $0 == "quit" })

    let messages = try await program.run(options(live))

    #expect(messages == ["quit"])
}

// MARK: Mouse regions

/// Records the regions under each click. A popup covers the right half of the first row.
private struct Clicker: Program {
    enum Message: Sendable {
        case click([String])
        case quit
    }

    func initialize() -> ([[String]], Command<Message>?) { ([], nil) }

    func update(_ clicks: inout [[String]], _ message: Message) -> Command<Message>? {
        switch message {
        case .click(let regions): clicks.append(regions)
        case .quit: return .quit
        }
        return nil
    }

    func view(_ clicks: [[String]]) -> some View {
        VStack(alignment: .leading) {
            Text("left right").mouseRegion("first")
            Text("second").mouseRegion("second").padding(.leading, 2)
            Text("clicks: \(clicks.count)")
        }
        .overlay(alignment: .topTrailing) { Text("POP").mouseRegion("popup") }
        .mouseRegion("screen")
    }

    var subscriptions: [Subscription<Message>] {
        [
            .mouse { $0.action == .press ? .click($0.regions.map(\.description)) : nil },
            .keys { $0 == .character("q") ? .quit : nil },
        ]
    }
}

@Test func mouseEventsCarryTheRegionsDrawnUnderThem() async throws {
    let live = TestTerminal(size: .init(rows: 5, columns: 20), answers: [])
    var options = options(live, mouse: .clicks)
    options.altScreen = true
    let clicks = try await live.run(Clicker(), options: options) { terminal in
        try await terminal.waitFor(text: "clicks: 0")
        terminal.click(column: 0, row: 0)
        terminal.click(column: 3, row: 1)
        terminal.click(column: 0, row: 1)
        terminal.click(column: 9, row: 0)
        terminal.click(column: 15, row: 4)
        try await terminal.waitFor(text: "clicks: 5")
        terminal.press(.character("q"))
    }
    #expect(clicks == [
        ["first", "screen"],
        ["second", "screen"],
        ["screen"],
        ["popup", "screen"],
        [],
    ])
}

@Test func windowSizesFallBackTo80By24() async throws {
    let live = TestTerminal(size: .init(rows: 0, columns: 0), answers: [])
    let messages = try await Probe(
        start: .sequence(.windowSize, .message("done")),
        subscriptions: [.windowSize { "\($0.columns)×\($0.rows)" }],
        quitWhen: { $0 == "done" }
    ).run(options(live))
    #expect(messages.first == "80×24", "A terminal that reports no size gets the usual default")
}
