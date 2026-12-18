// Test of probe IOS-P3: with field A focused (keyboard up), one real tap on each non-text target; which field is first
// responder afterwards and is the keyboard still showing.
import XCTest

@MainActor final class P3Tests: XCTestCase {
    func testTapOutside() {
        let app = Probe.launch()
        XCTAssertTrue(Probe.wait(5) { app.textFields["A"].exists })
        let targets = ["B", "plain", "button", "toggle", "tapArea", "inert", "list", "scroll"]
        for t in targets {
            app.textFields["A"].tap(); Probe.sleep(0.8)
            let before = Probe.label(app, "status")
            let kbBefore = app.keyboards.count
            let el = app.descendants(matching: .any)[t].firstMatch
            let f = el.frame
            // Tap the element's centre (the list and the scroll area: inside a row / an empty bit).
            Probe.tap(app, x: f.midX, y: f.midY)
            Probe.sleep(0.9)
            Probe.log("P3 tap \(t) at (\(Int(f.midX)),\(Int(f.midY))) [\(before) kb=\(kbBefore)] -> \(Probe.label(app, "status")) kb=\(app.keyboards.count)")
            Probe.shot("p3-after-\(t)")
        }
        // Also the empty space below the scroller.
        app.textFields["A"].tap(); Probe.sleep(0.8)
        Probe.tap(app, x: 200, y: 330)  // above the keyboard, inside the Spacer
        Probe.sleep(0.9)
        Probe.log("P3 tap spacer (200,330) -> \(Probe.label(app, "status")) kb=\(app.keyboards.count)")
        // A tap on A's own text while focused keeps focus (control).
        app.terminate()
    }
}
