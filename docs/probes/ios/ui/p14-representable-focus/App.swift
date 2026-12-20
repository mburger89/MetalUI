// SwiftUI probe P14: focus and the keyboard with a representable UITextField (iOS stage 5, Task L0, 2026-12-20). Evidence for the rulings the spec's section 12 names.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p14-representable-focus <UDID>   (a fresh simulator per run for p14: typeKey leaves a device without a software keyboard)
//
// FINDINGS:
// - UK1 (UR-H 10.1). A tap on the representable UITextField makes SwiftUI's @FocusState follow (a to rep) and calls its becomeFirstResponder; a tap on a SwiftUI field resigns it and moves the state away. A hosted UITextField joins SwiftUI focus on its own.
// - UK2 (UR-H 10.2). Writing focus = .rep makes SwiftUI call becomeFirstResponder on the UITextField (didBeginEditing RepField); focus = .b resigns it; clearing the state resigns it.
// - UK3 (UR-H 10.2). Moving focus between the representable and SwiftUI fields, by tap or by write, keeps the keyboard up: WillChangeFrame, WillShow and DidShow repeat with NO WillHide in between. Only clearing focus hides it (WillHide, DidHide).
// - UK4 (UR-H 10.4). A hardware Tab typed in the representable field reaches its pressesBegan first (key "\t"), inserts nothing, and moves focus to the next field in view order (rep to B, B wraps to A); Shift-Tab goes back (A to B wrapping, then B to the representable on the phone). On the iPad the second Shift-Tab (B to rep) did nothing, in both runs (XCUITest dropping the key is possible, not shown). The field passes Tab on.
// - UK5 (UR-H 10.4, spec Q3). FLAG: with the representable field first responder, a Button.keyboardShortcut("k") on command-K fires (and the field's pressesBegan also saw the key), but a Button shortcut on command-A does NOT fire (cmdA stays 0): the field's own select-all runs (typing "z" afterwards leaves "Z"), with and without the shortcut. So the first responder's editing chords win over a SwiftUI shortcut, unlike macOS NV-H where menu items and Button shortcuts run first; a non-editing chord (command-K) reaches the shortcut. On the iPad run 2 the command-A press never reached the app (field "helloz"), so only run 1 shows the select-all there.
// - UK6 (UR-H 10.4). An ancestor onKeyPress sees a plain key typed into the representable field, down and up, after the field's own pressesBegan; returning .handled keeps the text out of the field ("hello" stays), .ignored lets it in ("helloy"). SwiftUI offers plain keys to the ancestor and honours .handled: the spec's before-the-view order holds for plain keys.
// - UK7 (UR-H 10.3, 1213). iPhone: a representable field at content y 650 (screen y about 697) under a keyboard whose top is 516: SwiftUI's ScrollView scrolls it into view (offset -47 to 178, +225) so the field ends exactly at the keyboard's top (field 472 to 516, no gap), and the content moved only with the scroll (the end marker 1241 to 1016). iPad: the field (682 to 726) is above the keyboard (top 843): no scroll, so nothing measured there.
//
// RECORDED 2026-12-20, iOS Simulator 27.3 (iPhone 17e and iPad (A16), both made for this run), Xcode 27.3 (27C47) / Apple Swift 6.4, by docs/probes/ios/run-ui-probe.sh;
// the machine was loaded (load average 80 to 550), which moves the millisecond figures below, not the structure.
// Run 2 equals run 1 on the iPhone; on the iPad it differs only in UK5a: the command-A press did not arrive (see UK5). The hardware keys went through XCUIElement.typeKey with the Simulator's hardware keyboard disconnected (the script keeps it off): the keyboard notifications flicker around each typeKey, so the log shows them only for the tap and write arms (uk1, uk7).
//
// OUTPUT, run 1, verbatim (log lines the app and the test wrote, in order; t= is CACurrentMediaTime in seconds).
// ---- iPhone 17e ----
// P14 ===== case uk1
// P14 TEST --- tap SwiftUI field A
// P14 t=943308.392 didBeginEditing UIKitTextField id=fa
// P14 t=943309.811 focus nil -> Optional(ProbeApp.F.a)
// P14 t=943310.061 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943310.062 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943310.515 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=a keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap representable field (@FocusState follows?)
// P14 t=943311.262 didEndEditing UIKitTextField id=fa
// P14 t=943311.275 didBeginEditing RepField id=repfield
// P14 t=943311.297 repfield becomeFirstResponder -> true
// P14 t=943311.382 focus Optional(ProbeApp.F.a) -> Optional(ProbeApp.F.rep)
// P14 t=943311.606 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943311.608 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943312.030 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=a keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap SwiftUI field B (keyboard stays up?)
// P14 t=943312.755 didEndEditing RepField id=repfield
// P14 t=943312.755 repfield resignFirstResponder -> true
// P14 t=943312.757 didBeginEditing UIKitTextField id=fb
// P14 t=943312.888 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 t=943312.914 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943312.914 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943313.305 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: focus = .rep (write focuses the UITextField?)
// P14 t=943314.384 button: focus = .rep
// P14 t=943314.389 didEndEditing UIKitTextField id=fb
// P14 t=943314.390 didBeginEditing RepField id=repfield
// P14 t=943314.412 repfield becomeFirstResponder -> true
// P14 t=943314.419 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.rep)
// P14 t=943314.446 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943314.446 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943314.998 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: focus = .b
// P14 t=943315.822 didEndEditing RepField id=repfield
// P14 t=943315.822 repfield resignFirstResponder -> true
// P14 t=943316.001 didBeginEditing UIKitTextField id=fb
// P14 t=943316.181 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 t=943316.208 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943316.208 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943316.894 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap representable field again
// P14 t=943318.438 didEndEditing UIKitTextField id=fb
// P14 t=943318.440 didBeginEditing RepField id=repfield
// P14 t=943318.469 repfield becomeFirstResponder -> true
// P14 t=943318.510 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.rep)
// P14 t=943318.698 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943318.698 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943319.106 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: clear focus
// P14 t=943319.992 keyboard WillChangeFrame end=0.00 844.00 390.00 328.00
// P14 t=943319.993 keyboard WillHide end=0.00 844.00 390.00 328.00
// P14 t=943319.996 didEndEditing RepField id=repfield
// P14 t=943319.996 repfield resignFirstResponder -> true
// P14 t=943320.000 focus Optional(ProbeApp.F.rep) -> nil
// P14 t=943320.389 keyboard DidHide end=0.00 844.00 390.00 328.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=nil keys=0 cmdK=0 cmdA=0] keyboardShown=false
// P14 ===== case uk4
// P14 TEST --- tap representable field
// P14 t=943331.396 didBeginEditing RepField id=repfield
// P14 t=943331.581 repfield becomeFirstResponder -> true
// P14 t=943331.675 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Tab (rep -> next?)
// P14 t=943333.119 repfield pressesBegan key=	 mods=0
// P14 t=943333.202 didEndEditing RepField id=repfield
// P14 t=943333.202 repfield resignFirstResponder -> true
// P14 t=943333.208 didBeginEditing UIKitTextField id=fb
// P14 t=943333.270 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Tab again
// P14 t=943334.983 didEndEditing UIKitTextField id=fb
// P14 t=943334.985 didBeginEditing UIKitTextField id=fa
// P14 t=943335.015 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.a)
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=a keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Shift-Tab
// P14 t=943336.432 didEndEditing UIKitTextField id=fa
// P14 t=943336.435 didBeginEditing UIKitTextField id=fb
// P14 t=943336.462 focus Optional(ProbeApp.F.a) -> Optional(ProbeApp.F.b)
// P14 TEST status [focus=a keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Shift-Tab again
// P14 t=943338.263 didEndEditing UIKitTextField id=fb
// P14 t=943338.265 didBeginEditing RepField id=repfield
// P14 t=943338.283 repfield becomeFirstResponder -> true
// P14 t=943338.338 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 ===== case uk5a
// P14 TEST --- tap rep field
// P14 t=943347.015 didBeginEditing RepField id=repfield
// P14 t=943347.129 repfield becomeFirstResponder -> true
// P14 t=943347.173 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-K (Button shortcut)
// P14 t=943348.420 repfield pressesBegan key=k mods=1048576
// P14 t=943348.440 SHORTCUT cmd-K fired
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-A (Button shortcut on cmd-A exists)
// P14 t=943350.220 repfield pressesBegan key= mods=1048576
// P14 t=943350.223 repfield pressesBegan key=a mods=1048576
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- type z (replaces the text only if cmd-A selected it)
// P14 t=943352.090 repfield pressesBegan key=z mods=0
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST rep field value after cmd-A, z: Optional(Z)
// P14 ===== case uk5b
// P14 TEST --- tap rep field
// P14 t=943361.710 didBeginEditing RepField id=repfield
// P14 t=943361.802 repfield becomeFirstResponder -> true
// P14 t=943361.852 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-K
// P14 t=943362.999 repfield pressesBegan key=k mods=1048576
// P14 t=943363.040 SHORTCUT cmd-K fired
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-A (no shortcut: select all?)
// P14 t=943364.838 repfield pressesBegan key= mods=1048576
// P14 t=943364.854 repfield pressesBegan key=a mods=1048576
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- type z (replaces the text only if cmd-A selected it)
// P14 t=943366.662 repfield pressesBegan key=z mods=0
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST rep field value: Optional(Z)
// P14 ===== case uk6
// P14 TEST --- tap rep field
// P14 t=943372.557 didBeginEditing RepField id=repfield
// P14 t=943372.662 repfield becomeFirstResponder -> true
// P14 t=943372.708 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware x (ancestor returns .handled)
// P14 t=943373.864 repfield pressesBegan key=x mods=0
// P14 t=943373.867 ancestor onKeyPress key=x phase=.down
// P14 t=943373.879 ancestor onKeyPress key=x phase=.up
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=2 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST rep value after x: Optional(hello)
// P14 TEST --- hardware y (ancestor returns .ignored)
// P14 t=943375.671 repfield pressesBegan key=y mods=0
// P14 t=943375.672 ancestor onKeyPress key=y phase=.down
// P14 t=943375.785 ancestor onKeyPress key=y phase=.up
// P14 TEST status [focus=rep keys=2 cmdK=0 cmdA=0] -> [focus=rep keys=4 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST rep value after y: Optional(helloy)
// P14 ===== case uk7
// P14 TEST before: offset=-47 repFrame=0.0 0.0 0.0 0.0 redMinY=1241.0
// P14 t=943385.930 didBeginEditing RepField id=repfield
// P14 t=943386.056 repfield becomeFirstResponder -> true
// P14 t=943386.206 keyboard WillChangeFrame end=0.00 516.00 390.00 328.00
// P14 t=943386.207 keyboard WillShow end=0.00 516.00 390.00 328.00
// P14 t=943386.618 keyboard DidShow end=0.00 516.00 390.00 328.00
// P14 TEST after tap (keyboard up): offset=178 repFrame=0.0 0.0 0.0 0.0 redMinY=1016.0 repFrame=(16.0, 472.0, 358.0, 44.0) keyboardFrame=(0.0, 560.0, 390.0, 226.0)
// ---- iPad (A16) ----
// P14 t=943754.606 keyboard WillChangeFrame end=0.00 1180.00 820.00 0.00
// P14 t=943754.606 keyboard WillHide end=0.00 1180.00 820.00 0.00
// P14 t=943754.744 keyboard DidHide end=0.00 1180.00 820.00 0.00
// P14 ===== case uk1
// P14 TEST --- tap SwiftUI field A
// P14 t=943756.927 didBeginEditing UIKitTextField id=fa
// P14 t=943758.212 focus nil -> Optional(ProbeApp.F.a)
// P14 t=943758.562 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943758.563 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943759.086 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=a keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap representable field (@FocusState follows?)
// P14 t=943759.915 didEndEditing UIKitTextField id=fa
// P14 t=943759.928 didBeginEditing RepField id=repfield
// P14 t=943759.975 repfield becomeFirstResponder -> true
// P14 t=943760.325 focus Optional(ProbeApp.F.a) -> Optional(ProbeApp.F.rep)
// P14 t=943760.546 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943760.546 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943760.954 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=a keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap SwiftUI field B (keyboard stays up?)
// P14 t=943761.674 didEndEditing RepField id=repfield
// P14 t=943761.674 repfield resignFirstResponder -> true
// P14 t=943761.677 didBeginEditing UIKitTextField id=fb
// P14 t=943761.755 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 t=943761.798 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943761.798 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943762.190 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: focus = .rep (write focuses the UITextField?)
// P14 t=943763.317 button: focus = .rep
// P14 t=943763.323 didEndEditing UIKitTextField id=fb
// P14 t=943763.326 didBeginEditing RepField id=repfield
// P14 t=943763.354 repfield becomeFirstResponder -> true
// P14 t=943763.368 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.rep)
// P14 t=943763.409 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943763.409 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943763.838 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: focus = .b
// P14 t=943764.958 didEndEditing RepField id=repfield
// P14 t=943764.959 repfield resignFirstResponder -> true
// P14 t=943764.962 didBeginEditing UIKitTextField id=fb
// P14 t=943765.035 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 t=943765.079 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943765.080 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943765.468 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- tap representable field again
// P14 t=943766.605 didEndEditing UIKitTextField id=fb
// P14 t=943766.606 didBeginEditing RepField id=repfield
// P14 t=943766.634 repfield becomeFirstResponder -> true
// P14 t=943766.685 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.rep)
// P14 t=943766.751 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943766.751 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943767.139 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- button: clear focus
// P14 t=943768.339 keyboard WillChangeFrame end=0.00 1180.00 820.00 337.00
// P14 t=943770.062 keyboard WillHide end=0.00 1180.00 820.00 337.00
// P14 t=943770.090 didEndEditing RepField id=repfield
// P14 t=943770.091 repfield resignFirstResponder -> true
// P14 t=943770.109 focus Optional(ProbeApp.F.rep) -> nil
// P14 t=943770.502 keyboard DidHide end=0.00 1180.00 820.00 337.00
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=nil keys=0 cmdK=0 cmdA=0] keyboardShown=false
// P14 ===== case uk4
// P14 TEST --- tap representable field
// P14 t=943780.975 didBeginEditing RepField id=repfield
// P14 t=943781.328 repfield becomeFirstResponder -> true
// P14 t=943781.477 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Tab (rep -> next?)
// P14 t=943783.239 repfield pressesBegan key=	 mods=0
// P14 t=943783.331 didEndEditing RepField id=repfield
// P14 t=943783.331 repfield resignFirstResponder -> true
// P14 t=943783.338 didBeginEditing UIKitTextField id=fb
// P14 t=943783.438 focus Optional(ProbeApp.F.rep) -> Optional(ProbeApp.F.b)
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Tab again
// P14 t=943785.509 didEndEditing UIKitTextField id=fb
// P14 t=943785.511 didBeginEditing UIKitTextField id=fa
// P14 t=943785.565 focus Optional(ProbeApp.F.b) -> Optional(ProbeApp.F.a)
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=a keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Shift-Tab
// P14 t=943787.650 didEndEditing UIKitTextField id=fa
// P14 t=943787.651 didBeginEditing UIKitTextField id=fb
// P14 t=943787.709 focus Optional(ProbeApp.F.a) -> Optional(ProbeApp.F.b)
// P14 TEST status [focus=a keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware Shift-Tab again
// P14 TEST status [focus=b keys=0 cmdK=0 cmdA=0] -> [focus=b keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 ===== case uk5a
// P14 TEST --- tap rep field
// P14 t=943797.337 didBeginEditing RepField id=repfield
// P14 t=943797.436 repfield becomeFirstResponder -> true
// P14 t=943797.477 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-K (Button shortcut)
// P14 t=943798.687 repfield pressesBegan key=k mods=1048576
// P14 t=943798.723 SHORTCUT cmd-K fired
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-A (Button shortcut on cmd-A exists)
// P14 t=943800.626 repfield pressesBegan key= mods=1048576
// P14 t=943800.628 repfield pressesBegan key=a mods=1048576
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- type z (replaces the text only if cmd-A selected it)
// P14 t=943802.549 repfield pressesBegan key=z mods=0
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST rep field value after cmd-A, z: Optional(Z)
// P14 ===== case uk5b
// P14 TEST --- tap rep field
// P14 t=943808.669 didBeginEditing RepField id=repfield
// P14 t=943808.745 repfield becomeFirstResponder -> true
// P14 t=943808.777 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-K
// P14 t=943809.934 repfield pressesBegan key=k mods=1048576
// P14 t=943809.965 SHORTCUT cmd-K fired
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- cmd-A (no shortcut: select all?)
// P14 t=943811.794 repfield pressesBegan key= mods=1048576
// P14 t=943811.809 repfield pressesBegan key=a mods=1048576
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST --- type z (replaces the text only if cmd-A selected it)
// P14 t=943813.703 repfield pressesBegan key=z mods=0
// P14 TEST status [focus=rep keys=0 cmdK=1 cmdA=0] -> [focus=rep keys=0 cmdK=1 cmdA=0] keyboardShown=true
// P14 TEST rep field value: Optional(Z)
// P14 ===== case uk6
// P14 TEST --- tap rep field
// P14 t=943819.785 didBeginEditing RepField id=repfield
// P14 t=943819.881 repfield becomeFirstResponder -> true
// P14 t=943819.919 focus nil -> Optional(ProbeApp.F.rep)
// P14 TEST status [focus=nil keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=0 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST --- hardware x (ancestor returns .handled)
// P14 t=943821.116 repfield pressesBegan key=x mods=0
// P14 t=943821.119 ancestor onKeyPress key=x phase=.down
// P14 t=943821.145 ancestor onKeyPress key=x phase=.up
// P14 TEST status [focus=rep keys=0 cmdK=0 cmdA=0] -> [focus=rep keys=2 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST rep value after x: Optional(hello)
// P14 TEST --- hardware y (ancestor returns .ignored)
// P14 t=943823.045 repfield pressesBegan key=y mods=0
// P14 t=943823.046 ancestor onKeyPress key=y phase=.down
// P14 t=943823.108 ancestor onKeyPress key=y phase=.up
// P14 TEST status [focus=rep keys=2 cmdK=0 cmdA=0] -> [focus=rep keys=4 cmdK=0 cmdA=0] keyboardShown=true
// P14 TEST rep value after y: Optional(helloy)
// P14 t=943826.762 keyboard WillChangeFrame end=0.00 1180.00 820.00 0.00
// P14 t=943826.764 keyboard WillHide end=0.00 1180.00 820.00 0.00
// P14 t=943826.830 keyboard DidHide end=0.00 1180.00 820.00 0.00
// P14 ===== case uk7
// P14 TEST before: offset=-32 repFrame=0.0 0.0 0.0 0.0 redMinY=1226.0
// P14 t=943828.700 didBeginEditing RepField id=repfield
// P14 t=943828.767 repfield becomeFirstResponder -> true
// P14 t=943828.863 keyboard WillChangeFrame end=0.00 843.00 820.00 337.00
// P14 t=943828.863 keyboard WillShow end=0.00 843.00 820.00 337.00
// P14 t=943829.271 keyboard DidShow end=0.00 843.00 820.00 337.00
// P14 TEST after tap (keyboard up): offset=-32 repFrame=0.0 0.0 0.0 0.0 redMinY=1226.0 repFrame=(16.0, 682.0, 788.0, 44.0) keyboardFrame=(0.0, 898.0, 820.0, 279.0)
import SwiftUI
import UIKit

