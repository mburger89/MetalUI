// App of probe IOS-P6: how the keyboard enters the safe area. CASE picks the layout; the app reports frames in global
// coordinates (and the safe-area insets the geometry proxies see) before the keyboard, after it showed (0.8 s later) and
// after it hid. Lines: `P6 <case> <moment> <name>: x y w h [insets ...]`, and UIKit's own: window safeAreaInsets and the
// keyboard notifications' end frames.
//   plain         VStack { TextField; Spacer; marker }                                   (no modifier)
//   container     the same with .ignoresSafeArea(.container)
//   keyboard      the same with .ignoresSafeArea(.keyboard)
//   all           the same with .ignoresSafeArea()  (= .all)
//   containerBottom  .ignoresSafeArea(.container, edges: .bottom)
//   bar           ScrollView of rows with a .safeAreaInset(edge: .bottom) bar, a field in the bar
//   bgKeyboard    plain layout, background Color with .ignoresSafeArea(.keyboard) only
//   bgAll         plain layout, background Color with .ignoresSafeArea() (.all)
import SwiftUI
import UIKit

@main struct P6App: App { var body: some Scene { WindowGroup { P6View() } } }

struct P6View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "plain"
    @State var text = "field"
    @State var frames: [String: String] = [:]
    @FocusState var focus: Bool
    var body: some View {
        content
            .onPreferenceChange(ProbeReportKey.self) { frames = $0 }
            .onAppear {
                ProbeKeyboard.install { s in
                    ProbeLog.write("P6 \(mode) kbnote \(s)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dump(s.hasPrefix("DidShow") ? "keyboard-up" : s.hasPrefix("DidHide") ? "keyboard-down" : "") }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { dump("before") }
            }
    }
    func dump(_ moment: String) {
        guard !moment.isEmpty else { return }
        for (k, v) in frames.sorted(by: { $0.key < $1.key }) { ProbeLog.write("P6 \(mode) \(moment) \(k): \(v)") }
        if let w = ProbeWindow.window {
            ProbeLog.write(String(format: "P6 \(mode) \(moment) UIKit window=%@ window.safeAreaInsets t%.2f l%.2f b%.2f r%.2f", ProbeWindow.rect(w), w.safeAreaInsets.top, w.safeAreaInsets.left, w.safeAreaInsets.bottom, w.safeAreaInsets.right))
        }
    }
    var fieldView: some View {
        TextField("", text: $text).textFieldStyle(.roundedBorder).focused($focus).accessibilityIdentifier("field").probeReport("field")
    }
    var stack: some View {
        VStack(spacing: 0) {
            fieldView.padding(.horizontal, 20).padding(.top, 10)
            Spacer()
            Text("marker").frame(maxWidth: .infinity).frame(height: 40).background(Color.orange.opacity(0.4)).probeReport("marker", insets: true)
        }.probeReport("stack", insets: true)
    }
    @ViewBuilder var content: some View {
        switch mode {
        case "container": stack.ignoresSafeArea(.container)
        case "keyboard": stack.ignoresSafeArea(.keyboard)
        case "all": stack.ignoresSafeArea()
        case "containerBottom": stack.ignoresSafeArea(.container, edges: .bottom)
        case "bgKeyboard": stack.background(Color.blue.opacity(0.2).ignoresSafeArea(.keyboard).probeReport("bg"))
        case "bgAll": stack.background(Color.blue.opacity(0.2).ignoresSafeArea().probeReport("bg"))
        case "bar":
            ScrollView { VStack { ForEach(0..<30) { Text("row \($0)").frame(maxWidth: .infinity).padding(8) } }.probeReport("scrollContent") }
                .probeReport("scroll", insets: true)
                .safeAreaInset(edge: .bottom) {
                    HStack { TextField("", text: $text).textFieldStyle(.roundedBorder).focused($focus).accessibilityIdentifier("field") }
                        .padding(8).background(Color.green.opacity(0.4)).probeReport("bar", insets: true)
                }
        default: stack
        }
    }
}
