// Test of probe P8: with a field focused and the keyboard up, three drags in the scroller: a short drag downward, a
// short drag upward, and a long drag downward that ends on the keyboard. After each: first responder and keyboard.
import XCTest

@MainActor final class P8Tests: XCTestCase {
    func hud(_ app: XCUIApplication) -> String { Probe.label(app, "hud") }
    func focusAny(_ app: XCUIApplication, _ container: String) {
        if container == "editor" { app.textViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        else { app.textFields.allElementsBoundByIndex.first(where: { $0.isHittable })?.tap() }
        _ = Probe.wait(6) { hud(app).contains("kb=546") }   // the keyboard really shows (its top edge from the notifications)
        Probe.sleep(1.0)
    }
    func run(_ container: String, _ mode: String) {
        let app = Probe.launch(["CONTAINER": container, "MODE": mode])
        XCTAssertTrue(Probe.wait(5) { !hud(app).isEmpty })
        Probe.sleep(1.0)
        let drags: [(String, (Double, Double), (Double, Double))] = [
            ("short drag down 300->420", (200, 300), (200, 420)),
            ("short drag up 450->300", (200, 450), (200, 300)),
            ("long drag down 300->800 (ends on the keyboard)", (200, 300), (200, 800)),
        ]
        for (name, a, b) in drags {
            focusAny(app, container)
            let before = hud(app)
            Probe.drag(app, from: a, to: b, hold: 0.05)
            Probe.sleep(1.2)
            Probe.log("P8 \(container) \(mode) \(name): [\(before)] -> [\(hud(app))] keyboards=\(app.keyboards.count)")
        }
        app.terminate()
    }
    func modes(_ c: String) { for m in ["automatic", "immediately", "interactively", "never"] { run(c, m) } }
    func testScroll() { modes("scroll") }
    func testList() { modes("list") }
    func testEditor() { modes("editor") }
    func testForm() { modes("form") }
}
