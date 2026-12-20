// Test of probe P14: focus and the keyboard with a representable UITextField (iOS stage 5, Task L0). Arms UK1..UK7.
// The hardware-keyboard arms use XCUIElement.typeKey with the software keyboard up (the Simulator's hardware keyboard stays disconnected).
import XCTest

@MainActor final class P14Tests: XCTestCase {
    func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func start(_ c: String) -> XCUIApplication {
        let app = Probe.launch(["CASE": c])
        XCTAssertTrue(Probe.wait(8) { app.textFields["fa"].exists || self.el(app, "ukstatus").exists })
        Probe.log("P14 ===== case \(c)"); Probe.sleep(0.6); return app
    }
    func st(_ app: XCUIApplication) -> String { el(app, "status").label }
    func step(_ app: XCUIApplication, _ name: String, _ act: () -> Void) {
        let before = st(app); Probe.log("P14 TEST --- \(name)"); act(); Probe.sleep(0.9)
        Probe.log("P14 TEST status [\(before)] -> [\(st(app))] keyboardShown=\(app.keyboards.count > 0)")
    }
    func repField(_ app: XCUIApplication) -> XCUIElement { app.textFields["repfield"].exists ? app.textFields["repfield"] : el(app, "repfield") }

    func testUK123() {
        let app = start("uk1")
        step(app, "tap SwiftUI field A") { app.textFields["fa"].tap() }
        step(app, "tap representable field (@FocusState follows?)") { self.repField(app).tap() }
        step(app, "tap SwiftUI field B (keyboard stays up?)") { app.textFields["fb"].tap() }
        step(app, "button: focus = .rep (write focuses the UITextField?)") { app.buttons["setrep"].tap() }
        step(app, "button: focus = .b") { app.buttons["setb"].tap() }
        step(app, "tap representable field again") { self.repField(app).tap() }
        step(app, "button: clear focus") { app.buttons["clear"].tap() }
        app.terminate()
    }
    func testUK4() {
        let app = start("uk4")
        step(app, "tap representable field") { self.repField(app).tap() }
        step(app, "hardware Tab (rep -> next?)") { app.typeKey("\t", modifierFlags: []) }
        step(app, "hardware Tab again") { app.typeKey("\t", modifierFlags: []) }
        step(app, "hardware Shift-Tab") { app.typeKey("\t", modifierFlags: .shift) }
        step(app, "hardware Shift-Tab again") { app.typeKey("\t", modifierFlags: .shift) }
        app.terminate()
    }
    func testUK5a() {
        let app = start("uk5a")
        step(app, "tap rep field") { self.repField(app).tap() }
        step(app, "cmd-K (Button shortcut)") { app.typeKey("k", modifierFlags: .command) }
        step(app, "cmd-A (Button shortcut on cmd-A exists)") { app.typeKey("a", modifierFlags: .command) }
        step(app, "type z (replaces the text only if cmd-A selected it)") { app.typeKey("z", modifierFlags: []) }
        Probe.log("P14 TEST rep field value after cmd-A, z: \(String(describing: self.repField(app).value))")
        app.terminate()
    }
    func testUK5b() {
        let app = start("uk5b")
        step(app, "tap rep field") { self.repField(app).tap() }
        step(app, "cmd-K") { app.typeKey("k", modifierFlags: .command) }
        step(app, "cmd-A (no shortcut: select all?)") { app.typeKey("a", modifierFlags: .command) }
        step(app, "type z (replaces the text only if cmd-A selected it)") { app.typeKey("z", modifierFlags: []) }
        Probe.log("P14 TEST rep field value: \(String(describing: self.repField(app).value))")
        app.terminate()
    }
    func testUK6() {
        let app = start("uk6")
        step(app, "tap rep field") { self.repField(app).tap() }
        step(app, "hardware x (ancestor returns .handled)") { app.typeKey("x", modifierFlags: []) }
        Probe.log("P14 TEST rep value after x: \(String(describing: self.repField(app).value))")
        step(app, "hardware y (ancestor returns .ignored)") { app.typeKey("y", modifierFlags: []) }
        Probe.log("P14 TEST rep value after y: \(String(describing: self.repField(app).value))")
        app.terminate()
    }
    func testUK7() {
        let app = start("uk7")
        Probe.log("P14 TEST before: \(el(app, "ukstatus").label)")
        let f = repField(app)
        // the field sits at content y 650: on screen at y ~ 697, where the keyboard (top 516) will cover it
        f.tap(); Probe.sleep(1.5)
        Probe.log("P14 TEST after tap (keyboard up): \(el(app, "ukstatus").label) repFrame=\(f.frame) keyboardFrame=\(app.keyboards.firstMatch.frame)")
        app.terminate()
    }
}
