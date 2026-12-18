import UIKit
import Accessibility

// UIKit probe: who asks a custom view for its accessibility elements, and what does VoiceOver do with them
// (iOS stage 4, spec 2026-12-17-ios-stage4-voiceover.md section 2.1 and 2.2, plan Task 2, arms IOS-A2 to IOS-A4).
//
// One app, one logging view (`Host`) whose mode comes from the environment (`SIMCTL_CHILD_MODE=<mode>` with `xcrun simctl launch`):
//   clients  four buttons as `accessibilityElements`. Logs the FIRST occurrence of each query with the technology the system
//            says it serves (`AccessibilityRequest.current`) and a short stack, then counts. Prints a status line every 10 s
//            (VoiceOver, Switch Control, AssistiveTouch, Speak Screen, iOS 27 `isApplicationAccessibilityEnabled`) and every
//            status notification. IOS-A2. At 1 s it asks `focusItems(in:)` and posts `.layoutChanged` (V8).
//   late     answers "no elements" to the first read, publishes 0.1 s later and posts `.screenChanged(nil)` (V9, the
//            activation design of spec section 4).
//   walk     100 elements below the screen, element 1 adjustable, every call logged (focus, activate, increment, scroll,
//            escape, touches, key presses). REVEAL=1 makes an element scroll itself into view in
//            `accessibilityElementDidBecomeFocused` and post `.layoutChanged(nil)` (V10 without, V11 with).
//            ACTIVATE=true|false|alt (default alt: even items true, odd false) is `accessibilityActivate()`'s answer (IOS-A4).
//            Element 3 has an `accessibilityActivationPoint` away from its centre so a simulated touch shows where it lands.
// At start it also logs what the system's own controls return (`UITextField`, `UITextView`, secure field, menu button, switch trait
// bits; the Color's accessibilityName) and what `UIScrollView.accessibilityScroll(_:)` does for each direction (IOS-A3, V12).
//
// HOW TO RUN (always a UDID; two devices are called "iPhone Air"):
//   docs/probes/ios/voiceover/run-app-probe.sh <UDID> docs/probes/uikit-ios-accessibility-clients.swift          # clients, no driver
//   docs/probes/ios/voiceover/run.sh <UDID> docs/probes/uikit-ios-accessibility-clients.swift <XCUITest> [MODE=..]  # with a client
// run.sh starts the app, switches the clients named in CLIENTS on (private calls, simulator only, docs/probes/ios/voiceover/client.swift),
// runs one UI test from docs/probes/ios/voiceover/T/Probe.swift and prints the app's log.

