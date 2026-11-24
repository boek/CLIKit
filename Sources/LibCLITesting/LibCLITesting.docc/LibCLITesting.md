# ``LibCLITesting``

Test terminal programs by driving them the way a user would.

## Overview

There are two levels to test a program at. Because `update` and `view` are pure, most behavior can
be tested by calling them directly with messages and checking the model or the view's text. For
everything between the program and the terminal, such as key decoding, timing, commands finishing,
terminal queries, and what actually ends up on screen, run the program on a ``TestTerminal``.

```swift
@Test func searchesAndPlays() async throws {
    let terminal = TestTerminal(size: .init(rows: 20, columns: 70))

    let model = try await terminal.run(App(music: FakeMusic())) { terminal in
        try await terminal.waitFor(text: "Search")
        terminal.type("in rainbows")
        terminal.press(.enter)
        try await terminal.waitFor(text: "Albums matching")
        terminal.press(.enter)
        let playing = try await terminal.waitFor(text: "▶ Playing")
        #expect(try Snapshots().verify(playing.text, named: "playing") == .matched)
        terminal.press(.character("q"))
    }

    #expect(model.screen == .nowPlaying)
}
```

### Waiting instead of sleeping

Programs do work asynchronously, so a script shouldn't press the next key until the last one has had
its effect. ``TestTerminal/waitFor(text:timeout:)`` and ``TestTerminal/waitFor(_:timeout:_:)`` wait
until the screen shows what you expect. When they time out, the error includes the screen, so a
failure shows what the program was doing.

``TestTerminal/run(_:options:timeout:script:)`` runs the program and the script together. If the
script throws, or the program is still running when time runs out, the program is interrupted and
the test fails with that error rather than hanging. For a `MainProgram`, use
``TestTerminal/run(_:timeout:script:)``, which runs it with its own options, such as the alternate
screen and mouse tracking, so the test sees what users see.

### A realistic terminal

A ``TestTerminal`` behaves like a real one in the ways programs depend on:

- Its input stays open until ``TestTerminal/closeInput()``, which quits a running program as a
  terminal hanging up does.
- It answers device attributes requests, and any other ``TestTerminal/Answer``s you give it, so
  terminal queries resolve as they would in a terminal that does or doesn't support them.
- ``TestTerminal/resize(rows:columns:)`` and ``TestTerminal/raise(_:)`` deliver window changes and
  signals.
- Input helpers send the bytes a terminal would: ``TestTerminal/press(_:)``,
  ``TestTerminal/paste(_:)``, ``TestTerminal/click(column:row:)``, and ``TestTerminal/send(_:)``.

### Checking the screen

``Screen`` replays everything the program wrote, including cursor movement, erasing, and the
alternate screen, into plain text. Leaving the alternate screen restores what was there before, so
after a program quits, ``TestTerminal/screen`` shows what's left in the user's shell.

``Snapshots`` compares text with reference files stored beside the test. A missing reference is
recorded on the first run, and `SNAPSHOT_RECORD=1` re-records them all after an intentional change.

### Checking commands

Test `update` directly by inspecting the command it returns, optional or not:
``InspectableCommand/controlSequences``, ``InspectableCommand/queries``,
``InspectableCommand/quits``, ``InspectableCommand/exit``, and ``InspectableCommand/messages()``,
which runs the command's work and returns the messages it produces.

```swift
let command = program.update(&model, .key(.enter))
#expect(await command.messages() == [.searched(["Abbey Road"])])
#expect(!command.quits)
```

## Topics

### Running programs

- ``TestTerminal``

### Checking output

- ``Screen``
- ``Snapshots``
- ``InspectableCommand``
