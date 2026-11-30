# Changelog

CLIKit follows [semantic versioning](https://semver.org). Each release is a git tag.

## Unreleased: 3.0.0

### Breaking

- The testing helpers are a separate product. Test targets depend on
  `.product(name: "CLIKitTesting", package: "CLIKit")` and `import CLIKitTesting`; `import CLIKit`
  no longer brings in `TestTerminal`, `Screen`, and `Snapshots`, so apps don't ship them.

### Other

- Released under the MIT license.
- CI on macOS and Linux, and documentation on the Swift Package Index.

## 2.2.0

- CLIKitMarkdown draws wikilinks: `[[Page]]` as `Page` and `[[Page|alias]]` as `alias`, in
  `MarkdownTheme.wikiLink`, bold yellow by default. Turn it off with
  `MarkdownRenderer.parsesWikiLinks`.
- Headings and finished tasks render their inline markup, so emphasis, code, and links in them
  are styled.

## 2.1.0

- `TerminalActions.suspend(_:)` hands the terminal to other code while an app keeps its state;
  `runInForeground(_:arguments:)` runs a program such as an editor in the terminal's foreground,
  and `suspendToShell()` does what Ctrl-Z does in a shell.
- `ANSI.segments(_:)`, `ANSI.Segment`, and `ANSI.strip(_:)` are public.
- `Text.plainText`, `width`, `wrapped(toWidth:)`, and `truncated(toWidth:ellipsis:)`;
  `Viewport` shows `[Text]`; `Style.adding(_:)` is public.
- `App.runScene(on:)` can be customized, and `App.reportEnd(_:on:)` is public.
- New product: CLIKitMarkdown, Markdown rendered as lines of styled `Text`.

## 2.0.0

A SwiftUI-style lifecycle replaces the Elm-style `Program` API. See *Migrating from CLIKit 1.0* in
LibCLI's documentation.

- `App`, `Window`, and scene modifiers; `@State`, `@Binding`, `@Environment`, `@FocusState`; event
  and lifecycle modifiers such as `.onKeyPress`, `.task`, and `.onChange`.
- `TextField`, `List`, and `Viewport` are views bound to state.
- LibStyle is folded into LibTUI, and `KeyBinding` moved to LibTUI.
- Faster rendering and text layout.

## 1.0.0

The first release: an Elm-style `Program` with commands and subscriptions, LibStyle for layout and
styles, components, and a fake terminal for tests.
