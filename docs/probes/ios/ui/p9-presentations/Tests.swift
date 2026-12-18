// Test of probe IOS-P9: tap Present, wait for the presentation, tap its field (keyboard up), wait for the keyboard to settle.
import XCTest

@MainActor final class P9Tests: XCTestCase {
    func run(_ mode: String, behindFirst: Bool = false) {
        let app = Probe.launch(["CASE": mode])
        XCTAssertTrue(Probe.wait(5) { app.buttons["present"].exists })
        Probe.sleep(1.2)
        if behindFirst { app.textFields["behind"].tap(); Probe.sleep(1.5) }
        app.buttons["present"].tap()
        Probe.sleep(1.5)
        Probe.shot("p9-\(mode)-presented")
        let field = app.descendants(matching: .any)["inside"].firstMatch
        if field.exists {
            field.tap()
            XCTAssertTrue(Probe.wait(5) { app.keyboards.count > 0 })
            Probe.sleep(2.0)
            Probe.shot("p9-\(mode)-keyboard")
        } else { Probe.log("P9 \(mode) no inner field found") }
        app.terminate()
    }
    func testSheet() { run("sheet") }
    func testSheetMedium() { run("sheetMedium") }
    func testPopover() { run("popover") }
    func testAlert() { run("alert") }
    func testSheetOverKeyboard() { run("sheet", behindFirst: true) }
}
