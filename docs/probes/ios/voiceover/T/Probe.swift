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

    // Clears Switch Control's alert if it was left up (tap Cancel in SpringBoard).
    func testDismissAlert() { let s = XCUIApplication(bundleIdentifier: "com.apple.springboard"); let b = s.alerts.buttons["Cancel"]; if b.waitForExistence(timeout: 4) { b.tap() }; sleep(2); note("alerts left \(s.alerts.count)") }
}
