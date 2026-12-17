// App of probe IOS-P7: what scrolls when a field gets focus behind the keyboard. CASE:
//   rows        ScrollView of 30 TextFields (50 pt rows); buttons f5 f12 f25 focus a row programmatically
//   tall        ScrollView { header; TextEditor 700 pt tall; footer }: a field taller than the room above the keyboard
//   editorlines ScrollView { header; TextEditor 120 pt; 600 pt of filler }: typing lines past the editor's own bottom
//   vertical    ScrollView { header; TextField(axis: .vertical) with 20 lines; filler }: the caret line of a tall field
//   horizontal  ScrollView(.horizontal) of six 300 pt wide TextFields; buttons f2 f5 focus one
//   bare        a TextEditor 240 pt tall and nothing else (the editor scrolls itself)
// The HUD label `hud` reads: kb=<keyboard top, window y, "-" when hidden> sv=<offset of the outermost UIScrollView>
// inset=<its adjustedContentInset.bottom> focus=<which> frame=<its frame, x y w h> caret=<caret rect y,h in window> tv=<the
// focused text view's own offset>.
import SwiftUI
import UIKit

@main struct P7App: App { var body: some Scene { WindowGroup { P7View() } } }

struct P7View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "rows"
    @State var rows = (0..<30).map { "row \($0)" }
    @State var big = String(repeating: "line\n", count: 3)
    @State var vertical = (0..<20).map { "vertical line \($0)" }.joined(separator: "\n")
    @State var cols = (0..<6).map { "col \($0)" }
    @State var hud = ""
    @State var frames: [String: String] = [:]
    @State var kbTop = "-"
    @FocusState var focus: Int?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                ForEach([5, 12, 25, 2], id: \.self) { n in Button("f\(n)") { focus = n }.accessibilityIdentifier("f\(n)").buttonStyle(.bordered) }
            }
            Text(hud).font(.system(size: 9)).accessibilityIdentifier("hud").lineLimit(3)
            content
        }
        .onPreferenceChange(ProbeReportKey.self) { frames = $0 }
        .onReceive(timer) { _ in update() }
        .onAppear {
            ProbeKeyboard.install { s in kbTop = s.hasPrefix("WillHide") || s.hasPrefix("DidHide") ? "-" : (s.split(separator: " ").first(where: { $0.hasPrefix("end=") }).map { _ in String(s.split(separator: " ")[2]) } ?? "?") }
        }
    }

    @ViewBuilder var content: some View {
        switch mode {
        case "tall":
            ScrollView {
                VStack(spacing: 0) {
                    Color.gray.opacity(0.2).frame(height: 100).overlay(Text("header"))
                    TextEditor(text: $big).frame(height: 700).border(.blue).focused($focus, equals: 1).accessibilityIdentifier("editor").probeReport("row1")
                    Color.gray.opacity(0.2).frame(height: 300).overlay(Text("footer"))
                }
            }
        case "editorlines":
            ScrollView {
                VStack(spacing: 0) {
                    Color.gray.opacity(0.2).frame(height: 100).overlay(Text("header"))
                    TextEditor(text: $big).frame(height: 120).border(.blue).focused($focus, equals: 1).accessibilityIdentifier("editor").probeReport("row1")
                    Color.gray.opacity(0.2).frame(height: 600).overlay(Text("filler"))
                }
            }
        case "vertical":
            ScrollView {
                VStack(spacing: 0) {
                    Color.gray.opacity(0.2).frame(height: 100).overlay(Text("header"))
                    TextField("", text: $vertical, axis: .vertical).border(.blue).focused($focus, equals: 1).accessibilityIdentifier("editor").probeReport("row1")
                    Color.gray.opacity(0.2).frame(height: 600).overlay(Text("filler"))
                }
            }
        case "horizontal":
            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(0..<6, id: \.self) { i in
                        TextField("", text: $cols[i]).textFieldStyle(.roundedBorder).frame(width: 300).focused($focus, equals: i)
                            .accessibilityIdentifier("col\(i)").probeReport("row\(i)")
                    }
                }.padding()
            }.frame(height: 80)
            Spacer()
        case "bare":
            TextEditor(text: $big).frame(height: 240).border(.blue).focused($focus, equals: 1).accessibilityIdentifier("editor").probeReport("row1")
            Spacer()
        default:
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<30, id: \.self) { i in
                        TextField("", text: $rows[i]).textFieldStyle(.roundedBorder).frame(height: 50).focused($focus, equals: i)
                            .accessibilityIdentifier("row\(i)").probeReport("row\(i)")
                    }
                }.padding(.horizontal)
            }
        }
    }

    func update() {
        guard let w = ProbeWindow.window else { return }
        let all = w.probeDescendants()
        let svs = all.compactMap { $0 as? UIScrollView }.filter { !($0 is UITextView) }
        let outer = svs.max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height })
        let off = outer.map { String(format: "%.1f,%.1f", $0.contentOffset.x, $0.contentOffset.y) } ?? "-"
        let inset = outer.map { String(format: "%.1f", $0.adjustedContentInset.bottom) } ?? "-"
        var caret = "-", tv = "-"
        if let r = all.first(where: { ($0 as? UITextInput != nil) && $0.isFirstResponder }) as? (UIView & UITextInput) {
            if let e = r.selectedTextRange?.end {
                let c = r.convert(r.caretRect(for: e), to: nil)
                caret = String(format: "%.1f,%.1f", c.minY, c.height)
            }
            if let t = r as? UITextView { tv = String(format: "%.1f", t.contentOffset.y) }
        }
        let fr = focus.flatMap { frames["row\($0)"] } ?? "-"
        let s = "kb=\(kbTop) sv=\(off) inset=\(inset) focus=\(focus.map(String.init) ?? "nil") frame=\(fr) caret=\(caret) tv=\(tv)"
        if s != hud { hud = s }
    }
}
