# ``LibCLITesting``

Test terminal apps by driving them the way a user would.

## Overview

Depend on the `CLIKitTesting` product from your test target and `import CLIKitTesting`.

Run an app, a scene, or a single view on a ``TestTerminal`` while a script types keys and waits for
the screen to change. Everything between the views and the terminal is real: key decoding, focus,
tasks finishing, terminal queries, and what actually ends up on screen.

```swift
@Test func searchesAndPlays() async throws {
    let terminal = TestTerminal(size: .init(rows: 20, columns: 70))

    try await terminal.run(LibraryView().environment(Library(music: FakeMusic()))) { terminal in
        try await terminal.waitFor(text: "Search")
        terminal.type("in rainbows")
        terminal.press(.enter)
        try await terminal.waitFor(text: "Albums matching")
        terminal.press(.enter)
        let playing = try await terminal.waitFor(text: "▶ Playing")
        #expect(try Snapshots().verify(playing.text, named: "playing") == .matched)
        terminal.press(.character("q"))
    }
}
```

State is private to views, as in SwiftUI, so tests check the screen. To check a model directly,
keep it in an `@Observable` object the test creates and passes in.

### Waiting instead of sleeping

Apps do work asynchronously, so a script shouldn't press the next key until the last one has had
its effect. ``TestTerminal/waitFor(text:timeout:)`` and ``TestTerminal/waitFor(_:timeout:_:)`` wait
until the screen shows what you expect. When they time out, the error includes the screen, so a
failure shows what the app was doing.

`run` runs the app and the script together, drawing every change right away in 24-bit color so
output doesn't depend on timing or the environment. If the script throws, or the app is still
running when time runs out, the app is interrupted and the test fails with that error rather than
hanging. Run a whole ``LibCLI/App`` from command-line arguments with
``TestTerminal/run(_:arguments:timeout:script:)``, so the test sees the scene users see, full screen
and mouse included.

### A realistic terminal

A ``TestTerminal`` behaves like a real one in the ways apps depend on:

- Its input stays open until ``TestTerminal/closeInput()``, which quits a running app as a
  terminal hanging up does.
- It answers device attributes requests, and any other ``TestTerminal/Answer``s you give it, so
  terminal queries resolve as they would in a terminal that does or doesn't support them.
- ``TestTerminal/resize(rows:columns:)`` and ``TestTerminal/raise(_:)`` deliver window changes and
  signals.
- Input helpers send the bytes a terminal would: ``TestTerminal/press(_:)``,
  ``TestTerminal/paste(_:)``, ``TestTerminal/click(column:row:)``, and ``TestTerminal/send(_:)``.

### Checking the screen

``Screen`` replays everything the app wrote, including cursor movement, erasing, and the
alternate screen, into plain text. Leaving the alternate screen restores what was there before, so
after an app quits, ``TestTerminal/screen`` shows what's left in the user's shell.

``Snapshots`` compares text with reference files stored beside the test. A missing reference is
recorded on the first run, and `SNAPSHOT_RECORD=1` re-records them all after an intentional change.

## Topics

### Running apps

- ``TestTerminal``

### Checking output

- ``Screen``
- ``Snapshots``
