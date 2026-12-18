import XCTest

// UI tests for the VoiceOver probes (plan Task 2). Run one with run.sh. Lines starting "3F" are this side's log; the app's own
// log is printed after it. Environment for a test: any VAR given to run.sh arrives here as VAR.
final class Probe: XCTestCase {
    var env: [String: String] { ProcessInfo.processInfo.environment }
    var app: XCUIApplication { XCUIApplication(bundleIdentifier: env["BID"] ?? "") }
    let center = CGPoint(x: 120, y: 500)
    func note(_ s: String) { for l in s.split(separator: "\n", omittingEmptySubsequences: false) { NSLog("3F %@", String(l)) } }
    func launch(_ wait: UInt32 = 2) -> XCUIApplication { let a = app; a.activate(); sleep(wait); return a }
    /// VoiceOver's "next element" key command (control + option + right arrow) and friends.
    func vo(_ a: XCUIApplication, _ k: XCUIKeyboardKey, _ extra: XCUIElement.KeyModifierFlags = []) { var m: XCUIElement.KeyModifierFlags = [.control, .option]; m.formUnion(extra); a.typeKey(k, modifierFlags: m) }
    func touch(_ n: Int32, _ a: CGPoint, _ b: CGPoint, _ d: Double = 0.2, taps: Int32 = 1, gap: Double = 0.15) { multiTouch(n, a, b, d, taps, gap); usleep(1_300_000) }

    // V1, V2, V3, V5, V7: bring the app forward and let the app log what it is asked (SLEEP seconds, default 12).
    func testObserve() { _ = launch(1); sleep(UInt32(env["SLEEP"] ?? "12") ?? 12) }

    // V6: what XCTest finds in the view's elements, and a tap on one of them.
    func testTree() { let a = launch(); note("TREE\n" + a.debugDescription); a.buttons["Item 2"].tap(); sleep(1) }
    // V4: Full Keyboard Access: Tab moves UIKit's focus engine.
    func testTab() { let a = launch(1); a.typeKey(.tab, modifierFlags: []); sleep(2); a.typeKey(.tab, modifierFlags: []); sleep(2) }

    // V10, V11: VoiceOver's next-element command, N times (WALK, default 16).
    func testWalk() { let a = launch(3); let n = Int(env["WALK"] ?? "16") ?? 16
        for i in 0..<n { note("next \(i)"); vo(a, .rightArrow); usleep(1_100_000) }
        note("previous"); vo(a, .leftArrow); usleep(1_100_000) }

    // V12, V13: three-finger swipes in the four directions and a one-finger swipe up on an adjustable element.
    func testGestures() { let a = launch(); let c = center
        vo(a, .rightArrow); sleep(1)
        for (n, d) in [("three fingers up", CGPoint(x: 100, y: 250)), ("three fingers down", CGPoint(x: 100, y: 750)), ("three fingers left", CGPoint(x: 10, y: 500)), ("three fingers right", CGPoint(x: 250, y: 500))] {
            note(n); touch(3, c, d) }
        vo(a, .rightArrow); sleep(1)
        note("one finger up on item 1"); touch(1, c, CGPoint(x: 100, y: 300)) }

    // V13: increment/decrement on the adjustable element (item 1) by VoiceOver's key command and by one-finger swipes.
    func testAdjust() { let a = launch(3)
        vo(a, .rightArrow); sleep(1)
        note("VO key: ctrl+opt+up (increment)"); vo(a, .upArrow); sleep(1)
        note("VO key: ctrl+opt+down (decrement)"); vo(a, .downArrow); sleep(1)
        let p = CGPoint(x: 190, y: 270)
        for d in [0.08, 0.3, 0.6] { note("one finger swipe up, \(d) s"); touch(1, p, CGPoint(x: 190, y: 120), d) }
        note("one finger swipe down, 0.3 s"); touch(1, p, CGPoint(x: 190, y: 420), 0.3) }

