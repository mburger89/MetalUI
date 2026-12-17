// Test of probe IOS-P5: Return in a vertical field, software key and hardware key, per CASE.
import XCTest

@MainActor final class P5Tests: XCTestCase {
    func returnKey(_ app: XCUIApplication) -> XCUIElement {
        let names = ["return", "Return", "done", "Done", "go", "Go", "search", "Search", "send", "Send", "next", "Next", "join", "Join", "continue", "Continue", "route", "Route"]
        for n in names { let k = app.keyboards.keys[n]; if k.exists { return k }; let b = app.keyboards.buttons[n]; if b.exists { return b } }
        return app.keyboards.keys["return"]
    }
    func run(_ mode: String) {
        for hardware in [false, true] {
            let app = Probe.launch(["CASE": mode])
            XCTAssertTrue(Probe.wait(5) { app.descendants(matching: .any)["A"].exists })
            app.descendants(matching: .any)["A"].tap(); Probe.sleep(1.0)
            let k = returnKey(app)
            let keyLabel = k.exists ? k.label : "?"
            let before = Probe.label(app, "status")
            if hardware { app.typeKey(.return, modifierFlags: []) } else { k.tap() }
            Probe.sleep(1.0)
            Probe.log("P5 case=\(mode) \(hardware ? "hardware" : "software") returnKeyLabel=\(keyLabel) [\(before)] -> \(Probe.label(app, "status")) keyboard=\(app.keyboards.count)")
            app.terminate()
        }
    }
    func testPlain() { run("plain") }
    func testSubmit() { run("submit") }
    func testDone() { run("done") }
    func testSubmitDone() { run("submitdone") }
    func testEditor() { run("editor") }
}