//
// RECORDED OUTPUT AND FINDINGS. 2026-12-17, iPhone Air, iOS 27.2, UDID A2187CE7-2DB7-48DE-99F3-536B698B0440, Xcode 27.3 (SDK 27.3 against the
// 27.2 runtime). Every arm was run twice and the two runs agreed after the times and the counts of repeated queries were removed, except
// where said. Times below are seconds on the app's clock. "tech" is `AccessibilityRequest.current?.technology`.
//
// IOS-A2 (spec 2.1, V1 to V9). run.sh <UDID> <this file> sleep MODE=clients SLEEP=25 with CLIENTS=<name>; XCTest by the UI test `testTree`.
//   No XCTest was running in any of these but the XCTest row: XCTest switches the app's accessibility flag on by itself (an
//   `appAccessibility` notification, app=true, about 3 s after its first query), so a client measured beside a UI test is not measured alone.
//   - V1 none, 35 s, with `focusItems(in:)` at 1 s and `.layoutChanged` / `.screenChanged` posted every 10 s: NO read. app=false throughout. Reproduced.
//   - V2 VoiceOver (_AXSVoiceOverTouchSetEnabled(1) at +3 s): `voiceOverStatusDidChange` with vo=true at +2.4 to 3.0 s, `appAccessibility` app=true
//     0.02 s later. First read 1.9 s after the status flag (the spec says 3 s): isEl, count, at(0), hit (tech nil, one call), index, hit (tech
//     VoiceOver), then `accessibilityElementDidBecomeFocused` of item 0. Every call but one hit test has tech=VoiceOver. Reproduced.
//   - V3 Switch Control: `switchControlStatusDidChange` with sc=true 1.6 s after the call, app=true 8 s after it; app=true before launch when
//     it is already on. NO read of the view in 25 s, enabled mid-run or before launch (4 runs). Its reads come with the user's scanning,
//     which no tool here can start: UNSETTLED, as the spec says. Switch Control puts an alert over the app that survives in SpringBoard;
//     `_AXSAssistiveTouchScannerSetEnabled(0)` does not clear it or the preference: run.sh writes the preferences and the device was rebooted.
//   - V4 Full Keyboard Access: app=true 2.9 s after the call; NO read until Tab is typed (`testTab`, 2 runs). Then `accessibilityElements`
//     (tech nil) is read through `-[UIView focusItemsInRect:]`, with count and automationElements (tech nil) from XCTest's own key event.
//     Refines the spec: the read is the focus engine's first update, not the switching on. Reproduced.
//   - V5 Voice Control (_AXSCommandAndControlSetEnabled(1)): app=true 2.8 s after the call; NO read in 25 s, with `.layoutChanged` and
//     `.screenChanged` posted three times. NOT reproduced: the spec's "count and at when UIKit broadcasts a notification, technology nil" did not
//     happen. The same reads (isEl, count, at, tech nil, once, at launch) DO happen whenever the `ApplicationAccessibilityEnabled` preference is
//     already true when the app starts (it stayed true across a reboot after a Switch Control run until run.sh's cleanup wrote it false), so the
//     spec's V5 may have been that. Whether real Voice Control reads is UNSETTLED; the first-read rule (spec section 4) is unaffected.
//   - V6 XCTest (`testTree`, then a tap on "Item 2"): count and automationElements with tech=Automation first, then tech nil; the tap arrives
//     as ordinary touches at the element's centre (190, 390), accessibilityActivate is not called. Reproduced.
//   - V7 Zoom (_AXSZoomTouchSetEnabled(1)): app=false, no read. Reproduced (iOS 27 flag true for V2 to V6, false for V7).
//   - V8 inside V1: focusItems(in:) and a posted `.layoutChanged` cause no read while no client runs. Reproduced.
//   - V9 MODE=late (first read answered with no elements, `publish` 0.1 s later, `.screenChanged(nil)`): VoiceOver reads at, hit, index
//     0.0 to 0.6 s after the publish and focuses item 0 at once (`focused item=0`); XCUITest's first snapshot is empty and its next query finds
//     "Item 2" and taps it (a touch at (190, 390)). Reproduced for both.
//
// IOS-A3 (spec 2.2, V10 to V13). run.sh <UDID> <this file> testWalk|testGestures|testAdjust MODE=walk [REVEAL=1], CLIENTS=VoiceOverTouch.
//   `ctrl+opt+right` is VoiceOver's next element (the app sees two key presses, mods 262144 and 524288, and a focus callback).
//   - V10 (REVEAL=0, 14 elements at y = 120 + 100 i): the walk goes 0, 1, ... 13 with item 13 focused at y = 1420 in a 912-point window, never
//     asking for a scroll and not a call on the host; the next command after item 13 wraps to item 0. Reproduced.
//   - V11 (REVEAL=1: the element grows `off`, appends elements and posts `.layoutChanged(nil)` in DidBecomeFocused): the walk goes on through
//     item 16 (16 steps, the list grows as it goes) without wrapping; a `previous` goes back one. Reproduced.
//   - V12 (testGestures, a three-finger swipe by XCSynthesizedEventRecord, 0.2 s): fingers up gives `accessibilityScroll(.down)` (raw 4),
//     fingers down `.up` (3), fingers left `.left` (2), fingers right `.right` (1); each is first sent to the focused element (`element scroll`), and,
//     as it returns false, to the host (`HOST scroll`). Reproduced. For comparison, a bare UIScrollView (content 900 x 2000) called directly
//     returns false for all seven directions and moves nothing.
//   - V13: `ctrl+opt+up` calls accessibilityIncrement() on the focused adjustable element and `ctrl+opt+down` accessibilityDecrement() (testAdjust,
//     2 runs). A one-finger swipe up of 0.08 s over 150 points calls accessibilityIncrement() (the value goes 3, 4, 3, 4); the same swipe over
//     0.3 s and 0.6 s, and the swipe down, are read as touch exploration and move the focus instead. Reproduced, with the speed.
//   - Trait bits (VoiceOver on; UIKit returns 0 for them otherwise): UITextField 18, UITextView 18+47, secure UITextField 18+24, a UIButton with
//     a menu 0 (button only), UISwitch 0+53 (the spec's table does not list the switch). `UIColor(red:1,green:0,blue:0).accessibilityName` is "dark red".
//
// IOS-A4 (spec 2.2 "Not reached", spec 12 risk 1). Does anything call `accessibilityActivate()`? Largest open risk of the stage.
//   FOUND: YES, for an accessibility client that acts through `AXElement` (AccessibilityUtilities, the class Switch Control and Voice Control use):
//   docs/probes/ios/voiceover/axpress.swift finds the element at a point (`+[AXElement elementAtCoordinate:withVisualPadding:allowSameProcess:]`)
//   and sends `-press` or `-_performActivate`: both land in the element's `accessibilityActivate()` (4 runs, items 0 to 3 in MODE=walk ACTIVATE=alt):
//       ACTIVATE item=0 tech=nil -> true point=(190.0, 160.0)
//       ACTIVATE item=1 tech=nil -> false point=(190.0, 260.0)   then   TOUCH began (190.0, 260.0), TOUCH ended (190.0, 260.0)
//       ACTIVATE item=3 tech=nil -> false point=(60.0, 435.0)    then   TOUCH began (60.0, 435.0), TOUCH ended (60.0, 435.0)   (item 3 has a custom activation point)
//   So: UIKit calls accessibilityActivate() on the element (not the host), with `AccessibilityRequest.current` NIL; when it returns false it simulates
//   one touch (began and ended 0.06 s apart) at `accessibilityActivationPoint`, in the host view's coordinates. The bridge must therefore not read `AccessibilityRequest.current` for an activation.
//   NOT FOUND for VoiceOver itself in the simulator (2 runs each, ACTIVATE=alt): `ctrl+opt+space` (typed as " " and as `.space`),
//   `ctrl+opt+return`, a plain return, `XCUIElement.doubleTap`, `XCUIElement.tap`, and synthesized double taps ON the focused element and
//   away from it at gaps 0.05, 0.10, 0.15, 0.25 and 0.4 s, with 0.1 s touches too (testActivate, testActivateOnElement): no call. Every tap arrived
//   as an ordinary touch at the tapped point (the app saw 7 touch pairs for 8 gestures), `XCUIElement.tap` on "Item 0" moved VoiceOver's focus
//   and delivered no touch. UNSETTLED for real VoiceOver: a hardware check on a device stays owed (spec 12 risk 1). Tried and ruled out:
//   keys, taps, gaps; not tried: a Bluetooth keyboard's VO+Space on a device, the VoiceOver "Direct Touch" trait.

