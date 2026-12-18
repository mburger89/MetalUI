// SwiftUI probe P4: Return in a single-line `TextField`: `onSubmit`, `submitLabel`, focus after, software and hardware key
// (iOS stage 2, Task 2, 2026-12-17). Evidence for spec S2/S3 (Return); H9 and T10 take it.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p4-return-single "UT-T2" [P4Tests/testSubmit,...]
//   CASE none (no onSubmit), submit, move (onSubmit sets focus = B), label (.submitLabel(.done)), clear (onSubmit sets focus = nil).
//   Per case two launches: software Return (`typeText("\n")` with the software keyboard up) and hardware Return
//   (`typeKey("\n")` after `typeKey("x")`, so the hardware text is "alphax"). XCUITest's `typeKey(.return)` and `typeKey("\r")` are
//   NOT delivered as a Return on this simulator (nothing happens), and tapping the Return key element failed (its AX frame
//   is outside the screen), which is why these spellings.
//
// FINDINGS (iPhone 17, iOS 27.2; runs f1 f2 (all cases), f3 f4 (label only)):
// - A single-line field's Return, software or hardware, is the same: with onSubmit it runs once and the field RESIGNS
//   (focus nil, keyboard down); with no onSubmit (none) it also resigns, and submits stay 0.
// - `submitLabel(.done)` only changes the key's label ("done" against "return"); the behaviour is the same.
// - onSubmit that sets `focus = 2` moves the focus to B and the keyboard stays up (keyboard=1); one that sets `focus = nil`
//   ends in the same place as no write (focus nil, keyboard down).
// - The one disagreement: label hardware in f1 did not submit (the key event was lost: focus stayed on A, keyboard up);
//   f2, f3, f4 submitted. Counted as delivery loss of `typeKey`, not as behaviour (load at f1 start was about 30..110).
// - `hardware-x` rows prove a hardware letter reaches the field (alpha -> alphax) so typeKey works here.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 40..110. Re-run on a fresh simulator
// (c1, c2) after an earlier run had left the device without a software keyboard: same rows as below.
//
// OUTPUT (f2):
// P4 case=clear software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=- focus=nil submits=1 a="alpha" keyboard=0
// P4 case=clear hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P4 case=clear hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=1 a="alphax" keyboard=0
// P4 case=label software returnKeyLabel=done [fr=A focus=1 submits=0 a="alpha"] -> fr=- focus=nil submits=1 a="alpha" keyboard=0
// P4 case=label hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P4 case=label hardware returnKeyLabel=done [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=1 a="alphax" keyboard=0
// P4 case=move software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=B focus=2 submits=1 a="alpha" keyboard=1
// P4 case=move hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P4 case=move hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=B focus=2 submits=1 a="alphax" keyboard=1
// P4 case=none software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=- focus=nil submits=0 a="alpha" keyboard=0
// P4 case=none hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P4 case=none hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=0 a="alphax" keyboard=0
// P4 case=submit software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=- focus=nil submits=1 a="alpha" keyboard=0
// P4 case=submit hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P4 case=submit hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=1 a="alphax" keyboard=0

// App of probe IOS-P4: single-line TextFields A and B. Launch environment CASE: `none` (no onSubmit), `submit` (A's
// onSubmit logs), `move` (A's onSubmit logs and moves the focus to B), `label` (submit + .submitLabel(.done)),
// `clear` (A's onSubmit logs and sets focus to nil explicitly). The log lines: `P4 submit A n`, `P4 state ...`.
import SwiftUI
import UIKit

@main struct P4App: App { var body: some Scene { WindowGroup { P4View() } } }

struct P4View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "submit"
    @State var a = "alpha"
    @State var b = "beta"
    @State var submits = 0
    @State var status = ""
    @FocusState var focus: Int?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 12) {
            field("A", $a, 1)
            TextField("B", text: $b).focused($focus, equals: 2).textFieldStyle(.roundedBorder).accessibilityIdentifier("B")
                .onSubmit { ProbeLog.write("P4 submit B") }
            Text(status).font(.caption).accessibilityIdentifier("status")
            Spacer()
        }.padding(20)
        .onReceive(timer) { _ in
            let fs = ProbeWindow.all(UITextField.self)
            let fr = fs.enumerated().filter { $0.element.isFirstResponder }.map { $0.offset == 0 ? "A" : "B" }.joined()
            let s = "fr=\(fr.isEmpty ? "-" : fr) focus=\(focus.map(String.init) ?? "nil") submits=\(submits) a=\(a.debugDescription)"
            if s != status { status = s }
        }
    }
    @ViewBuilder func field(_ n: String, _ t: Binding<String>, _ tag: Int) -> some View {
        let base = TextField(n, text: t).focused($focus, equals: tag).textFieldStyle(.roundedBorder).accessibilityIdentifier(n)
        switch mode {
        case "none": base
        case "submit": base.onSubmit { submits += 1; ProbeLog.write("P4 submit A \(submits)") }
        case "move": base.onSubmit { submits += 1; ProbeLog.write("P4 submit A \(submits)"); focus = 2 }
        case "label": base.submitLabel(.done).onSubmit { submits += 1; ProbeLog.write("P4 submit A \(submits)") }
        default: base.onSubmit { submits += 1; ProbeLog.write("P4 submit A \(submits)"); focus = nil }
        }
    }
}
