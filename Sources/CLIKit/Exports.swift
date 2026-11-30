// CLIKit is the one module a program imports. It re-exports the libraries it's built from:
//
// - LibCLI: apps, scenes, the runtime, and environment actions (with ArgumentParser)
// - LibTUI: views, state, modifiers, styles, and layout
// - LibTerminal: keys, mouse events, colors, and the terminal itself
// - LibComponents: text fields, lists, viewports, and key help
//
// The testing helpers are a separate product, CLIKitTesting, so they aren't built into apps.
@_exported public import LibCLI
@_exported public import LibComponents
@_exported public import LibTerminal
@_exported public import LibTUI
