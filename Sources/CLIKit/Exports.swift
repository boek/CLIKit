// CLIKit is the one module a program imports. It re-exports the libraries it's built from:
//
// - LibCLI: programs, commands, subscriptions, rendering, and MainProgram (with ArgumentParser)
// - LibTUI and LibStyle: views, modifiers, styles, and layout
// - LibTerminal: keys, mouse events, colors, and the terminal itself
// - LibComponents: text input, lists, viewports, key bindings, and help
// - LibCLITesting: driving programs on a fake terminal in tests
@_exported public import LibCLI
@_exported public import LibCLITesting
@_exported public import LibComponents
@_exported public import LibStyle
@_exported public import LibTerminal
@_exported public import LibTUI