func p14t() -> String { String(format: "%.3f", CACurrentMediaTime()) }
func flog(_ s: String) { ProbeLog.write("P14 t=\(p14t()) \(s)") }

final class RepField: UITextField {
    override init(frame: CGRect) { super.init(frame: frame); borderStyle = .roundedRect; text = "hello"; accessibilityIdentifier = "repfield" }
    required init?(coder: NSCoder) { fatalError() }
    override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); flog("repfield becomeFirstResponder -> \(r)"); return r }
    override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); flog("repfield resignFirstResponder -> \(r)"); return r }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for p in presses { flog("repfield pressesBegan key=\(p.key?.charactersIgnoringModifiers ?? "?") mods=\(p.key?.modifierFlags.rawValue ?? 0)") }
        super.pressesBegan(presses, with: event)
    }
}
struct FieldRep: UIViewRepresentable {
    func makeUIView(context: Context) -> RepField { RepField() }
    func updateUIView(_ v: RepField, context: Context) {}
}
enum F: Hashable { case a, rep, b }

struct Root: View {
    let which = ProcessInfo.processInfo.environment["CASE"] ?? "uk1"
    @State var a = ""
    @State var b = ""
    @FocusState var focus: F?
    @State var keys = 0
    @State var offset = 0
    @State var bottom = "?"
    @State var repFrame = "?"
    @State var cmdA = 0
    @State var cmdK = 0
    var status: String { "focus=\(focus.map { "\($0)" } ?? "nil") keys=\(keys) cmdK=\(cmdK) cmdA=\(cmdA)" }

