// UIKit probe: presenting a `UIMenu` from code, the mechanism for `UIKitWindow.presentMenu` (iOS stage 3, 2026-12-17).
// Evidence for the `UC-` native menu ruling (docs/superpowers/2026-12-17-ios-control-styles-decisions.md).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/uikit-ios-menu.swift "iPad (A16)"
//
// A `UIButton` with no title, a `menu` and `showsMenuAsPrimaryAction`, opened with `UIControl.performPrimaryAction()`
// (iOS 17.4). The probe has no finger: whether it also opens while a touch is down elsewhere is NOT measured here.
//
// FINDINGS:
// - IOS-M1. It presents. `willDisplay` and `willEnd` reach the button's own `contextMenuInteraction(_:willDisplayMenuFor:)`
//   and `(_:willEndFor:)` overrides; `contextMenuInteraction?.dismissMenu()` closes it. 224 wide, its leading edge on the
//   anchor's, its top on the anchor's TOP: an iOS 26 menu covers the button it grows from.
// - IOS-M2, M3. It also presents from a hidden button and from one with `isUserInteractionEnabled` false, so the anchor can
//   never take a touch from the host view.
// - IOS-M4. A 1x1 anchor centres the menu on the point.
// - IOS-M5, M6. Near the bottom the menu opens upward and REVERSES its items unless `preferredMenuElementOrder` is `.fixed`.
// - IOS-M7. Near the trailing edge it is kept on screen.
// - IOS-M8. Removing the button ends the menu. IOS-M9. `updateVisibleMenu` replaces the items of an open menu.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad (A16), Xcode 27.3, two runs byte-identical.
//
// OUTPUT, verbatim:
//
//   device=iPad os=27.3 window=(0,0 820x1180)
//   === IOS-M1 bare UIButton with no title, alpha 1, dismissMenu
//     willDisplay
//     anchor=(200,300 80x34) _UIContextMenuView (200,300 224x130) _UIContextMenuListView (200,300 224x130) order=First,Second,Third firstRow=(220,318 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (232,314 45x26) _UIContextMenuListView (232,314 45x26) order=First,Second,Third firstRow=(236,317 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M2 isHidden
//     willDisplay
//     anchor=(200,300 80x34) _UIContextMenuView (200,300 224x130) _UIContextMenuListView (200,300 224x130) order=First,Second,Third firstRow=(220,318 184x18) font=15.0
//     willEnd
//     displayed
//     ended
//     after end:  order=
//   === IOS-M3 isUserInteractionEnabled false (touches pass through)
//     willDisplay
//     anchor=(200,300 80x34) _UIContextMenuView (200,300 224x130) _UIContextMenuListView (200,300 224x130) order=First,Second,Third firstRow=(220,318 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (232,314 45x26) _UIContextMenuListView (232,314 45x26) order=First,Second,Third firstRow=(236,317 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M4 1x1 anchor at a point
//     willDisplay
//     anchor=(200,300 1x1) _UIContextMenuView (89,300 224x130) _UIContextMenuListView (89,300 224x130) order=First,Second,Third firstRow=(109,318 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (178,300 45x26) _UIContextMenuListView (178,300 45x26) order=First,Second,Third firstRow=(182,304 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M5 near the bottom, automatic order
//     willDisplay
//     anchor=(200,1100 80x34) _UIContextMenuView (200,1004 224x130) _UIContextMenuListView (200,1004 224x130) order=Third,Second,First firstRow=(220,1022 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (232,1094 45x26) _UIContextMenuListView (232,1094 45x26) order=Third,Second,First firstRow=(236,1098 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M6 near the bottom, fixed order
//     willDisplay
//     anchor=(200,1100 80x34) _UIContextMenuView (200,1004 224x130) _UIContextMenuListView (200,1004 224x130) order=First,Second,Third firstRow=(220,1022 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (232,1094 45x26) _UIContextMenuListView (232,1094 45x26) order=First,Second,Third firstRow=(236,1098 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M7 near the trailing edge
//     willDisplay
//     anchor=(760,300 40x34) _UIContextMenuView (576,300 224x130) _UIContextMenuListView (576,300 224x130) order=First,Second,Third firstRow=(596,318 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (739,314 45x26) _UIContextMenuListView (739,314 45x26) order=First,Second,Third firstRow=(743,317 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M8 anchor removed while open
//     willDisplay
//     anchor=(200,300 80x34) _UIContextMenuView (200,300 224x130) _UIContextMenuListView (200,300 224x130) order=First,Second,Third firstRow=(220,318 184x18) font=15.0
//     willEnd
//     after end: _UIContextMenuView (232,314 45x26) _UIContextMenuListView (232,314 45x26) order=First,Second,Third firstRow=(236,317 37x4) font=15.0
//     displayed
//     ended
//   === IOS-M9 menu replaced while open
//     willDisplay
//     anchor=(200,300 80x34) _UIContextMenuView (200,300 224x130) _UIContextMenuListView (200,300 224x130) order=First,Second,Third firstRow=(220,318 184x18) font=15.0
//     displayed
//     after end: _UIContextMenuView (200,300 224x54) _UIContextMenuListView (200,300 224x54) order=Third firstRow=(220,318 184x18) font=15.0
//     willEnd

