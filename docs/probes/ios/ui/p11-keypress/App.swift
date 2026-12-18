// SwiftUI probe P11: `onKeyPress` on a `TextField` and on a focusable view, software and hardware keys (iOS stage 2,
// Task 2, 2026-12-17). Evidence for spec S10 (key handlers around a field); T5 takes the table.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p11-keypress "UT-T2" [P11Tests/testIgnore|testHandle|testView]
//   (a fresh simulator per run: `typeKey` leaves the device without a software keyboard for later runs, so create one
//   before each run). `onKeyPress(phases: [.down, .repeat, .up])` logs `P11 key phase key chars mods` and returns
//   .ignored (CASE ignore) or .handled (CASE handle); CASE view puts it on a `Text.focusable()` focused by a button.
//   Software keys are `typeText` ("a", " ", delete, "\n"); hardware keys are `typeKey`.
//
// FINDINGS (iPhone 17, iOS 27.2; c1 = c2 for handle and view, view v1 = v2; ignore differs in one line, below):
// - Software keyboard keys (letter, space, delete, Return) never call `onKeyPress`, in either case: the text is
//   edited and Return runs onSubmit (and resigns the field in the single-line case).
// - Hardware keys: a letter, space, left arrow, tab and Return call it with .down and then .up (no .repeat). Modifiers
//   arrive in `modifiers.rawValue`: shift 2, command 16. `key.character` is "a" for a shift-A (the shift is only in the
//   modifiers). Return arrives as key .return with characters "\r", Tab as "\t", the left arrow with "" characters.
// - .ignored: the key then does its normal job: "a" is inserted ("aa"), shift-A inserts "A", space inserts " ", Tab
//   inserts a tab character, Return runs onSubmit and resigns the field (focus false); the .up of that Return is
//   delivered in c1 and not in c2 (the field resigns first: a race). cmd-a is seen and changes no text.
// - .handled: the same keys are seen and do NOT edit the text, Tab inserts nothing, and a handled Return does NOT run
//   onSubmit and does not resign (submits stays 1, focus stays true).
// - A focusable non-text view receives the same hardware keys with the same phases and modifiers.
// - A focusable view is NOT focused by a tap (focus stayed false); a button setting its @FocusState focused it.
// - XCUITest `typeKey(.delete)`, `.escape` and `.return` / "\r" produced nothing at all (no handler call, no change): those
//   keys are UNMEASURED here (not a statement about iOS); "\n" is what delivered a hardware Return.
// - Not measured: .repeat (a held key), shift-arrows and other chords with a selection, the Escape key, Delete/Backspace,
//   function keys, the handler on an ancestor of the field, and key handlers while marked text (composition) is active.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 60..250.
//
// OUTPUT:
// ---- ignore (handler returns .ignored), c1 ----
// P11 ===== case ignore
// P11 --- software letter a
// P11 status [text="" submits=0 focus=true] -> text="a" submits=0 focus=true
// P11 --- software space
// P11 status [text="a" submits=0 focus=true] -> text="a " submits=0 focus=true
// P11 --- software delete
// P11 status [text="a " submits=0 focus=true] -> text="a" submits=0 focus=true
// P11 --- software return
// P11 onSubmit
// P11 status [text="a" submits=0 focus=true] -> text="a" submits=1 focus=false
// P11 --- hardware a
// P11 key phase=.down key=char:97 chars="a" mods=0
// P11 key phase=.up key=char:97 chars="a" mods=0
// P11 status [text="a" submits=1 focus=true] -> text="aa" submits=1 focus=true
// P11 --- hardware shift-A
// P11 key phase=.down key=char:97 chars="a" mods=2
// P11 key phase=.up key=char:97 chars="a" mods=2
// P11 status [text="aa" submits=1 focus=true] -> text="aaA" submits=1 focus=true
// P11 --- hardware return (.return, CR)
// P11 status [text="aaA" submits=1 focus=true] -> text="aaA" submits=1 focus=true
// P11 --- hardware return (LF)
// P11 key phase=.down key=return chars="\r" mods=0
// P11 key phase=.up key=return chars="\r" mods=0
// P11 onSubmit
// P11 status [text="aaA" submits=1 focus=true] -> text="aaA" submits=2 focus=false
// P11 --- hardware delete
// P11 status [text="aaA" submits=2 focus=true] -> text="aaA" submits=2 focus=true
// P11 --- hardware left arrow
// P11 key phase=.down key=left chars="" mods=0
// P11 key phase=.up key=left chars="" mods=0
// P11 status [text="aaA" submits=2 focus=true] -> text="aaA" submits=2 focus=true
// P11 --- hardware tab
// P11 key phase=.down key=tab chars="\t" mods=0
// P11 key phase=.up key=tab chars="\t" mods=0
// P11 status [text="aaA" submits=2 focus=true] -> text="aa\tA" submits=2 focus=true
// P11 --- hardware escape
// P11 status [text="aa\tA" submits=2 focus=true] -> text="aa\tA" submits=2 focus=true
// P11 --- hardware space
// P11 key phase=.down key=space chars=" " mods=0
// P11 key phase=.up key=space chars=" " mods=0
// P11 status [text="aa\tA" submits=2 focus=true] -> text="aa\t A" submits=2 focus=true
// P11 --- hardware cmd-a
// P11 key phase=.down key=char:97 chars="a" mods=16
// P11 key phase=.up key=char:97 chars="a" mods=16
// P11 status [text="aa\t A" submits=2 focus=true] -> text="aa\t A" submits=2 focus=true
// ---- handle (.handled), c1 ----
// P11 ===== case handle
// P11 --- software letter a
// P11 status [text="" submits=0 focus=true] -> text="a" submits=0 focus=true
// P11 --- software space
// P11 status [text="a" submits=0 focus=true] -> text="a " submits=0 focus=true
// P11 --- software delete
// P11 status [text="a " submits=0 focus=true] -> text="a" submits=0 focus=true
// P11 --- software return
// P11 onSubmit
// P11 status [text="a" submits=0 focus=true] -> text="a" submits=1 focus=false
// P11 --- hardware a
// P11 key phase=.down key=char:97 chars="a" mods=0
// P11 key phase=.up key=char:97 chars="a" mods=0
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware shift-A
// P11 key phase=.down key=char:97 chars="a" mods=2
// P11 key phase=.up key=char:97 chars="a" mods=2
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware return (.return, CR)
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware return (LF)
// P11 key phase=.down key=return chars="\r" mods=0
// P11 key phase=.up key=return chars="\r" mods=0
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware delete
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware left arrow
// P11 key phase=.down key=left chars="" mods=0
// P11 key phase=.up key=left chars="" mods=0
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware tab
// P11 key phase=.down key=tab chars="\t" mods=0
// P11 key phase=.up key=tab chars="\t" mods=0
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware escape
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware space
// P11 key phase=.down key=space chars=" " mods=0
// P11 key phase=.up key=space chars=" " mods=0
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// P11 --- hardware cmd-a
// P11 key phase=.down key=char:97 chars="a" mods=16
// P11 key phase=.up key=char:97 chars="a" mods=16
// P11 status [text="a" submits=1 focus=true] -> text="a" submits=1 focus=true
// ---- view (a focusable Text focused by a button), v1 ----
// P11 ===== case view
// P11 --- hardware a
// P11 key phase=.down key=char:97 chars="a" mods=0
// P11 key phase=.up key=char:97 chars="a" mods=0
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware shift-A
// P11 key phase=.down key=char:97 chars="a" mods=2
// P11 key phase=.up key=char:97 chars="a" mods=2
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware return (.return, CR)
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware return (LF)
// P11 key phase=.down key=return chars="\r" mods=0
// P11 key phase=.up key=return chars="\r" mods=0
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware delete
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware left arrow
// P11 key phase=.down key=left chars="" mods=0
// P11 key phase=.up key=left chars="" mods=0
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware tab
// P11 key phase=.down key=tab chars="\t" mods=0
// P11 key phase=.up key=tab chars="\t" mods=0
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware escape
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware space
// P11 key phase=.down key=space chars=" " mods=0
// P11 key phase=.up key=space chars=" " mods=0
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true
// P11 --- hardware cmd-a
// P11 key phase=.down key=char:97 chars="a" mods=16
// P11 key phase=.up key=char:97 chars="a" mods=16
// P11 status [text="" submits=0 focus=true] -> text="" submits=0 focus=true

