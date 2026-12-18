// SwiftUI probe P7: what scrolls when a field takes focus behind the keyboard, and what a growing text view does
// (iOS stage 2, Task 2, 2026-12-17). Evidence for spec S7 (reveal the caret); H9/T10 take the numbers.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p7-reveal "UT-T2" [P7Tests/testRows,...]
//   (testRows, testTall, testEditorLines, testVertical, testHorizontal, testBare). The HUD in each line is the app's own
//   report: kb = keyboard top (window y, - when never shown), sv = the outermost UIScrollView's contentOffset,
//   inset = its adjustedContentInset.bottom, focus, frame = the focused view's frame in the window (x y w h),
//   caret = caret rect (y, height) in the window, tv = the focused text view's own contentOffset.y.
//
// FINDINGS (iPhone 17, iOS 27.2, keyboard top 546, window 874 x 402, top inset 62; runs c1 = c2 exactly):
// - The scroll view's bottom inset becomes 328 with the keyboard (34 without): the content can be scrolled until its
//   last row clears the keyboard.
// - rows (ScrollView of 30 TextFields, 50 pt rows, 6 pt gaps, buttons above): focusing a row already above the keyboard
//   (row 3, y 276..326) scrolls nothing (sv 0). Row 10 (natural y 626..676, behind the keyboard) by a tap: the scroll
//   view moves by 242 and the row lands at y 384..434 (112 pt above the keyboard top, more than the 130 needed). Row 25
//   by a button: sv 872, row at y 504..554 (its bottom is 8 pt below the keyboard top: the content's end limits it;
//   the caret, y 516 + 22, is above the keyboard). Row 5 by a button from there (above the visible area): sv 258, row at
//   118..168 (just below the header buttons).
// - tall (a 700 pt TextEditor): a tap at its top, and one at its middle (y 576 would be behind the keyboard; the focused
//   caret ended at y 299): sv stays 0 both times, the caret is the thing kept visible (299 < 546).
// - editorlines (TextEditor 120 pt high in a ScrollView), typing line breaks: the editor scrolls inside itself (tv 0 ->
//   86.7 -> 174.7) while the caret stays at y 322 (inside the editor's frame 226..346); the outer scroll view does
//   not move (sv 0,0).
// - vertical (TextField axis .vertical, 20 lines): 4 line breaks at the first line grow the field 440 -> 528; the caret
//   moves to y 335 and the outer scroll view stays at 0.
// - horizontal (six 300 pt wide TextFields in a horizontal ScrollView): focus by button col2: sv.x 554, col5: sv.x 1514;
//   the focused field's frame as reported stays (102, 149, 300, 34) after the move (the frame is in the scroll view's
//   own space; the visible position was not measured separately).
// - bare (a 240 pt TextEditor alone): 5 line breaks move its frame y from 115.33 to 126 (the editor sits under the
//   keyboard avoidance) and the editor's own offset starts at 10.7 after 10 line breaks (caret 342.3), 120.7 after 15.
// - Not measured: the animation duration of the reveal, a drag during it, landscape, iPad, a focused field in a List or a
//   Form (P8 has them for dismissal only).
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads 40..110.
//
// OUTPUT (c1):
// P7 ===== bare
// P7 start: kb=- sv=- inset=- focus=nil frame=- caret=- tv=-
// P7 tap the editor: kb=546.00 sv=- inset=- focus=1 frame=0.00 115.33 402.00 240.00 caret=122.3,23.7 tv=0.0
// P7 after 5 more line breaks: kb=546.00 sv=- inset=- focus=1 frame=0.00 126.00 402.00 240.00 caret=243.0,23.7 tv=0.0
// P7 after 10 more line breaks: kb=546.00 sv=- inset=- focus=1 frame=0.00 126.00 402.00 240.00 caret=342.3,23.7 tv=10.7
// P7 after 15 more line breaks: kb=546.00 sv=- inset=- focus=1 frame=0.00 126.00 402.00 240.00 caret=342.3,23.7 tv=120.7
// P7 ===== editorlines
// P7 start: kb=- sv=0.0,0.0 inset=34.0 focus=nil frame=- caret=- tv=-
// P7 tap the editor: kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 120.00 caret=233.0,23.7 tv=0.0
// P7 after 4 more line breaks (typed): kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 120.00 caret=321.0,23.7 tv=0.0
// P7 after 8 more line breaks (typed): kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 120.00 caret=322.3,23.7 tv=86.7
// P7 after 12 more line breaks (typed): kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 120.00 caret=322.3,23.7 tv=174.7
// P7 ===== horizontal
// P7 start: kb=- sv=0.0,0.0 inset=0.0 focus=nil frame=- caret=- tv=-
// P7 tap col0: kb=546.00 sv=0.0,0.0 inset=0.0 focus=0 frame=16.00 149.00 300.00 34.00 caret=153.0,22.0 tv=-
// P7 focus col2 by button: kb=546.00 sv=554.0,0.0 inset=0.0 focus=2 frame=102.00 149.00 300.00 34.00 caret=153.0,22.0 tv=-
// P7 focus col5 by button: kb=546.00 sv=1514.0,0.0 inset=0.0 focus=5 frame=102.00 149.00 300.00 34.00 caret=153.0,22.0 tv=-
// P7 ===== rows
// P7 start: kb=- sv=0.0,0.0 inset=34.0 focus=nil frame=- caret=- tv=-
// P7 tap row3 (visible): kb=546.00 sv=0.0,0.0 inset=328.0 focus=3 frame=16.00 276.00 370.00 50.00 caret=288.0,22.0 tv=-
// P7 tap row10 (near y 650, behind the keyboard once up): kb=546.00 sv=0.0,242.0 inset=328.0 focus=10 frame=16.00 384.00 370.00 50.00 caret=396.0,22.0 tv=-
// P7 focus row25 by button: kb=546.00 sv=0.0,872.0 inset=328.0 focus=25 frame=16.00 504.00 370.00 50.00 caret=516.0,22.0 tv=-
// P7 focus row5 by button (above): kb=546.00 sv=0.0,258.0 inset=328.0 focus=5 frame=16.00 118.00 370.00 50.00 caret=130.0,22.0 tv=-
// P7 ===== tall
// P7 start: kb=- sv=0.0,0.0 inset=34.0 focus=nil frame=- caret=- tv=-
// P7 tap the editor's top: kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 700.00 caret=233.0,23.7 tv=0.0
// P7 tap the editor's middle (visible part): kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 700.00 caret=299.0,23.7 tv=0.0
// P7 ===== vertical
// P7 start: kb=- sv=0.0,0.0 inset=34.0 focus=nil frame=- caret=- tv=-
// P7 tap the field's first line: kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 440.00 caret=247.0,23.7 tv=0.0
// P7 after 4 line breaks at the first line: kb=546.00 sv=0.0,0.0 inset=328.0 focus=1 frame=0.00 226.00 402.00 528.00 caret=335.0,23.7 tv=0.0

// App of probe P7: what scrolls when a field gets focus behind the keyboard. CASE:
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