import SwiftUI
import UIKit

nonisolated func p(_ s: String) { print(s); fflush(stdout) }
@MainActor func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }
func r(_ c: CGRect) -> String { "(\(Int(c.minX.rounded())),\(Int(c.minY.rounded())) \(Int(c.width.rounded()))x\(Int(c.height.rounded())))" }

/// The candidate for `UIKitMenu.swift`: a control with no picture whose menu UIKit presents.
final class Anchor: UIButton {
    var t0 = CACurrentMediaTime()
    func ms() -> Int { Int((CACurrentMediaTime() - t0) * 1000) / 50 * 50 }
    override func contextMenuInteraction(_ i: UIContextMenuInteraction, willDisplayMenuFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) { super.contextMenuInteraction(i, willDisplayMenuFor: c, animator: animator); p("  willDisplay"); animator?.addCompletion { p("  displayed") } }
    override func contextMenuInteraction(_ i: UIContextMenuInteraction, willEndFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) { super.contextMenuInteraction(i, willEndFor: c, animator: animator); p("  willEnd"); animator?.addCompletion { p("  ended") } }
}
final class VC: UIViewController {
    func menu() -> UIMenu { UIMenu(children: [UIAction(title: "First") { _ in p("  chose First") }, UIAction(title: "Second") { _ in }, UIAction(title: "Third") { _ in }]) }
    func w(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }
    func frames() -> String {
        guard let win = view.window else { return "no window" }
        let hits = win.windowScene!.windows.flatMap { all($0) }.filter { String(describing: type(of: $0)).contains("ContextMenuListView") || String(describing: type(of: $0)).contains("ContextMenuView") }
        let labels = win.windowScene!.windows.flatMap { all($0) }.compactMap { $0 as? UILabel }.filter { ["First", "Second", "Third"].contains($0.text ?? "") }.sorted { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
        return hits.map { "\(type(of: $0)) \(r($0.convert($0.bounds, to: nil)))" }.joined(separator: " ") + " order=" + labels.map { $0.text! }.joined(separator: ",") + (labels.first.map { " firstRow=\(r($0.convert($0.bounds, to: nil))) font=\($0.font.pointSize)" } ?? "")
    }
    func arm(_ name: String, _ frame: CGRect, order: UIContextMenuConfiguration.ElementOrder = .automatic, setup: (Anchor) -> Void = { _ in }, end: (Anchor) -> Void) async {
        p("=== \(name)")
        let b = Anchor(frame: frame); b.menu = menu(); b.showsMenuAsPrimaryAction = true; b.preferredMenuElementOrder = order
        setup(b); view.addSubview(b)
        b.performPrimaryAction(); await w(1)
        p("  anchor=\(r(frame)) \(frames())")
        end(b); await w(1)
        p("  after end: \(frames())"); b.removeFromSuperview(); await w(0.3)
    }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); Task { @MainActor in
        await w(0.5); view.backgroundColor = .white
        p("device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion) window=\(r(view.window!.bounds))")
        let h = view.window!.bounds.height, wd = view.window!.bounds.width
        await arm("IOS-M1 bare UIButton with no title, alpha 1, dismissMenu", CGRect(x: 200, y: 300, width: 80, height: 34)) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M2 isHidden", CGRect(x: 200, y: 300, width: 80, height: 34), setup: { $0.isHidden = true }) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M3 isUserInteractionEnabled false (touches pass through)", CGRect(x: 200, y: 300, width: 80, height: 34), setup: { $0.isUserInteractionEnabled = false }) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M4 1x1 anchor at a point", CGRect(x: 200, y: 300, width: 1, height: 1)) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M5 near the bottom, automatic order", CGRect(x: 200, y: h - 80, width: 80, height: 34)) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M6 near the bottom, fixed order", CGRect(x: 200, y: h - 80, width: 80, height: 34), order: .fixed) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M7 near the trailing edge", CGRect(x: wd - 60, y: 300, width: 40, height: 34)) { $0.contextMenuInteraction?.dismissMenu() }
        await arm("IOS-M8 anchor removed while open", CGRect(x: 200, y: 300, width: 80, height: 34)) { $0.removeFromSuperview() }
        await arm("IOS-M9 menu replaced while open", CGRect(x: 200, y: 300, width: 80, height: 34)) { b in b.contextMenuInteraction?.updateVisibleMenu { _ in UIMenu(children: [UIAction(title: "Third") { _ in }]) } }
        exit(0)
    } }
}
struct Host: UIViewControllerRepresentable { func makeUIViewController(context: Context) -> VC { VC() }; func updateUIViewController(_ v: VC, context: Context) {} }
@main struct Probe: App { var body: some Scene { WindowGroup { Host().ignoresSafeArea() } } }
