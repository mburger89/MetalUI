// Test of probe P11: software keys (tapping the on-screen keyboard) and hardware keys (XCUIElement.typeKey) against
// `onKeyPress`, per CASE. After each key the log carries the handler's lines and the status (text, submits).
import XCTest

@MainActor final class P11Tests: XCTestCase {
    func returnKey(_ app: XCUIApplication) -> XCUIElement {
        let names = ["return", "Return", "done", "Done", "go", "Go", "search", "Search", "send", "Send", "next", "Next", "join", "Join", "continue", "Continue", "route", "Route"]
        for n in names { let k = app.keyboards.keys[n]; if k.exists { return k }; let b = app.keyboards.buttons[n]; if b.exists { return b } }
        return app.keyboards.keys["return"]
    }
    func step(_ app: XCUIApplication, _ name: String, _ act: () -> Void) {
        let before = Probe.label(app, "status")
        Probe.log("P11 --- \(name)")
        act(); Probe.sleep(0.7)
        Probe.log("P11 status [\(before)] -> \(Probe.label(app, "status"))")
    }
    func run(_ mode: String) {
        let app = Probe.launch(["CASE": mode])
        XCTAssertTrue(Probe.wait(5) { app.descendants(matching: .any)["A"].exists })
        Probe.log("P11 ===== case \(mode)")
        if mode == "view" { app.buttons["focusbtn"].tap() } else { app.descendants(matching: .any)["A"].tap() }; Probe.sleep(1.0)
        if mode != "view" {
            step(app, "software letter a") { app.typeText("a") }
            step(app, "software space") { app.typeText(" ") }
            step(app, "software delete") { app.typeText(XCUIKeyboardKey.delete.rawValue) }
            step(app, "software return") { app.typeText("\n") }
            app.descendants(matching: .any)["A"].tap(); Probe.sleep(0.6)
        }
        step(app, "hardware a") { app.typeKey("a", modifierFlags: []) }
        step(app, "hardware shift-A") { app.typeKey("A", modifierFlags: .shift) }
        step(app, "hardware return (.return, CR)") { app.typeKey(.return, modifierFlags: []) }
        step(app, "hardware return (LF)") { app.typeKey("\n", modifierFlags: []) }
        app.descendants(matching: .any)["A"].tap(); Probe.sleep(0.8)   // Return resigned the field: focus it again
        step(app, "hardware delete") { app.typeKey(.delete, modifierFlags: []) }
        step(app, "hardware left arrow") { app.typeKey(.leftArrow, modifierFlags: []) }
        step(app, "hardware tab") { app.typeKey(.tab, modifierFlags: []) }
        step(app, "hardware escape") { app.typeKey(.escape, modifierFlags: []) }
        step(app, "hardware space") { app.typeKey(" ", modifierFlags: []) }
        step(app, "hardware cmd-a") { app.typeKey("a", modifierFlags: .command) }
        app.terminate()
    }
    func testIgnore() { run("ignore") }
    func testHandle() { run("handle") }
    func testView() { run("view") }
}
