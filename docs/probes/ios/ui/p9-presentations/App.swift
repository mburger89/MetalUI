// SwiftUI probe P9: a sheet, a medium sheet, a popover and an alert with a TextField, keyboard up (iOS stage 2, Task 2,
// 2026-12-17). Evidence for spec S6/S8 (presentations and the keyboard); T9 takes the numbers.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p9-presentations "UT-T2" [P9Tests/testSheet,...]
//   CASE sheet (large), sheetMedium (.presentationDetents([.medium])), popover (.presentationCompactAdaptation(.popover)),
//   alert (.alert with a TextField), and testSheetOverKeyboard: a field behind is focused first, the sheet then opens
//   and its own field takes focus. The panel's own frames come from `panel-change` lines (the last per name).
//
// FINDINGS (iPhone 17, iOS 27.2; r1 = r2 for the presented frames, r3 = r4 for the panel frames; the first pair ran
// before the panel frames were added):
// - Keyboard end frame (0, 546, 402, 328) in every case. All presentations are in the same window (frame 0,0,402,874);
//   the keyboard is in the UITextEffectsWindow above.
// - sheet (large): the presented view is (0, 62, 402, 812); the panel inside it is (0,62,402,484): its bottom is the
//   keyboard's top, 546, its bottom inset 328, its field (16, 78, 370, 34), its bottom-pinned marker (16, 490, 370, 40).
//   So a sheet shrinks its content for the keyboard as the root does.
// - sheet over a keyboard already up: no keyboard hide/show gap needed; the keyboard hides (WillHide, DidHide) and shows again
//   once when the sheet's field takes focus, the final frames equal the plain sheet's.
// - sheetMedium: the presented view is (8, 100.08, 386, 765.92) and runs to y=866 behind the keyboard; the panel inside
//   it is (8, 100.08, 386, 445.85), bottom 546 = the keyboard's top, inset b333.33. The values carry fractions (field
//   height 32.65 for 34, marker 38.41 for 40): they look scaled by about 0.96 (386 / 402), which was not confirmed.
//   Whether the sheet had grown from the medium detent to a larger one was not measured.
// - popover (iPhone, .presentationCompactAdaptation(.popover)): a real popover 280 x 300 at (61, 154), a
//   _UIPopoverView with a glass background and a full-window _UIPopoverDimmingView; the keyboard does not move it
//   (its bottom 454 is above 546). Its field is (77, 170, 248, 34).
// - alert with a TextField: a _UIAlertControllerPhoneTVMacView 320 x 190 at (41, 209), the field (71, 274, 260, 35); the
//   keyboard does not move it. Both buttons 140 x 48 at y 335.
// - Not measured: iPad (no iPad simulator was booted; a popover there is a different case), landscape, interactive
//   dismissal of the sheet by dragging.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27; loads at start 70..380.
//
// OUTPUT (r3):
// P9 alert kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 alert keyboard-up presented[0] PlatformAlertController view=41.00 209.00 320.00 190.00 presentation=Optional<UIPresentationController> frameOfPresentedView=(0.0, 0.0, 
// P9 alert keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 alert keyboard-up uikit _UIAlertControllerPhoneTVMacView frame=41.00 209.00 320.00 190.00
// P9 alert keyboard-up uikit _UIAlertControllerInterfaceActionGroupView frame=41.00 209.00 320.00 190.00
// P9 alert keyboard-up uikit _UIAlertBackground frame=41.00 209.00 320.00 190.00
// P9 alert keyboard-up uikit _UIAlertControllerLayoutObservingContainerView frame=41.00 209.00 320.00 110.00
// P9 alert keyboard-up uikit _UIAlertControllerTextFieldViewCollectionCell frame=56.00 267.00 290.00 48.00
// P9 alert keyboard-up uikit _UIAlertControllerTextFieldView frame=56.00 267.00 290.00 48.00
// P9 alert keyboard-up uikit _UIAlertControllerTextField frame=71.00 274.00 260.00 35.00
// P9 alert keyboard-up uikit _UIAlertControllerGradientView frame=41.00 317.00 320.00 2.00
// P9 alert keyboard-up uikit _UIAlertControllerFilledBackgroundView frame=205.00 335.00 140.00 48.00
// P9 alert keyboard-up uikit _UIAlertControllerActionView frame=205.00 335.00 140.00 48.00
// P9 alert keyboard-up uikit _UIAlertControllerFilledBackgroundView frame=57.00 335.00 140.00 48.00
// P9 alert keyboard-up uikit _UIAlertControllerActionView frame=57.00 335.00 140.00 48.00
// P9 popover kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 popover keyboard-up presented[0] PresentationHostingController<AnyView> view=61.00 154.00 280.00 300.00 presentation=Optional<UIPresentationController> frameOfPresente
// P9 popover keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 popover keyboard-up uikit _UIPopoverDimmingView frame=0.00 0.00 402.00 874.00
// P9 popover keyboard-up uikit _UIPopoverView frame=61.00 154.00 280.00 300.00
// P9 popover keyboard-up uikit _UIPopoverShapeLayerChromeView frame=61.00 154.00 280.00 300.00
// P9 popover keyboard-up uikit _UIPopoverGlassBackground frame=61.00 154.00 280.00 300.00
// P9 popover keyboard-up uikit UICoreHostingView<GlassPopoverView> frame=61.00 154.00 280.00 300.00
// P9 popover keyboard-up uikit UIKitCorePlatformViewHost<PlatformViewRepresentableAdaptor<GlassPopoverContentViewRepresentable>> frame=61.00 154.00 280.00 300.00
// P9 sheet kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 sheet keyboard-up presented[0] PresentationHostingController<AnyView> view=0.00 62.00 402.00 812.00 presentation=Optional<UIPresentationController> frameOfPresentedVie
// P9 sheet keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 sheetMedium kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 sheetMedium keyboard-up presented[0] PresentationHostingController<AnyView> view=8.00 100.08 386.00 765.92 presentation=Optional<UIPresentationController> frameOfPrese
// P9 sheetMedium keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 sheet kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 sheet keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 sheet kbnote DidShow end=0.00 546.00 402.00 328.00
// P9 sheet keyboard-up presented[0] PresentationHostingController<AnyView> view=0.00 62.00 402.00 812.00 presentation=Optional<UIPresentationController> frameOfPresentedVie
// P9 sheet keyboard-up window UIWindow level=0.0 frame=0.00 0.00 402.00 874.00 key=true
// P9 popover panel-change innerField: 77.00 170.00 248.00 34.00
// P9 popover panel-change panel: 61.00 154.00 280.00 300.00 insets t0.00 l0.00 b0.00 r0.00
// P9 popover panel-change panelMarker: 77.00 398.00 248.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P9 sheet panel-change innerField: 16.00 78.00 370.00 34.00
// P9 sheet panel-change panel: 0.00 62.00 402.00 484.00 insets t0.00 l0.00 b328.00 r0.00
// P9 sheet panel-change panelMarker: 16.00 490.00 370.00 40.00 insets t0.00 l0.00 b0.00 r0.00
// P9 sheetMedium panel-change innerField: 23.36 115.44 355.27 32.65
// P9 sheetMedium panel-change panel: 8.00 100.08 386.00 445.85 insets t0.00 l0.00 b333.33 r0.00
// P9 sheetMedium panel-change panelMarker: 23.36 492.16 355.27 38.41 insets t0.00 l0.00 b0.00 r0.00

