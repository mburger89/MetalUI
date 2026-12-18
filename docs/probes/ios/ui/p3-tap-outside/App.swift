// SwiftUI probe P3: does a tap outside a focused `TextField` dismiss the keyboard or move the focus on iOS
// (iOS stage 2, Task 2, 2026-12-17). Evidence for spec S5 (no tap-outside dismissal); T7 takes this.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p3-tap-outside "UT-T2"
// Two fields A and B, plain Text, a Button, a Toggle, a `.onTapGesture` area, an inert Color, a List, a ScrollView.
// The test focuses A, taps the centre of each target and logs the focus, the software keyboard and the counters.
//
// FINDINGS (iPhone 17, iOS 27.2; runs r1, r2, r3 identical):
// - A tap on another `TextField` moves the focus to it and the keyboard stays up.
// - A tap on plain text, a Button, a Toggle's row middle, a tap-gesture area, an inert Color, a List row, a ScrollView
//   and empty space leaves A focused and the keyboard showing (kb=1 every time). Nothing outside a field dismisses it.
// - The counter `taps` rose on the plain text, button, toggle and tapArea taps (1, 2, 3, 4) and the toggle stayed
//   off: the counter is incremented by the Button and the tapArea only, and the stack's frame centres of "plain"
//   and "toggle" fall inside the Button and the tap area respectively as laid out (screenshots p3-after-*.png
//   show the plain text at y 148, the button at 177, the toggle at 208). So the plain-text and toggle taps may have
//   hit a neighbour: this arm's targets are not exact, only the whole set "anything outside" is measured.
//   The inert colour, the List, the ScrollView and the empty space did not count.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 70..185.
//
// OUTPUT (r2):
// P3 tap B at (201,119) [fr=A focus=1 on=false taps=0 kb=1] -> fr=B focus=2 on=false taps=0 kb=1
// P3 tap plain at (201,152) [fr=A focus=1 on=false taps=0 kb=1] -> fr=A focus=1 on=false taps=1 kb=1
// P3 tap button at (200,178) [fr=A focus=1 on=false taps=1 kb=1] -> fr=A focus=1 on=false taps=2 kb=1
// P3 tap toggle at (201,208) [fr=A focus=1 on=false taps=2 kb=1] -> fr=A focus=1 on=false taps=3 kb=1
// P3 tap tapArea at (201,248) [fr=A focus=1 on=false taps=3 kb=1] -> fr=A focus=1 on=false taps=4 kb=1
// P3 tap inert at (201,294) [fr=A focus=1 on=false taps=4 kb=1] -> fr=A focus=1 on=false taps=4 kb=1
// P3 tap list at (201,360) [fr=A focus=1 on=false taps=4 kb=1] -> fr=A focus=1 on=false taps=4 kb=1
// P3 tap scroll at (201,441) [fr=A focus=1 on=false taps=4 kb=1] -> fr=A focus=1 on=false taps=4 kb=1
// P3 tap spacer (200,330) -> fr=A focus=1 on=false taps=4 kb=1

