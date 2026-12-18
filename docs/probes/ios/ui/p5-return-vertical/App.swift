// SwiftUI probe P5: Return in a vertical `TextField` (`axis: .vertical`, lineLimit 1...6) and in a `TextEditor`
// (iOS stage 2, Task 2, 2026-12-17). Evidence for spec S2/S3; H9 and T10 take it.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p5-return-vertical "UT-T2" [P5Tests/testSubmit,...]
//   CASE plain, submit (onSubmit), done (.submitLabel(.done)), submitdone, editor (TextEditor). Software Return is
//   `typeText("\n")` with the software keyboard up; hardware Return is `typeKey("\n")` after `typeKey("x")` (see P4).
//
// FINDINGS (iPhone 17, iOS 27.2; fr1 and fr2 agree except the editor's x/X below):
// - The software Return key of a vertical field inserts a NEWLINE ("alpha" -> "alpha\n"), stays focused, keyboard up,
//   and runs no onSubmit, in all four TextField cases (the key is labelled "return", or "done" with .submitLabel(.done)).
// - A HARDWARE Return (typeKey "\n") in a vertical TextField does not insert a newline: it ends focus and the keyboard,
//   and runs onSubmit when there is one (submit, submitdone: submits=1; plain, done: none to run).
// - A TextEditor: both Returns insert a newline at the caret and nothing else (the caret was at the start after the
//   focusing tap: "\nalpha", and "x\nalpha" after the typed letter). The letter typed first was "X" in fr1 and "x" in fr2
//   (autocapitalization at the start of the text: not a rule).
// - (The tap that focused the editor put the caret at the start; vertical fields kept it at the end.)
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 40..110. Re-run on a fresh simulator
// (c1, c2) after an earlier run had left the device without a software keyboard: same rows as below.
//
// OUTPUT (fr1):
// P5 case=done software returnKeyLabel=done [fr=A focus=1 submits=0 a="alpha"] -> fr=A focus=1 submits=0 a="alpha\n" keyboard=1
// P5 case=done hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P5 case=done hardware returnKeyLabel=done [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=0 a="alphax" keyboard=0
// P5 case=editor software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=A focus=1 submits=0 a="\nalpha" keyboard=1
// P5 case=editor hardware-x -> fr=A focus=1 submits=0 a="Xalpha"
// P5 case=editor hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="Xalpha"] -> fr=A focus=1 submits=0 a="X\nalpha" keyboard=1
// P5 case=plain software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=A focus=1 submits=0 a="alpha\n" keyboard=1
// P5 case=plain hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P5 case=plain hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=0 a="alphax" keyboard=0
// P5 case=submit software returnKeyLabel=return [fr=A focus=1 submits=0 a="alpha"] -> fr=A focus=1 submits=0 a="alpha\n" keyboard=1
// P5 case=submit hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P5 case=submit hardware returnKeyLabel=return [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=1 a="alphax" keyboard=0
// P5 case=submitdone software returnKeyLabel=done [fr=A focus=1 submits=0 a="alpha"] -> fr=A focus=1 submits=0 a="alpha\n" keyboard=1
// P5 case=submitdone hardware-x -> fr=A focus=1 submits=0 a="alphax"
// P5 case=submitdone hardware returnKeyLabel=done [fr=A focus=1 submits=0 a="alphax"] -> fr=- focus=nil submits=1 a="alphax" keyboard=0

// App of probe IOS-P5: a vertical TextField (`axis: .vertical`, lineLimit 1...6) A and a single-line B. CASE: `plain`,
// `submit` (onSubmit logs), `done` (.submitLabel(.done)), `submitdone` (both), `editor` (a TextEditor instead).
import SwiftUI
import UIKit

@main struct P5App: App { var body: some Scene { WindowGroup { P5View() } } }

struct P5View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "plain"
    @State var a = "alpha"
    @State var b = "beta"
    @State var submits = 0
    @State var status = ""
    @FocusState var focus: Int?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 12) {
            field
            TextField("B", text: $b).focused($focus, equals: 2).textFieldStyle(.roundedBorder).accessibilityIdentifier("B")
            Text(status).font(.caption).accessibilityIdentifier("status")
            Spacer()
        }.padding(20)
        .onReceive(timer) { _ in
            let fr = ProbeWindow.all(UITextView.self).first(where: { $0.isFirstResponder }) != nil ? "A"
                : (ProbeWindow.all(UITextField.self).first(where: { $0.isFirstResponder }) != nil ? "B" : "-")
            let s = "fr=\(fr) focus=\(focus.map(String.init) ?? "nil") submits=\(submits) a=\(a.debugDescription)"
            if s != status { status = s }
        }
    }
    @ViewBuilder var field: some View {
        switch mode {
        case "editor": TextEditor(text: $a).frame(height: 100).border(.gray).focused($focus, equals: 1).accessibilityIdentifier("A")
        case "submit": base.onSubmit { submits += 1; ProbeLog.write("P5 submit A \(submits)") }
        case "done": base.submitLabel(.done)
        case "submitdone": base.submitLabel(.done).onSubmit { submits += 1; ProbeLog.write("P5 submit A \(submits)") }
        default: base
        }
    }
    var base: some View {
        TextField("A", text: $a, axis: .vertical).lineLimit(1...6).focused($focus, equals: 1).textFieldStyle(.roundedBorder).accessibilityIdentifier("A")
    }
}