// App of probe IOS-P9: a presentation holding a TextField, with the keyboard up. CASE: `sheet` (large), `sheetMedium`
// (.presentationDetents([.medium])), `popover` (.popover with .presentationCompactAdaptation(.popover)), `alert` (an
// .alert with a TextField), `sheetOver` (the keyboard is already up from a field behind when the sheet opens, and the sheet's
// own field takes the focus). Reports frames in global coordinates of the presented content's marker (bottom pinned) and its
// field, the presented view controllers' frames in the window, and the keyboard notifications' end frames.
import SwiftUI
import UIKit

@main struct P9App: App { var body: some Scene { WindowGroup { P9View() } } }

struct P9View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "sheet"
    @State var shown = false
    @State var text = "behind"
    @State var inner = "inside"
    @State var frames: [String: String] = [:]
    @FocusState var behind: Bool
    @FocusState var inside: Bool
    var body: some View {
        VStack(spacing: 12) {
            TextField("", text: $text).textFieldStyle(.roundedBorder).focused($behind).accessibilityIdentifier("behind")
            Button("Present") { shown = true }.accessibilityIdentifier("present")
            Spacer()
        }.padding(20)
        .modifier(Presenter(mode: mode, shown: $shown, inner: $inner, inside: $inside))
        .onPreferenceChange(ProbeReportKey.self) { frames = $0 }
        .onAppear {
            ProbeKeyboard.install { s in
                ProbeLog.write("P9 \(mode) kbnote \(s)")
                if s.hasPrefix("DidShow") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dump("keyboard-up") } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { dump("before") }
        }
    }
    func dump(_ moment: String) {
        for (k, v) in frames.sorted(by: { $0.key < $1.key }) { ProbeLog.write("P9 \(mode) \(moment) \(k): \(v)") }
        var vc = ProbeWindow.window?.rootViewController
        var depth = 0
        while let p = vc?.presentedViewController {
            let v = p.view!
            let pc = p.presentationController
            ProbeLog.write("P9 \(mode) \(moment) presented[\(depth)] \(type(of: p)) view=\(ProbeWindow.rect(v)) presentation=\(type(of: pc as Any)) frameOfPresentedView=\(pc?.frameOfPresentedViewInContainerView ?? .zero)")
            vc = p; depth += 1
        }
        for w in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }) {
            ProbeLog.write("P9 \(mode) \(moment) window \(type(of: w)) level=\(w.windowLevel.rawValue) frame=\(ProbeWindow.rect(w)) key=\(w.isKeyWindow)")
        }
        for a in ProbeWindow.window?.probeDescendants().filter({ String(describing: type(of: $0)).contains("Alert") || String(describing: type(of: $0)).contains("Popover") }) ?? [] where a.window != nil {
            ProbeLog.write("P9 \(mode) \(moment) uikit \(type(of: a)) frame=\(ProbeWindow.rect(a))")
        }
    }
}

