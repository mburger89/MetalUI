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
