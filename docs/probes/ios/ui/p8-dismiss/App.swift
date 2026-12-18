// SwiftUI probe P8: `scrollDismissesKeyboard` on iOS: which drags dismiss the keyboard (iOS stage 2, Task 2, 2026-12-17).
// Evidence for spec S8 (dismissal by scrolling); H9/T10 take the rule.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p8-dismiss "UT-T2" [P8Tests/testScroll|testList|testEditor|testForm]
//   CONTAINER scroll (ScrollView of 30 roundedBorder TextFields), list, form (30 plain TextFields), editor (a 60-line TextEditor);
//   MODE .automatic, .immediately, .interactively, .never. With a field focused and the keyboard up (top edge 546, waited for),
//   three real drags (press 0.05 s, then drag) in the scroller: a short drag down 300 -> 420, a short drag up 450 -> 300,
//   and a long drag down 300 -> 800 that ends on the keyboard. Each drag starts from a freshly focused field.
//
// FINDINGS (iPhone 17, iOS 27.2; c1 = c2 for every container):
// - .never: no drag dismisses (fr stays 1, keyboard up) in all four containers.
// - .immediately: every drag dismisses at once, short or long, up or down, in all four.
// - .interactively: a drag that ends above the keyboard (300 -> 420, 450 -> 300) does not dismiss; the long drag that
//   ends on the keyboard (300 -> 800) dismisses. Same in all four.
// - .automatic: ScrollView, List and Form never dismiss on any of the three drags. A TextEditor dismisses on the long drag
//   only (like .interactively) and not on the short ones.
// - A dismissal is a real resignation: fr 1 -> 0 and the keyboard hides (keyboards.count 0); there is no case of the keyboard
//   hiding with the focus kept or the reverse.
// - Not measured: a fling (velocity), dragging the keyboard down by its top edge, a drag that begins on the keyboard,
//   landscape, iPad.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 60..250.
//
// OUTPUT (c1; [before] -> [after] each drag: fr = a text input is first responder, kb = keyboard top, - = hidden):
// P8 scroll automatic short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll automatic short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll automatic long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll immediately short drag down 300->420: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 scroll immediately short drag up 450->300: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 scroll immediately long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 scroll interactively short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll interactively short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll interactively long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 scroll never short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll never short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 scroll never long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list automatic short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list automatic short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list automatic long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list immediately short drag down 300->420: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 list immediately short drag up 450->300: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 list immediately long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 list interactively short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list interactively short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list interactively long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 list never short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list never short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 list never long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor automatic short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor automatic short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor automatic long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 editor immediately short drag down 300->420: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 editor immediately short drag up 450->300: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 editor immediately long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 editor interactively short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor interactively short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor interactively long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 editor never short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor never short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 editor never long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form automatic short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form automatic short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form automatic long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form immediately short drag down 300->420: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 form immediately short drag up 450->300: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 form immediately long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 form interactively short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form interactively short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form interactively long drag down 300->800: [fr=1 kb=546.00] -> [fr=0 kb=-] keyboards=0
// P8 form never short drag down 300->420: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form never short drag up 450->300: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1
// P8 form never long drag down 300->800: [fr=1 kb=546.00] -> [fr=1 kb=546.00] keyboards=1

// App of probe P8: `scrollDismissesKeyboard`. Launch environment CONTAINER (`scroll`, `list`, `editor`, `form`) and MODE
// (`automatic`, `immediately`, `interactively`, `never`). The HUD label says whether a text input is first responder and the
// keyboard's top edge (window y, from the notifications; "-" when hidden).
import SwiftUI
import UIKit

@main struct P8App: App { var body: some Scene { WindowGroup { P8View() } } }

struct P8View: View {
    let container = ProcessInfo.processInfo.environment["CONTAINER"] ?? "scroll"
    let modeName = ProcessInfo.processInfo.environment["MODE"] ?? "automatic"
    @State var rows = (0..<30).map { "row \($0)" }
    @State var big = (0..<60).map { "editor line \($0)" }.joined(separator: "\n")
    @State var hud = ""
    @State var kb = "-"
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var mode: ScrollDismissesKeyboardMode {
        switch modeName { case "immediately": .immediately; case "interactively": .interactively; case "never": .never; default: .automatic }
    }
    var body: some View {
        VStack(spacing: 4) {
            Text(hud).font(.system(size: 10)).accessibilityIdentifier("hud")
            switch container {
            case "list": List { ForEach(0..<30, id: \.self) { i in TextField("", text: $rows[i]).accessibilityIdentifier("field\(i)") } }.scrollDismissesKeyboard(mode)
            case "form": Form { ForEach(0..<30, id: \.self) { i in TextField("", text: $rows[i]).accessibilityIdentifier("field\(i)") } }.scrollDismissesKeyboard(mode)
            case "editor": TextEditor(text: $big).scrollDismissesKeyboard(mode).accessibilityIdentifier("field0")
            default: ScrollView { VStack { ForEach(0..<30, id: \.self) { i in TextField("", text: $rows[i]).textFieldStyle(.roundedBorder).accessibilityIdentifier("field\(i)") } }.padding() }.scrollDismissesKeyboard(mode)
            }
        }
        .onReceive(timer) { _ in
            let fr = ProbeWindow.window?.probeDescendants().contains { ($0 is UITextField || $0 is UITextView) && $0.isFirstResponder } ?? false
            let s = "fr=\(fr ? 1 : 0) kb=\(kb)"
            if s != hud { hud = s }
        }
        .onAppear {
            ProbeKeyboard.install { s in kb = s.hasPrefix("WillHide") || s.hasPrefix("DidHide") ? "-" : String(s.split(separator: " ")[2]) }
        }
    }
}
