// SwiftUI probe P6: how the software keyboard enters the safe area (iOS stage 2, Task 2, 2026-12-17). Evidence for
// spec S6/S7 (keyboard avoidance and `ignoresSafeArea(.keyboard)`); T9 takes the numbers.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p6-keyboard-safe-area "UT-T2" [P6Tests/testPlain,...]
//   CASE: plain, container, keyboard, all, containerBottom, bgKeyboard, bgAll, bar (see the list below). The `container` and
//   `all` cases put the field 72 pt from the top (without that it sat under the status bar at y=10 and a tap could not focus it).
//
// FINDINGS (iPhone 17, iOS 27.2, window 402 x 874, top inset 62, bottom 34; r1 = r2 for every case but container and all, r3 = r4 for those):
// - The keyboard: DidShow end frame (0, 546, 402, 328); it covers the home-indicator inset (the window's safeAreaInsets
//   stay t62 b34, the keyboard is not in the window's insets).
// - plain: the root VStack goes from (0,62,402,778) to (0,62,402,484): its bottom is the keyboard's top, 546. The bottom
//   safe-area inset the stack's proxy sees goes from 34 to 328. A bottom-pinned marker moves from y=800 to 506.
// - .ignoresSafeArea(.keyboard): the stack stays (0,62,402,778), the marker at 800 (nothing moves).
// - .ignoresSafeArea() (all): stays (0,0,402,874), marker at 834 (nothing moves, status and home areas as well).
// - .ignoresSafeArea(.container): (0,0,402,874) before, (0,0,402,546) with the keyboard: the marker moves to 506; keyboard
//   avoidance is left on, container (the bars) is not.
// - .ignoresSafeArea(.container, edges: .bottom): (0,62,402,812) before, (0,62,402,484) with the keyboard.
// - bar: ScrollView with .safeAreaInset(edge: .bottom) bar holding a field: the bar goes from (0,790,402,50) to (0,496,402,50),
//   i.e. directly above the keyboard (bottom 546); the scroll view's frame (0,62,402,720) -> (0,62,402,426), its inset
//   b92 -> b386; its content frame stays (0,62,402,1322).
// - bgKeyboard / bgAll (a background Color with .ignoresSafeArea): the proxy reports the Color's FRAME (0,62,402,778)
//   -> (0,62,402,484) in both; its DRAWN extent was not measured (a frame report is not pixels), the screenshots
//   are in the run's PROBE_SHOTS_OUT only.
// - Not measured: keyboard-down frames (the test never hides it), a hardware keyboard, an iPad, floating keyboards.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads at start 40..380.
//
// OUTPUT (frames x y w h; insets are the geometry proxy's):
// P6 bar before bar: 0.00 790.00 402.00 50.00 insets t0.00 l0.00 b34.00 r0.00
// P6 bar before scroll: 0.00 62.00 402.00 720.00 insets t62.00 l0.00 b92.00 r0.00
// P6 bar before scrollContent: 0.00 62.00 402.00 1322.00
// P6 bar keyboard-up bar: 0.00 496.00 402.00 50.00 insets t0.00 l0.00 b328.00 r0.00
// P6 bar keyboard-up scroll: 0.00 62.00 402.00 426.00 insets t62.00 l0.00 b386.00 r0.00
// P6 bar keyboard-up scrollContent: 0.00 62.00 402.00 1322.00
// P6 bgAll before bg: 0.00 62.00 402.00 778.00
// P6 bgAll before field: 20.00 72.00 362.00 34.00
// P6 bgAll before marker: 0.00 800.00 402.00 40.00 insets t0.00 l0.00 b34.00 r0.00
// P6 bgAll before stack: 0.00 62.00 402.00 778.00 insets t62.00 l0.00 b34.00 r0.00
// P6 bgAll keyboard-up bg: 0.00 62.00 402.00 484.00
// P6 bgAll keyboard-up field: 20.00 72.00 362.00 34.00
// P6 bgAll keyboard-up marker: 0.00 506.00 402.00 40.00 insets t0.00 l0.00 b328.00 r0.00
// P6 bgAll keyboard-up stack: 0.00 62.00 402.00 484.00 insets t62.00 l0.00 b328.00 r0.00
// P6 bgKeyboard before bg: 0.00 62.00 402.00 778.00
// P6 bgKeyboard before field: 20.00 72.00 362.00 34.00
// P6 bgKeyboard before marker: 0.00 800.00 402.00 40.00 insets t0.00 l0.00 b34.00 r0.00
// P6 bgKeyboard before stack: 0.00 62.00 402.00 778.00 insets t62.00 l0.00 b34.00 r0.00
// P6 bgKeyboard keyboard-up bg: 0.00 62.00 402.00 484.00
// P6 bgKeyboard keyboard-up field: 20.00 72.00 362.00 34.00
// P6 bgKeyboard keyboard-up marker: 0.00 506.00 402.00 40.00 insets t0.00 l0.00 b328.00 r0.00
// P6 bgKeyboard keyboard-up stack: 0.00 62.00 402.00 484.00 insets t62.00 l0.00 b328.00 r0.00
// P6 containerBottom before field: 20.00 72.00 362.00 34.00
// P6 containerBottom before marker: 0.00 834.00 402.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P6 containerBottom before stack: 0.00 62.00 402.00 812.00 insets t62.00 l0.00 b0.00 r0.00
// P6 containerBottom keyboard-up field: 20.00 72.00 362.00 34.00
// P6 containerBottom keyboard-up marker: 0.00 506.00 402.00 40.00 insets t0.00 l0.00 b328.00 r0.00
// P6 containerBottom keyboard-up stack: 0.00 62.00 402.00 484.00 insets t62.00 l0.00 b328.00 r0.00
// P6 keyboard before field: 20.00 72.00 362.00 34.00
// P6 keyboard before marker: 0.00 800.00 402.00 40.00 insets t0.00 l0.00 b34.00 r0.00
// P6 keyboard before stack: 0.00 62.00 402.00 778.00 insets t62.00 l0.00 b34.00 r0.00
// P6 keyboard keyboard-up field: 20.00 72.00 362.00 34.00
// P6 keyboard keyboard-up marker: 0.00 800.00 402.00 40.00 insets t0.00 l0.00 b34.00 r0.00
// P6 keyboard keyboard-up stack: 0.00 62.00 402.00 778.00 insets t62.00 l0.00 b34.00 r0.00
// P6 plain before field: 20.00 72.00 362.00 34.00
// P6 plain before marker: 0.00 800.00 402.00 40.00 insets t0.00 l0.00 b34.00 r0.00
// P6 plain before stack: 0.00 62.00 402.00 778.00 insets t62.00 l0.00 b34.00 r0.00
// P6 plain keyboard-up field: 20.00 72.00 362.00 34.00
// P6 plain keyboard-up marker: 0.00 506.00 402.00 40.00 insets t0.00 l0.00 b328.00 r0.00
// P6 plain keyboard-up stack: 0.00 62.00 402.00 484.00 insets t62.00 l0.00 b328.00 r0.00
// P6 all before field: 20.00 72.00 362.00 34.00
// P6 all before marker: 0.00 834.00 402.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P6 all before stack: 0.00 0.00 402.00 874.00 insets t0.00 l0.00 b0.00 r0.00
// P6 all keyboard-up field: 20.00 72.00 362.00 34.00
// P6 all keyboard-up marker: 0.00 834.00 402.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P6 all keyboard-up stack: 0.00 0.00 402.00 874.00 insets t0.00 l0.00 b0.00 r0.00
// P6 container before field: 20.00 72.00 362.00 34.00
// P6 container before marker: 0.00 834.00 402.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P6 container before stack: 0.00 0.00 402.00 874.00 insets t0.00 l0.00 b0.00 r0.00
// P6 container keyboard-up field: 20.00 72.00 362.00 34.00
// P6 container keyboard-up marker: 0.00 506.00 402.00 40.00 insets t0.00 l0.00 b328.00 r0.00
// P6 container keyboard-up stack: 0.00 0.00 402.00 546.00 insets t0.00 l0.00 b328.00 r0.00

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
            fieldView.padding(.horizontal, 20).padding(.top, ["container", "all"].contains(mode) ? 72 : 10)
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
