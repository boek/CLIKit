// CLIKit is the one module a program imports. It re-exports the libraries it's built from:
//
// - LibCLI: apps, scenes, the runtime, and environment actions (with ArgumentParser)
// - LibTUI: views, state, modifiers, styles, and layout
// - LibTerminal: keys, mouse events, colors, and the terminal itself
// - LibComponents: text fields, lists, viewports, and key help
// - LibCLITesting: driving apps on a fake terminal in tests
@_exported public import LibCLI
@_exported public import LibCLITesting
@_exported public import LibComponents
@_exported public import LibTerminal
@_exported public import LibTUI
