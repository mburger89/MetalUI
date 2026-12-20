// Test of probe P13: real touches on UIViewRepresentable views (iOS stage 5, Task L0). Arms UT1..UT7.
import XCTest

@MainActor final class P13Tests: XCTestCase {
    func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func start(_ c: String, wait id: String) -> XCUIApplication {
        let app = Probe.launch(["CASE": c])
        XCTAssertTrue(Probe.wait(8) { self.el(app, id).exists }, "\(id) not found")
        Probe.log("P13 ===== case \(c)"); Probe.sleep(0.6); return app
    }
    func offset(_ app: XCUIApplication) -> String { el(app, "offset").label }
    func tapEl(_ e: XCUIElement, _ name: String) { Probe.log("P13 TEST t=\(String(format: "%.3f", CACurrentMediaTime())) send tap \(name)"); e.tap() }
    func dragEl(_ app: XCUIApplication, _ e: XCUIElement, dx: Double, dy: Double, hold: Double = 0.05, name: String) {
        let f = e.frame; let sx = f.midX, sy = f.midY
        Probe.log("P13 TEST t=\(String(format: "%.3f", CACurrentMediaTime())) drag \(name) from (\(Int(sx)),\(Int(sy))) by (\(Int(dx)),\(Int(dy))) hold=\(hold) outerBefore=\(offset(app))")
        Probe.drag(app, from: (sx, sy), to: (sx + dx, sy + dy), hold: hold); Probe.sleep(1.2)
        Probe.log("P13 TEST drag done outerAfter=\(offset(app))")
    }

    func testUT1a() { let app = start("ut1a", wait: "btn"); for i in 1...3 { tapEl(el(app, "btn"), "btn inside ScrollView #\(i)"); Probe.sleep(0.8) }
        for h in [0.5, 1.0] { Probe.log("P13 TEST t=\(String(format: "%.3f", CACurrentMediaTime())) press btn for \(h) s inside ScrollView"); el(app, "btn").press(forDuration: h); Probe.sleep(0.8) }
        app.terminate() }
    func testUT1b() { let app = start("ut1b", wait: "btn"); for i in 1...3 { tapEl(el(app, "btn"), "btn outside ScrollView #\(i)"); Probe.sleep(0.8) }
        for h in [0.5, 1.0] { Probe.log("P13 TEST t=\(String(format: "%.3f", CACurrentMediaTime())) press btn for \(h) s outside ScrollView"); el(app, "btn").press(forDuration: h); Probe.sleep(0.8) }
        app.terminate() }
    func testUT2() {
        let app = start("ut2", wait: "rep")
        dragEl(app, el(app, "rep"), dx: 0, dy: -250, name: "plain view in ScrollView, quick drag (hold 0.05)"); app.terminate()
    }
    func testUT2h() {
        let app = start("ut2h", wait: "rep")
        dragEl(app, el(app, "rep"), dx: 0, dy: -250, hold: 0.5, name: "plain view in ScrollView, drag after a 0.5 s hold"); app.terminate()
    }
    func testUT3v() {
        let app = start("ut3v", wait: "rep")
        dragEl(app, el(app, "rep"), dx: 0, dy: -150, name: "vertical inner scroller, inside range")
        dragEl(app, el(app, "rep"), dx: 0, dy: -250, name: "again")
        dragEl(app, el(app, "rep"), dx: 0, dy: -250, name: "again (runs into the inner end at 900?)")
        dragEl(app, el(app, "rep"), dx: 0, dy: -250, name: "again (past the inner end: chaining?)")
        dragEl(app, el(app, "rep"), dx: 0, dy: 250, name: "back down")
        app.terminate()
    }
    func testUT3h() {
        let app = start("ut3h", wait: "rep")
        dragEl(app, el(app, "rep"), dx: -200, dy: 0, name: "horizontal inner scroller, along its axis")
        dragEl(app, el(app, "rep"), dx: 0, dy: -200, name: "horizontal inner scroller, across its axis (vertical drag)")
        app.terminate()
    }
    func testUT4() {
        let app = start("ut4", wait: "rep")
        dragEl(app, el(app, "rep"), dx: 0, dy: -150, name: "map vertical drag")
        dragEl(app, el(app, "rep"), dx: -100, dy: 0, name: "map horizontal drag")
        app.terminate()
    }
    func testUT5() {
        let app = start("ut5", wait: "rep")
        tapEl(el(app, "rep"), "plain rep (onTapGesture on it and on the ancestor)"); Probe.sleep(0.8)
        tapEl(el(app, "btn"), "button rep (onTapGesture on it and on the ancestor)"); Probe.sleep(0.8)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap(); Probe.log("P13 TEST tapped empty ancestor area"); Probe.sleep(0.8)
        Probe.log("P13 TEST long press on rep (contextMenu on it)")
        el(app, "rep").press(forDuration: 1.2); Probe.sleep(0.8)
        Probe.log("P13 TEST menu item visible after long press: \(app.buttons["Menu item"].exists)")
        app.terminate()
    }
    func testUT6() {
        let app = start("ut6", wait: "rep")
        tapEl(el(app, "rep"), "rep under a hit-testing overlay"); Probe.sleep(0.8)
        tapEl(el(app, "rep2"), "rep2 under an allowsHitTesting(false) overlay"); Probe.sleep(0.8)
        app.terminate()
    }
    func testUT7() {
        let app = start("ut7", wait: "slider")
        let s = el(app, "slider"); let f = s.frame
        Probe.log("P13 TEST slider frame \(f)")
        Probe.drag(app, from: (f.minX + 16, f.midY), to: (f.minX + f.width * 0.8, f.midY), hold: 0.05); Probe.sleep(1.0)
        Probe.log("P13 TEST after horizontal slider drag outer=\(offset(app)) slider=\(String(describing: s.value))")
        let sw = el(app, "sw")
        dragEl(app, sw, dx: 0, dy: -250, name: "vertical drag starting on the switch")
        Probe.log("P13 TEST switch value=\(String(describing: sw.value))")
        app.terminate()
    }
}
