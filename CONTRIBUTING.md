# Contributing

Thanks for helping. Bug reports, fixes, and ideas are all welcome.

## Before you start

For anything larger than a small fix, open an issue first to talk about the change. CLIKit's API
follows SwiftUI wherever a terminal allows, so the question is usually "what would SwiftUI call
this?"

## Building and testing

You need Swift 6.2 or later. On macOS, version 14 or later.

```sh
swift build
swift test
```

Snapshot tests keep reference screens in `__Snapshots__` folders beside the tests. After an
intentional change to what a screen shows, re-record them with `SNAPSHOT_RECORD=1 swift test` and
check the diff.

Try UI changes in a real terminal too:

```sh
swift run Counter
swift run Picker Swift Rust Go Zig
swift run Pager README.md
```

## Pull requests

- Keep each pull request to one change, with tests for what it fixes or adds.
- `swift test` should pass with no new warnings. CI runs it on macOS and Linux.
- Document public API with doc comments, and update the DocC articles when behavior changes.
- Side effects belong in view tasks and handlers (`.task`, `.onKeyPress`, environment actions),
  not in setup hooks that run before the app starts.
- Add a line to the Unreleased section of `CHANGELOG.md` for anything users would notice.

## Layout

| Module | Contains |
|---|---|
| `LibTerminal` | The terminal: raw mode, input decoding, escape sequences, colors, images |
| `LibTUI` | Views, layout, state, environment, events |
| `LibCLI` | `App`, scenes, the run loop, rendering, environment actions |
| `LibComponents` | `TextField`, `List`, `Viewport`, `Keymap`, `Help` |
| `LibCLITesting` | `TestTerminal`, `Screen`, `Snapshots` |
| `CLIKitMarkdown` | Markdown rendered as styled `Text` |
| `CLIKit`, `CLIKitTesting` | Umbrella modules that re-export the libraries above |

By contributing, you agree that your contributions are licensed under the MIT license.
