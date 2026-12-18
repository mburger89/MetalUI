// SwiftUI probe: where a press on SwiftUI's iOS `Slider` starts a drag (iOS stage 3, 2026-12-17). Evidence for the `UC-`
// slider ruling (docs/superpowers/2026-12-17-ios-control-styles-decisions.md).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-slider-tracking.swift "iPad (A16)"
//
// The `UISlider` behind the `Slider` is handed a touch whose location the probe chooses, through `beginTracking(_:with:)`.
//
// FINDINGS:
// - IOS-SL1, SL2. Width 400, value 0.5, the thumb at x 182 to 219. A press on the thumb (182, 200, 218) starts tracking and
//   leaves the value alone: the thumb does not jump to the finger. A press on the track (160 and 240 are 22 points off the
//   thumb's edge) does not start tracking at all. A step changes neither.
// - NOT MEASURED: the value while dragging. The faked touch moves nothing (the value stays 0.500), so that the thumb keeps
//   its distance to the finger is inferred from the press that does not jump, not read.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad (A16), Xcode 27.3, two runs byte-identical.
//
// OUTPUT, verbatim:
//
//   device=iPad os=27.3
//   IOS-SL1 width=400 press x=50 tracks=false value=0.500
//   IOS-SL1 width=400 press x=160 tracks=false value=0.500
//   IOS-SL1 width=400 press x=182 tracks=true value=0.500 at x=222: 0.500 at x=142: 0.500
//   IOS-SL1 width=400 press x=200 tracks=true value=0.500 at x=240: 0.500 at x=160: 0.500
//   IOS-SL1 width=400 press x=218 tracks=true value=0.500 at x=258: 0.500 at x=178: 0.500
//   IOS-SL1 width=400 press x=240 tracks=false value=0.500
//   IOS-SL1 width=400 press x=350 tracks=false value=0.500
//   IOS-SL2 width=400 press x=50 tracks=false value=0.500
//   IOS-SL2 width=400 press x=160 tracks=false value=0.500
//   IOS-SL2 width=400 press x=182 tracks=true value=0.500 at x=222: 0.500 at x=142: 0.500
//   IOS-SL2 width=400 press x=200 tracks=true value=0.500 at x=240: 0.500 at x=160: 0.500
//   IOS-SL2 width=400 press x=218 tracks=true value=0.500 at x=258: 0.500 at x=178: 0.500
//   IOS-SL2 width=400 press x=240 tracks=false value=0.500
//   IOS-SL2 width=400 press x=350 tracks=false value=0.500

import SwiftUI
import UIKit

func p(_ s: String) { print(s); fflush(stdout) }
/// A touch whose place the probe chooses: `UIControl`'s tracking methods ask a touch only for its location.
final class FakeTouch: UITouch {
    var at = CGPoint.zero { didSet { before = oldValue } }
    private var before = CGPoint.zero
    override func location(in view: UIView?) -> CGPoint { at }
    override func previousLocation(in view: UIView?) -> CGPoint { before }
}
@MainActor final class Model: ObservableObject { @Published var v = 0.5; var edits: [Bool] = [] }
struct S: View { @ObservedObject var m: Model; let step: Double?
    var body: some View { Group { if let step { Slider(value: $m.v, in: 0...1, step: step) { m.edits.append($0) } } else { Slider(value: $m.v, in: 0...1) { m.edits.append($0) } } }.frame(width: 400) } }
@MainActor func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }

@main struct Probe: App { var body: some Scene { WindowGroup { Color.white.onAppear { Task { @MainActor in
    @MainActor func w(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }
    await w(0.8)
    let win = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
    p("device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion)")
    for step in [nil, 0.25] as [Double?] {
        for start in [50, 160, 182, 200, 218, 240, 350] as [CGFloat] {
            let m = Model(); win.rootViewController = UIHostingController(rootView: S(m: m, step: step)); await w(0.3)
            let s = all(win).compactMap { $0 as? UISlider }.first!
            let t = FakeTouch(); t.at = CGPoint(x: start, y: 15)
            let began = s.beginTracking(t, with: nil)
            if began { s.sendActions(for: .touchDown) }
            var line = "IOS-SL\(step == nil ? 1 : 2) width=\(Int(s.bounds.width)) press x=\(Int(start)) tracks=\(began) value=\(String(format: "%.3f", s.value))"
            if began {
                for d in [40, -40] as [CGFloat] { t.at.x = start + d; _ = s.continueTracking(t, with: nil); line += " at x=\(Int(start + d)): \(String(format: "%.3f", s.value))" }
                s.endTracking(t, with: nil)
            }
            p(line)
        }
    }
    exit(0)
} } } } }
