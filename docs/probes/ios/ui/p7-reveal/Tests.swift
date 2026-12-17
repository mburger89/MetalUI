// Test of probe IOS-P7. Each case logs the HUD (keyboard top, scroll offset, the focused field's frame, caret) before and
// some time after each step. Steps are real taps and, for typing, the software keyboard.
import XCTest

@MainActor final class P7Tests: XCTestCase {
    func hud(_ app: XCUIApplication) -> String { Probe.label(app, "hud") }
    func note(_ app: XCUIApplication, _ what: String, wait: TimeInterval = 1.6) {
        Probe.sleep(wait)
        Probe.log("P7 \(what): \(hud(app))")
    }
    func launch(_ mode: String) -> XCUIApplication {
        let app = Probe.launch(["CASE": mode])
        XCTAssertTrue(Probe.wait(5) { app.buttons["f5"].exists })
        Probe.sleep(1.0)
        Probe.log("P7 ===== \(mode)")
        Probe.log("P7 start: \(hud(app))")
        return app
    }
    func testRows() {
        let app = launch("rows")
        // A row already visible above the keyboard's top (about y 546): row 3 sits near y 270.
        app.textFields["row3"].tap(); note(app, "tap row3 (visible)")
        app.textFields["row10"].tap(); note(app, "tap row10 (near y 650, behind the keyboard once up)")
        app.buttons["f25"].tap(); note(app, "focus row25 by button")
        app.buttons["f5"].tap(); note(app, "focus row5 by button (above)")
        Probe.shot("p7-rows")
        app.terminate()
    }
    func testTall() {
        let app = launch("tall")
        // The editor's top at y ~ 190, 700 tall. Tap it near its top.
        app.textViews["editor"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap(); note(app, "tap the editor's top")
        Probe.shot("p7-tall-top")
        app.textViews["editor"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); note(app, "tap the editor's middle (visible part)")
        app.terminate()
    }
    func testEditorLines() {
        let app = launch("editorlines")
        app.textViews["editor"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); note(app, "tap the editor")
        for n in 1...3 {
            app.typeText("\n\n\n\n"); note(app, "after \(n * 4) more line breaks (typed)", wait: 1.0)
        }
        Probe.shot("p7-editorlines")
        app.terminate()
    }
    func testVertical() {
        let app = launch("vertical")
        app.textFields["editor"].exists ? app.textFields["editor"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() : app.textViews["editor"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        note(app, "tap the field's first line")
        app.typeText("\n\n\n\n"); note(app, "after 4 line breaks at the first line", wait: 1.0)
        Probe.shot("p7-vertical")
        app.terminate()
    }
    func testHorizontal() {
        let app = launch("horizontal")
        app.textFields["col0"].tap(); note(app, "tap col0")
        app.buttons["f2"].tap(); note(app, "focus col2 by button")
        app.buttons["f5"].tap(); note(app, "focus col5 by button")
        app.terminate()
    }
    func testBare() {
        let app = launch("bare")
        app.textViews["editor"].tap(); note(app, "tap the editor")
        for n in 1...3 { app.typeText("\n\n\n\n\n"); note(app, "after \(n * 5) more line breaks", wait: 1.0) }
        app.terminate()
    }
}