    // A4: does anything reach accessibilityActivate()?
    func testActivate() { let a = launch(3); let w = a.windows.firstMatch
        vo(a, .rightArrow); sleep(1)
        note("VO key: ctrl+opt+space"); a.typeKey(" ", modifierFlags: [.control, .option]); sleep(2)
        note("VO key: ctrl+opt+space as XCUIKeyboardKey.space"); a.typeKey(.space, modifierFlags: [.control, .option]); sleep(2)
        note("VO key: ctrl+opt+return"); a.typeKey(.return, modifierFlags: [.control, .option]); sleep(2)
        note("plain return on the focused element"); a.typeKey(.return, modifierFlags: []); sleep(2)
        note("XCUIElement.doubleTap"); w.doubleTap(); sleep(2)
        for gap in [0.05, 0.10, 0.15, 0.25, 0.4] { note("synthesized double tap, gap \(gap)"); touch(1, center, center, 0, taps: 2, gap: gap) }
        note("synthesized single tap"); touch(1, center, center, 0, taps: 1)
        note("XCUIElement.tap on Item 0"); a.buttons["Item 0"].tap(); sleep(2) }

    // A4, second part: the double tap ON the focused element (Item 0 at (190, 160)), the way a VoiceOver user makes it,
    // at several gaps, and a two-finger double tap and a double tap with a hold.
    func testActivateOnElement() { let a = launch(3)
        let p = CGPoint(x: 190, y: 160)
        note("single tap on item 0 (VoiceOver explores)"); touch(1, p, p, 0, taps: 1)
        for gap in [0.05, 0.10, 0.15, 0.25, 0.4] { note("double tap on item 0, gap \(gap)"); touch(1, p, p, 0, taps: 2, gap: gap) }
        note("double tap on item 0, 0.1 s touches"); touch(1, p, p, 0.1, taps: 2, gap: 0.3)
        note("double tap off the element at (120, 700) with item 0 focused"); touch(1, CGPoint(x: 120, y: 700), CGPoint(x: 120, y: 700), 0, taps: 2, gap: 0.15)
        _ = a }

    // A5, A6: VoiceOver's next element FIRSTS times (moves the focus into the scroller), then SWIPES three-finger swipes up
    // (content moves down) at a point outside the scroller so no pan arrives (INSIDE=1: through it), then NEXTS more next-element commands.
    func testScroll() { let a = launch(3)
        func n(_ k: String, _ d: String) -> Int { Int(env[k] ?? d) ?? 0 }
        for i in 0..<n("FIRSTS", "1") { note("next (first) \(i)"); vo(a, .rightArrow); usleep(1_200_000) }
        let from = env["INSIDE"] == "1" ? CGPoint(x: 120, y: 350) : CGPoint(x: 120, y: 880), to = env["INSIDE"] == "1" ? CGPoint(x: 120, y: 150) : CGPoint(x: 120, y: 760)
        for i in 0..<n("SWIPES", "3") { note("three fingers up #\(i)"); touch(3, from, to); sleep(1) }
        for i in 0..<n("NEXTS", "0") { note("next \(i)"); vo(a, .rightArrow); usleep(1_200_000) } }

    // MARK: Task 6: real VoiceOver on Examples/iOSDemo (run.sh <UDID> app:<iOSDemo.app> <test> [METALUI_DEMO=<name>] [METALUI_TRACE_ACCESSIBILITY=1] ...)

    /// The centre of the first element with this label (a query through the app's own elements, as XCUITest sees them), or nil.
    func centre(_ a: XCUIApplication, _ label: String) -> CGPoint? {
        let e = a.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        guard e.waitForExistence(timeout: 4) else { return nil }
        let f = e.frame; return CGPoint(x: f.midX, y: f.midY)
    }

