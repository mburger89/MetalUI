// SwiftUI probe P2: double tap, triple tap, tap in a selection, long press and swipe in a `TextField` on iOS
// (iOS stage 2, Task 2, 2026-12-17). Evidence for spec S2..S4; T7 takes the stable rows.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p2-tap-gestures "UT-T2" [P2Tests/testGestures,...]
//   (testGestures, testTripleTap, testLongPressOffsets). Text "hello wonderful world" (offsets: hello 0..5,
//   wonderful 6..15, world 16..21), tap points from P1's boundary geometry; each gesture starts from a fresh launch.
//
// FINDINGS (iPhone 17, iOS 27.2; stable = identical in every run; runs r1, r2, r5, r6 of testGestures, r3, r4 of the others):
// - Stable, every run: a double tap on the space between hello and wonderful selects "hello" (0,5); a double tap past
//   the end of the text selects the last word "world" (16,21), focused or not; a double tap in "world" selects it.
//   A tap inside a selection keeps it (6,15). A tap outside a selection after a double tap collapses to a caret (5,5).
//   A long press (focused or not) puts the caret and shows the loupe, no menu: at b10-6 .. b10+0 it is 9, at b10+3 and
//   +6 it is 10 (b10 is the caret x of offset 10, inside "wonderful"; a long press rounds to the NEAREST boundary
//   (P1's single tap goes to a word edge); the long press at x of c10 gave 9, at b10+3 gave 10). A long press then drag to
//   offset 17 ends with a caret at 16 (no selection). A horizontal swipe in the field changes nothing (caret stays 21,
//   no scrolling, no focus change when unfocused).
// - A triple tap on the field's centre (centred text, one tap(withNumberOfTaps: 3) call), focused or not: selects the
//   whole line (0,21) with the menu Cut, Copy, Look Up, AutoFill. A double tap on the same centre selects "wonderful".
// - NOT stable (the two runs disagree, so no rule is recorded): a double tap on a word chosen by coordinate. The same
//   double tap in "wonderful" selected "wonderful" in r2, r6 but "world" in r5 and a caret at 15 in r1 (unfocused);
//   in "hello" it selected hello (r1, r6) or world (r2, r5); on the last letter of wonderful: world (r1), wonderful (r2,
//   r5, r6). Loads at the start of the runs were 27 (r5), 41 (r6), above 100 for r1 and r2. The sequence appears to be
//   read as a double tap when a SECOND tap lands within the system's double-tap interval AFTER the first has moved the
//   caret, and the simulator's timing at those loads varies, so the words picked by r2/r5 are 'the second tap saw the
//   caret moved by the first, then the system extended from there'. Not concluded: the two taps' relative coordinates
//   are the same and the selection still varies. T7 should treat double tap -> word as the rule and test it only
//   with the stable arms above.
// - The edit menu after a selection: Cut, Copy, Look Up, AutoFill (r1..r6, once Replace... in r5 on "world"); after a
//   triple tap or a tap on a caret: Select, Select All, AutoFill. The set varies with timing, no rule.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 27..185 (above).
//
// OUTPUT (r6, testGestures; `sel=a,b` is the selected UTF-16 range after the gesture):
// P2 double-tap unfocused in wonderful [from u-end: sel=21,21 bind=21,21 fr=0] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused in wonderful [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused in hello [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=0,5 bind=0,5 fr=1 text="hello" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused in world [from f-start: sel=0,0 bind=0,0 fr=1] -> sel=16,21 bind=16,21 fr=1 text="world" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused first letter of wonderful [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=16,21 bind=16,21 fr=1 text="world" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused last letter of wonderful [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused on the space 5-6 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=0,5 bind=0,5 fr=1 text="hello" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused past the end [from f-start: sel=0,0 bind=0,0 fr=1] -> sel=16,21 bind=16,21 fr=1 text="world" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap unfocused past the end [from u-start: sel=0,0 bind=0,0 fr=0] -> sel=16,21 bind=16,21 fr=1 text="world" menu=Cut,Copy,Replace…,AutoFill
// P2 triple-tap focused in wonderful [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=-
// P2 triple-tap unfocused in wonderful [from u-end: sel=21,21 bind=21,21 fr=0] -> sel=15,15 bind=15,15 fr=1 menu=-
// P2 tap inside the selection of wonderful [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=-
// P2 tap outside the selection after a double tap [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=5,5 bind=5,5 fr=1 menu=Select,Select All,AutoFill
// P2 long-press focused at 10 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=9,9 bind=9,9 fr=1 menu=-
// P2 long-press unfocused at 10 [from u-end: sel=21,21 bind=21,21 fr=0] -> sel=9,9 bind=9,9 fr=1 menu=-
// P2 long-press at 3 then drag to 17 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=16,16 bind=16,16 fr=1 menu=-
// P2 swipe 3 to 17 focused [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=21,21 bind=21,21 fr=1 menu=-
// P2 swipe 3 to 17 unfocused [from u-end: sel=21,21 bind=21,21 fr=0] -> sel=21,21 bind=21,21 fr=0 menu=-
// P2 long-press focused at b10 -6 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=9,9 bind=9,9 fr=1 menu=-
// P2 long-press focused at b10 -3 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=9,9 bind=9,9 fr=1 menu=-
// P2 long-press focused at b10 +0 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=9,9 bind=9,9 fr=1 menu=-
// P2 long-press focused at b10 +3 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=10,10 bind=10,10 fr=1 menu=-
// P2 long-press focused at b10 +6 [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=10,10 bind=10,10 fr=1 menu=-
// P2 triple-tap focused at the centre [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=0,21 bind=0,21 fr=1 text="hello wonderful world" menu=Cut,Copy,Look Up,AutoFill
// P2 triple-tap unfocused at the centre [from u-end: sel=21,21 bind=21,21 fr=0] -> sel=0,21 bind=0,21 fr=1 text="hello wonderful world" menu=Cut,Copy,Look Up,AutoFill
// P2 double-tap focused at the centre [from f-end: sel=21,21 bind=21,21 fr=1] -> sel=6,15 bind=6,15 fr=1 text="wonderful" menu=Cut,Copy,Look Up,AutoFill

