// Flow group 4 of Task 13: layout around the keyboard, sheet, rotation, lifecycle, code view, terminal.
import XCTest

@MainActor final class LayoutFlows: XCTestCase {
    func keyboardTop(_ app: XCUIApplication) -> Double { Double(app.keyboards.firstMatch.frame.minY) }

    func testKeyboardOverABottomField() {
        let app = Flow.launch("bottom")
        let field = app.textFields["bottom-field"]
        let before = field.frame
        field.tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(1.5)
        let kb = keyboardTop(app)
        let after = app.textFields["bottom-field"].frame
        Flow.note("FLOW bottom field: before maxY=\(before.maxY) after maxY=\(after.maxY) keyboard top=\(kb)")
        XCTAssertLessThanOrEqual(Double(after.maxY), kb + 1, "the field is above the keyboard")
        Flow.shot("bottom-field-keyboard")
        app.typeText("hi")
        Flow.sleep(0.5)
        XCTAssertTrue(app.staticTexts["echo: hi"].exists || Flow.ti().contains("hi"), "typing reaches the field")
    }

    func testKeyboardOverABottomBar() {
        let app = Flow.launch("bar")
        let before = app.textFields["bar-field"].frame
        app.textFields["bar-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(1.5)
        let after = app.textFields["bar-field"].frame
        let kb = keyboardTop(app)
        Flow.note("FLOW bottom bar: before maxY=\(before.maxY) after maxY=\(after.maxY) keyboard top=\(kb)")
        XCTAssertLessThanOrEqual(Double(after.maxY), kb + 1, "the bar rides above the keyboard")
        Flow.shot("bottom-bar-keyboard")
    }

    func testSheetWithAField() {
        let app = Flow.launch("sheet")
        app.buttons["open-sheet"].tap()
        XCTAssertTrue(Flow.wait(5) { app.textFields["sheet-field"].exists })
        app.textFields["sheet-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        app.typeText("abc")
        Flow.sleep(0.8)
        Flow.shot("sheet-field")
        XCTAssertTrue(Flow.ti().contains("abc"), "typed into the sheet's field: \(Flow.ti())")
        app.buttons["sheet-done"].tap()
        Flow.sleep(1.0)
        XCTAssertFalse(app.textFields["sheet-field"].exists, "the sheet closed")
    }

    func testRotateWithTheKeyboardUp() {
        let app = Flow.launch("bottom")
        app.textFields["bottom-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        XCUIDevice.shared.orientation = .landscapeLeft
        Flow.sleep(2.5)
        Flow.shot("rotated-landscape")
        let kbUp = app.keyboards.firstMatch.exists
        Flow.note("FLOW rotate: keyboard up after rotation=\(kbUp) field frame=\(app.textFields["bottom-field"].frame)")
        XCTAssertTrue(kbUp, "the keyboard stays up through a rotation")
        app.typeText("r")
        Flow.sleep(0.5)
        XCTAssertTrue(Flow.ti().contains("r"), "typing still works: \(Flow.ti())")
        XCUIDevice.shared.orientation = .portrait
        Flow.sleep(1.5)
    }

    func testBackgroundAndReturn() {
        let app = Flow.launch("fields")
        app.textFields["plain-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        app.typeText("keep")
        XCUIDevice.shared.press(.home)
        Flow.sleep(1.5)
        app.activate()
        Flow.sleep(2.0)
        Flow.shot("after-return")
        Flow.note("FLOW background: keyboard=\(app.keyboards.firstMatch.exists) ti=\(Flow.ti())")
        app.typeText("!")
        Flow.sleep(0.5)
        XCTAssertTrue(Flow.ti().contains("keep!"), "text kept and typing resumes: \(Flow.ti())")
    }

    func testCodeView() {
        let app = Flow.launch("code")
        Flow.sleep(1.5)
        Flow.shot("code-view")
        Flow.tap(app, x: 200, y: 300)
        Flow.sleep(1.5)
        let kb = app.keyboards.firstMatch.exists
        Flow.note("FLOW code view tap: keyboard=\(kb) ti=\(Flow.ti().prefix(120))")
        if kb { app.typeText("x"); Flow.sleep(0.5); Flow.note("FLOW code typed: \(Flow.ti().prefix(160))") }
        Flow.shot("code-view-focused")
    }

    func testTerminalLoopback() {
        let app = Flow.launch("terminal")
        Flow.sleep(1.5)
        Flow.tap(app, x: 200, y: 300)
        Flow.sleep(1.2)
        let kb = app.keyboards.firstMatch.exists
        // The terminal's element is not a text-entry node, so typeText finds no focus; the keys are tapped (typeText gap, human check).
        if kb { app.keyboards.keys["l"].tap(); app.keyboards.keys["s"].tap(); app.keyboards.buttons["return"].tap(); Flow.sleep(0.8) }
        Flow.shot("terminal")
        let term = Flow.appLines().filter { $0.hasPrefix("TERM") }
        Flow.note("FLOW terminal: keyboard=\(kb) bytes=\(term)")
        XCTAssertTrue(kb, "a tap on the terminal raises the keyboard")
        XCTAssertTrue(term.map { String($0.dropFirst(8)) }.joined() == "6c730d", "ls reached the terminal as bytes")
    }
}
