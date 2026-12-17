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