// App of probe P11: `onKeyPress` handlers on a TextField (CASE `ignore`: each returns .ignored; `handle`: each returns
// .handled) and, in a second CASE `view`, on a focusable non-text view. Every call logs `P11 key <phase> <key> chars=...`.
import SwiftUI
import UIKit

@main struct P11App: App { var body: some Scene { WindowGroup { P11View() } } }

struct P11View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "ignore"
    @State var text = ""
    @State var submits = 0
    @State var status = ""
    @FocusState var focus: Bool
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    func handler(_ p: KeyPress) -> KeyPress.Result {
        let k = p.key.character
        ProbeLog.write("P11 key phase=\(p.phase) key=\(p.key == .return ? "return" : p.key == .delete ? "delete" : p.key == .leftArrow ? "left" : p.key == .tab ? "tab" : p.key == .escape ? "escape" : p.key == .space ? "space" : "char:\(k.unicodeScalars.map { String($0.value) }.joined(separator: ","))") chars=\(p.characters.debugDescription) mods=\(p.modifiers.rawValue)")
        return mode == "handle" ? .handled : .ignored
    }
    var body: some View {
        VStack(spacing: 12) {
            if mode == "view" {
                Text("focusable view").padding().border(.gray).focusable().focused($focus).onKeyPress(phases: [.down, .repeat, .up], action: handler)
                    .accessibilityIdentifier("A")
                Button("focus the view") { focus = true }.accessibilityIdentifier("focusbtn")
            } else {
                TextField("A", text: $text).textFieldStyle(.roundedBorder).focused($focus).accessibilityIdentifier("A")
                    .onKeyPress(phases: [.down, .repeat, .up], action: handler)
                    .onSubmit { submits += 1; ProbeLog.write("P11 onSubmit") }
            }
            Text(status).font(.caption).accessibilityIdentifier("status")
            Spacer()
        }.padding(20)
        .onReceive(timer) { _ in
            let s = "text=\(text.debugDescription) submits=\(submits) focus=\(focus)"
            if s != status { status = s }
        }
    }
}
