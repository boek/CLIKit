// Programs only need `import LibCLI`: keys, mouse events, terminal queries, colors, and the
// terminal itself come from LibTerminal and are part of LibCLI's API.
@_exported public import LibTerminal
// Views, styles, and layout come from LibTUI (which includes LibStyle), so a program needs only LibCLI.
@_exported public import LibTUI
// Command-line arguments come from ArgumentParser: a MainProgram declares them with @Argument,
// @Option, and @Flag.
@_exported public import ArgumentParser