let t0 = ProcessInfo.processInfo.systemUptime
func log(_ s: String) { print(String(format: "%.2f ", ProcessInfo.processInfo.systemUptime - t0) + s); fflush(stdout) }
let env = ProcessInfo.processInfo.environment
let mode = env["MODE"] ?? "clients"
let activateAnswer = env["ACTIVATE"] ?? "alt"
let reveal = env["REVEAL"] == "1"
@MainActor func tech() -> String { AccessibilityRequest.current.map { $0.technology.rawValue } ?? "nil" }

final class El: UIAccessibilityElement {
    var i = 0; unowned(unsafe) let host: Host
    init(_ i: Int, _ h: Host) { self.i = i; host = h; super.init(accessibilityContainer: h) }
    override var isAccessibilityElement: Bool { get { true } set {} }
    override var accessibilityLabel: String? { get { "Item \(i)" } set {} }
    override var accessibilityTraits: UIAccessibilityTraits { get { i == 1 && mode == "walk" ? .adjustable : .button } set {} }
    override var accessibilityValue: String? { get { i == 1 && mode == "walk" ? "\(host.v)" : nil } set {} }
    var rect: CGRect { mode == "walk" ? CGRect(x: 40, y: 120 + 100 * CGFloat(i) - host.off, width: 300, height: 80) : CGRect(x: 40, y: 150 + 100 * CGFloat(i), width: 300, height: 80) }
    override var accessibilityFrame: CGRect { get { UIAccessibility.convertToScreenCoordinates(rect, in: host) } set {} }
    override var accessibilityActivationPoint: CGPoint { get {
        let f = accessibilityFrame
        return i == 3 ? CGPoint(x: f.minX + 20, y: f.minY + 15) : CGPoint(x: f.midX, y: f.midY) } set {} }
    override func accessibilityActivate() -> Bool {
        let r = activateAnswer == "true" ? true : activateAnswer == "false" ? false : i % 2 == 0
        log("ACTIVATE item=\(i) tech=\(tech()) -> \(r) point=\(accessibilityActivationPoint)"); return r }
    override func accessibilityIncrement() { log("increment"); host.v += 1 }
    override func accessibilityDecrement() { log("decrement"); host.v -= 1 }
    override func accessibilityScroll(_ d: UIAccessibilityScrollDirection) -> Bool { log("element scroll item=\(i) dir=\(d.rawValue)"); return false }
    override func accessibilityElementDidBecomeFocused() { log("focused item=\(i) frame=\(accessibilityFrame)"); if reveal { host.reveal(i) } }
    override func accessibilityElementDidLoseFocus() { log("unfocused item=\(i)") }
    override func accessibilityPerformEscape() -> Bool { log("escape item=\(i)"); return false }
}

