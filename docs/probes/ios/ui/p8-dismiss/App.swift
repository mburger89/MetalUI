// App of probe IOS-P8: `scrollDismissesKeyboard`. Launch environment CONTAINER (`scroll`, `list`, `editor`, `form`) and MODE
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