    var base: some View {
        VStack(spacing: 16) {
            TextField("A", text: $a).textFieldStyle(.roundedBorder).focused($focus, equals: .a).accessibilityIdentifier("fa")
            FieldRep().frame(height: 40).focused($focus, equals: .rep)
            TextField("B", text: $b).textFieldStyle(.roundedBorder).focused($focus, equals: .b).accessibilityIdentifier("fb")
            HStack {
                Button("set rep") { flog("button: focus = .rep"); focus = .rep }.accessibilityIdentifier("setrep")
                Button("set b") { focus = .b }.accessibilityIdentifier("setb")
                Button("clear") { focus = nil }.accessibilityIdentifier("clear")
            }
            Text(status).accessibilityIdentifier("status")
        }
        .padding()
        .onChange(of: focus) { o, n in flog("focus \(String(describing: o)) -> \(String(describing: n))") }
    }

    var body: some View {
        switch which {
        case "uk5a", "uk5b":
            base
                .background { Button("") { cmdK += 1; flog("SHORTCUT cmd-K fired") }.keyboardShortcut("k", modifiers: .command).opacity(0.01) }
                .background { if which == "uk5a" { Button("") { cmdA += 1; flog("SHORTCUT cmd-A fired") }.keyboardShortcut("a", modifiers: .command).opacity(0.01) } }
        case "uk6":
            base.onKeyPress(phases: [.down, .up]) { p in flog("ancestor onKeyPress key=\(p.characters) phase=\(p.phase)"); keys += 1; return p.characters == "x" ? .handled : .ignored }
        case "uk7":
            ScrollView {
                VStack(spacing: 0) {
                    Color.gray.opacity(0.3).frame(height: 650)
                    FieldRep().frame(height: 44).padding(.horizontal)
                        .background(GeometryReader { g in Color.clear.onAppear { } .preference(key: FrameKey.self, value: g.frame(in: .global)) })
                    Color.gray.opacity(0.3).frame(height: 500)
                    Color.red.frame(height: 20).background(GeometryReader { g in Color.clear.preference(key: BottomKey.self, value: g.frame(in: .global)) })
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, n in offset = Int(n) }
            .onPreferenceChange(FrameKey.self) { repFrame = String(format: "%.1f %.1f %.1f %.1f", $0.minX, $0.minY, $0.width, $0.height) }
            .onPreferenceChange(BottomKey.self) { bottom = String(format: "%.1f", $0.minY) }
            .overlay(alignment: .topLeading) { Text("offset=\(offset) repFrame=\(repFrame) redMinY=\(bottom)").font(.caption2).accessibilityIdentifier("ukstatus") }
        default: base
        }
    }
}
struct FrameKey: PreferenceKey { static let defaultValue = CGRect.zero; static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() } }
struct BottomKey: PreferenceKey { static let defaultValue = CGRect.zero; static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() } }

@main struct P14App: App {
    init() {
        let c = ProcessInfo.processInfo.environment["CASE"] ?? ""
        if c == "uk1" || c == "uk7" { ProbeKeyboard.install { s in flog("keyboard \(s)") } }   // typeKey makes the keyboard flicker; only the tap and write arms log it
        for n in [UITextField.textDidBeginEditingNotification, UITextField.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { note in
                flog("\(n.rawValue.contains("Begin") ? "didBeginEditing" : "didEndEditing") \(type(of: note.object!)) id=\((note.object as? UIView)?.accessibilityIdentifier ?? "-")")
            }
        }
    }
    var body: some Scene { WindowGroup { Root() } }
}