final class Host: UIView {
    var seen: [String: Int] = [:], off: CGFloat = 0, v = 3, n = mode == "walk" ? 14 : 4, ready = true, pulled = false
    lazy var els: [El] = (0..<(mode == "walk" ? 100 : 4)).map { El($0, self) }
    func q(_ s: String) {
        let k = s + " tech=" + tech(); seen[k, default: 0] += 1
        if seen[k]! == 1 {
            log("QUERY " + k)
            if s != "isEl" { log("  " + Thread.callStackSymbols.dropFirst(2).prefix(9).map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst().filter { !$0.hasPrefix("0x") }.joined(separator: " ").prefix(70) }.joined(separator: "\n      ")) }
        }
        if mode == "late", !pulled { pulled = true; ready = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.ready = true; log("publish"); UIAccessibility.post(notification: .screenChanged, argument: nil) } }
    }
    var live: [El] { mode == "late" && !ready ? [] : Array(els.prefix(mode == "walk" ? n : 4)) }
    override var accessibilityElements: [Any]? { get { q("elements"); return live } set {} }
    override func accessibilityElementCount() -> Int { q("count"); return live.count }
    override func accessibilityElement(at i: Int) -> Any? { q("at"); return i < live.count ? live[i] : nil }
    override func index(ofAccessibilityElement e: Any) -> Int { q("index"); return live.firstIndex { $0 === e as AnyObject } ?? NSNotFound }
    override var automationElements: [Any]? { get { q("automation"); return live } set {} }
    override var isAccessibilityElement: Bool { get { q("isEl"); return false } set {} }
    override func accessibilityHitTest(_ p: CGPoint, event: UIEvent?) -> Any? { q("hit"); return live.first { $0.accessibilityFrame.contains(p) } }
    override func accessibilityScroll(_ d: UIAccessibilityScrollDirection) -> Bool { log("HOST scroll dir=\(d.rawValue)"); return false }
    override func accessibilityPerformEscape() -> Bool { log("HOST escape"); return true }
    override var canBecomeFirstResponder: Bool { true }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { log("TOUCH began \(t.first!.location(in: self)) count=\(t.count)") }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { log("TOUCH ended \(t.first!.location(in: self))") }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { log("KEY \(p.first?.key?.charactersIgnoringModifiers ?? "?") mods=\(p.first?.key?.modifierFlags.rawValue ?? 0)") }
    func reveal(_ i: Int) {
        let y = 120 + 100 * CGFloat(i) - off
        if y + 80 > bounds.height - 40 { off += y + 80 - (bounds.height - 40); n = max(n, i + 4); log("reveal off=\(off) n=\(n)"); setNeedsDisplay(); UIAccessibility.post(notification: .layoutChanged, argument: nil) }
        else if y < 100 { off = max(0, off - (100 - y)); log("reveal up off=\(off)"); setNeedsDisplay(); UIAccessibility.post(notification: .layoutChanged, argument: nil) }
    }
    override func draw(_ r: CGRect) { for e in els.prefix(mode == "walk" ? n : 4) { UIColor.systemTeal.setFill(); UIRectFill(e.rect); ("Item \(e.i)" as NSString).draw(at: e.rect.origin) } }
}