    /// STEPS="next;next;tap:Open sheet;prev;swipe3:up;swipe3:down;sleep:2;dump" run one after another. The app's own log
    /// (METALUI_TRACE_ACCESSIBILITY=1: AXFOCUS, AXPOST, AXSCROLL lines) is what counts; this side logs the step it is on.
    ///   next, prev        VoiceOver's next and previous element key commands (ctrl+opt+right and left), then STEP_US (default 1.2 s)
    ///   tap:<label>       a synthesized single tap at the centre of the element XCUITest finds by that label
    ///   dtap:<label>      a synthesized double tap there (under VoiceOver: activates the focused element, if the harness's taps count)
    ///   tap@x,y           the same at a point
    ///   swipe3:<dir>      a three-finger swipe (up, down, left, right) from FROM (default 120,300), 120 points long
    ///   escape            VoiceOver's escape key command (ctrl+opt+escape) and the plain escape key
    ///   sleep:<s>, dump   wait; log the app's debugDescription
    func testDemoFlow() { let a = launch(Int(env["LAUNCH_WAIT"] ?? "4").map { UInt32($0) } ?? 4)
        let us = UInt32(env["STEP_US"] ?? "1200000") ?? 1_200_000
        for raw in (env["STEPS"] ?? "next").split(separator: ";") {
            let step = raw.trimmingCharacters(in: .whitespaces); note("step \(step)")
            if step == "next" { vo(a, .rightArrow); usleep(us) }
            else if step == "prev" { vo(a, .leftArrow); usleep(us) }
            else if step.hasPrefix("tap:") { if let c = centre(a, String(step.dropFirst(4))) { touch(1, c, c, 0) } else { note("NOT FOUND \(step)") } ; usleep(us) }
            else if step.hasPrefix("dtap:") { if let c = centre(a, String(step.dropFirst(5))) { touch(1, c, c, 0, taps: 2, gap: 0.15) } else { note("NOT FOUND \(step)") } ; usleep(us) }
            else if step.hasPrefix("tap@") { let p = step.dropFirst(4).split(separator: ",").compactMap { Double($0) }; if p.count == 2 { let c = CGPoint(x: p[0], y: p[1]); touch(1, c, c, 0) }; usleep(us) }
            else if step.hasPrefix("swipe3:") {
                let f = (env["FROM"] ?? "120,300").split(separator: ",").compactMap { Double($0) }; let from = CGPoint(x: f[0], y: f[1])
                let d = ["up": CGPoint(x: 0, y: -120), "down": CGPoint(x: 0, y: 120), "left": CGPoint(x: -100, y: 0), "right": CGPoint(x: 100, y: 0)][String(step.dropFirst(7))] ?? .zero
                touch(3, from, CGPoint(x: from.x + d.x, y: from.y + d.y)); usleep(us) }
            else if step == "escape" { vo(a, .escape); usleep(us); a.typeKey(.escape, modifierFlags: []); usleep(us) }
            else if step.hasPrefix("sleep:") { sleep(UInt32(step.dropFirst(6)) ?? 1) }
            else if step == "dump" { note("TREE\n" + a.debugDescription) }
        } }

    /// XCUITest alone (CLIENTS=none) over the walk demo: find a button by label and tap it, see its result, toggle a switch, read the
    /// tree's text. Prints `3F CHECK <name> <ok|FAIL> <detail>` lines.
    func testXCUITestDemo() { let a = launch(4)
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { note("CHECK \(name) \(ok ? "ok" : "FAIL") \(detail)") }
        func el(_ label: String) -> XCUIElement { a.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch }
        let sheetButton = el("Open sheet")
        check("button found by label", sheetButton.waitForExistence(timeout: 4))
        let dump = a.debugDescription
        for text in ["VoiceOver walk", "Open sheet", "Delete…", "Wi-Fi", "Quantity 2, Increment", "status idle"] {
            check("debugDescription has \"\(text)\"", dump.contains(text)) }
        sheetButton.tap(); sleep(2)
        check("tap opened the sheet", el("A sheet").exists)
        el("Close sheet").tap(); sleep(2)
        check("tap on the sheet's button closed it and set the status", el("status Sheet closed").exists && !el("A sheet").exists)
        let toggle = el("Wi-Fi")
        let before = String(describing: toggle.value ?? "nil"); toggle.tap(); sleep(1)
        let after = String(describing: el("Wi-Fi").value ?? "nil")
        check("toggle flips", before != after, "\(before) -> \(after)")
        el("Quantity 2, Increment").tap(); sleep(1)
        check("stepper increments", el("Quantity 3, Increment").exists)
        let field = el("Name"); field.tap(); sleep(1)
        for k in ["M", "a", "x"] { a.typeKey(k, modifierFlags: []) }
        sleep(1)
        check("text field takes key events", String(describing: el("Name").value ?? "").contains("Max"), String(describing: el("Name").value ?? "nil")) }

    /// N next-element commands, the way the plan's forty-step walk goes (WALK, default 40).
    func testDemoWalk() { let a = launch(4); let n = Int(env["WALK"] ?? "40") ?? 40; let us = UInt32(env["STEP_US"] ?? "1200000") ?? 1_200_000
        for i in 0..<n { note("next \(i)"); vo(a, .rightArrow); usleep(us) } }

    // Clears Switch Control's alert if it was left up (tap Cancel in SpringBoard).
    func testDismissAlert() { let s = XCUIApplication(bundleIdentifier: "com.apple.springboard"); let b = s.alerts.buttons["Cancel"]; if b.waitForExistence(timeout: 4) { b.tap() }; sleep(2); note("alerts left \(s.alerts.count)") }
}
