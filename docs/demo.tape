# Records docs/demo.gif with VHS (https://github.com/charmbracelet/vhs).
#
#   swift build --product Picker && swift build --product Counter
#   vhs docs/demo.tape

Output docs/demo.gif

Set Shell "bash"
Set FontSize 18
Set Width 960
Set Height 540
Set Padding 24
Set TypingSpeed 80ms
Set Theme "Catppuccin Mocha"

Hide
Type "export PS1='$ ' && clear"
Enter
Show

Type ".build/debug/Counter"
Sleep 400ms
Enter
Sleep 1s
Up
Sleep 300ms
Up
Sleep 300ms
Up
Sleep 500ms
Space
Sleep 2.5s
Space
Sleep 600ms
Type "q"
Sleep 800ms

Type ".build/debug/Picker Swift Rust Go Zig Kotlin Elixir Haskell OCaml"
Sleep 400ms
Enter
Sleep 1s
Down
Sleep 300ms
Down
Sleep 500ms
Type "ka"
Sleep 800ms
Backspace
Backspace
Sleep 400ms
Type "o"
Sleep 800ms
Enter
Sleep 2s