@main final class D: UIResponder, UIApplicationDelegate, UIWindowSceneDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: s.role); c.delegateClass = D.self; return c }
    /// One line per CHANGE of status: UIKit posts the same notification many times in a burst.
    var lastNote = ""
    func note(_ n: String) { let l = n + " " + status(); if l != lastNote { lastNote = l; log("NOTE " + l) } }
    func status() -> String {
        var s = "vo=\(UIAccessibility.isVoiceOverRunning) sc=\(UIAccessibility.isSwitchControlRunning) at=\(UIAccessibility.isAssistiveTouchRunning) speak=\(UIAccessibility.isSpeakScreenEnabled)"
        if #available(iOS 27, *) { s += " app=\(AccessibilitySettings.isApplicationAccessibilityEnabled)" }
        return s
    }
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let w = UIWindow(windowScene: scene as! UIWindowScene); window = w
        let vc = UIViewController(); let h = Host(frame: .zero); h.backgroundColor = .white; vc.view = h
        w.rootViewController = vc; w.makeKeyAndVisible(); _ = h.becomeFirstResponder()
        log("START mode=\(mode) " + status())
        for n in [UIAccessibility.voiceOverStatusDidChangeNotification, UIAccessibility.switchControlStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.note(n.rawValue) } }
        }
        if #available(iOS 27, *) {
            NotificationCenter.default.addObserver(forName: AccessibilitySettings.applicationAccessibilityEnabledDidChangeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.note("appAccessibility") } }
        }
        if mode == "clients" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                log("focusItems \(h.focusItems(in: h.bounds).count)"); log("focusSystem \(String(describing: UIFocusSystem.focusSystem(for: h)))")
                w.setNeedsFocusUpdate(); w.updateFocusIfNeeded()
                UIAccessibility.post(notification: .layoutChanged, argument: nil); log("posted layoutChanged nil")
            }
            var tick = 0   // every 10 s: the status, then alternately a layoutChanged and a screenChanged notification (the broadcast Voice Control reacts to)
            Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated {
                tick += 1; UIAccessibility.post(notification: tick % 2 == 1 ? .layoutChanged : .screenChanged, argument: nil); log("posted \(tick % 2 == 1 ? "layoutChanged" : "screenChanged") nil")
                log("TICK " + self.status() + " " + h.seen.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ", ")) } }
        }
        if mode == "walk" {
            // how a real UIScrollView answers a VoiceOver scroll (V12 baseline) and which trait bits UIKit's own controls carry
            let s = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 400)); s.contentSize = CGSize(width: 900, height: 2000); h.addSubview(s)
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {   // after run.sh switched VoiceOver on: UIKit returns these bits only then
                let tf = UITextField(), tv = UITextView(), sec = UITextField(); sec.isSecureTextEntry = true
                let mb = UIButton(type: .system, primaryAction: nil); mb.menu = UIMenu(children: [UIAction(title: "a") { _ in }]); mb.showsMenuAsPrimaryAction = true; let sw = UISwitch()
                func bits(_ t: UIAccessibilityTraits) -> String { (0..<64).filter { t.rawValue >> UInt64($0) & 1 == 1 }.map(String.init).joined(separator: "+") }
                log("trait bits: textField=\(bits(tf.accessibilityTraits)) textView=\(bits(tv.accessibilityTraits)) secure=\(bits(sec.accessibilityTraits)) menuButton=\(bits(mb.accessibilityTraits)) switch=\(bits(sw.accessibilityTraits)) red.accessibilityName=\(UIColor(red: 1, green: 0, blue: 0, alpha: 1).accessibilityName)")
                for d: UIAccessibilityScrollDirection in [.down, .down, .up, .right, .left, .next, .previous] {
                    let b = s.contentOffset; let r = s.accessibilityScroll(d); s.layoutIfNeeded(); log("UIScrollView accessibilityScroll(\(d.rawValue)) -> \(r) offset \(b) -> \(s.contentOffset)") }
                s.removeFromSuperview()
            }
        }
    }
}
