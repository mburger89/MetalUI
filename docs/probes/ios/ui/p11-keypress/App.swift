// App of probe IOS-P11: `onKeyPress` handlers on a TextField (CASE `ignore`: each returns .ignored; `handle`: each returns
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
