// Test of probe P4: Return in a single-line field, per CASE. Software Return when the software keyboard shows (default), hardware Return (typeKey) under PROBE_HWKB=1.
import XCTest

@MainActor final class P4Tests: XCTestCase {
    func returnKey(_ app: XCUIApplication) -> XCUIElement {
        let names = ["return", "Return", "done", "Done", "go", "Go", "search", "Search", "send", "Send", "next", "Next", "join", "Join", "continue", "Continue", "route", "Route"]
        for n in names { let k = app.keyboards.keys[n]; if k.exists { return k }; let b = app.keyboards.buttons[n]; if b.exists { return b } }
        return app.keyboards.keys["return"]
    }
    func run(_ mode: String) {
        for hardware in [false, true] {
            let app = Probe.launch(["CASE": mode])
            XCTAssertTrue(Probe.wait(5) { app.textFields["A"].exists })
            app.textFields["A"].tap(); Probe.sleep(1.0)
            Probe.sleep(1.0)
            let k = returnKey(app)
            let keyLabel = k.exists ? k.label : "?"
            if hardware {
                // Does a hardware key reach the field at all? (typeKey with the software keyboard showing)
                app.typeKey("x", modifierFlags: []); Probe.sleep(0.5)
                Probe.log("P4 case=\(mode) hardware-x -> \(Probe.label(app, "status"))")
            }
            let before = Probe.label(app, "status")
            // a hardware Return is typeKey("\n"); XCUITest's `.return` and "\r" do nothing here; software: typeText("\n")
            if hardware { app.typeKey("\n", modifierFlags: []) } else { app.typeText("\n") }
            Probe.sleep(1.0)
            Probe.log("P4 case=\(mode) \(hardware ? "hardware" : "software") returnKeyLabel=\(keyLabel) [\(before)] -> \(Probe.label(app, "status")) keyboard=\(app.keyboards.count)")
            app.terminate()
        }
    }
    func testNone() { run("none") }
    func testSubmit() { run("submit") }
    func testMove() { run("move") }
    func testLabel() { run("label") }
    func testClear() { run("clear") }
}