struct Presenter: ViewModifier {
    let mode: String
    @Binding var shown: Bool
    @Binding var inner: String
    var inside: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        switch mode {
        case "popover":
            content.popover(isPresented: $shown) { panel.presentationCompactAdaptation(.popover) }
        case "alert":
            content.alert("Title", isPresented: $shown) {
                TextField("alert field", text: $inner).accessibilityIdentifier("inside")
                Button("OK") {}
                Button("Cancel", role: .cancel) {}
            }
        case "sheetMedium":
            content.sheet(isPresented: $shown) { panel.presentationDetents([.medium]) }
        default:
            content.sheet(isPresented: $shown) { panel }
        }
    }
    var panel: some View {
        VStack(spacing: 8) {
            TextField("", text: $inner).textFieldStyle(.roundedBorder).focused(inside).accessibilityIdentifier("inside").probeReport("innerField")
            Spacer()
            Text("panel marker").frame(maxWidth: .infinity).frame(height: 40).background(Color.orange.opacity(0.4)).probeReport("panelMarker", insets: true)
        }.padding(16).frame(minWidth: 280, minHeight: 300).probeReport("panel", insets: true)
        .onPreferenceChange(ProbeReportKey.self) { f in
            for (k, v) in f.sorted(by: { $0.key < $1.key }) { ProbeLog.write("P9 \(mode) panel-change \(k): \(v)") }
        }
    }
}
