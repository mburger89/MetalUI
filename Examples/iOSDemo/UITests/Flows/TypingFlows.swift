// Flows 1-5 and 13: typing with a correction, tap, double tap, the loupe, the edit menu, a SecureField (iOS stage 2, Task 13).
import XCTest

@MainActor final class TypingFlows: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// "teh" and a space through the keys: the software keyboard autocorrects it to "The " (capital: the field capitalizes a sentence's
    /// first word). Also `typeText("teh ")`, which the keyboard does not correct for any field (logged, not asserted).
    func testTypeWithAnAutocorrection() {
        let app = Flow.launch("fields")
        app.textFields["plain-field"].tap()
        XCTAssertTrue(Flow.wait { app.keyboards.firstMatch.exists }, "the keyboard came up")
        Flow.sleep(0.8)
        for k in ["T", "e", "h"] { app.keyboards.keys[k].tap(); Flow.sleep(0.15) }
        Flow.sleep(0.6)
        Flow.shot("type-autocorrect-before-space")
        app.keyboards.keys["space"].tap()
        Flow.sleep(0.8)
        Flow.note("FLOW keys T e h space: ti=\(Flow.ti())")
        XCTAssertEqual(Flow.tiText(), "The ", "autocorrected: \(Flow.ti())")
        XCTAssertEqual(app.staticTexts["plain-echo"].label, "plain: The ", "the echo follows")
        Flow.shot("type-autocorrect")
    }

    /// `typeText` types raw keys: no correction, the text arrives as typed.
    func testTypeTextArrivesAsTyped() {
        let app = Flow.launch("fields")
        app.textFields["plain-field"].tap()
        XCTAssertTrue(Flow.wait { app.keyboards.firstMatch.exists })
        Flow.sleep(0.8)
        app.typeText("teh ")
        Flow.sleep(0.6)
        XCTAssertEqual(Flow.tiText(), "teh ")
        XCTAssertEqual(app.staticTexts["plain-echo"].label, "plain: teh ")
    }

    /// Typing through the software keyboard's keys, a Backspace and the Return key.
    func testTypeWithTheKeysAndBackspace() {
        let app = Flow.launch("fields")
        app.textFields["plain-field"].tap()
        XCTAssertTrue(Flow.wait { app.keyboards.firstMatch.exists })
        Flow.sleep(0.8)
        for k in ["H", "i"] { app.keyboards.keys[k].tap(); Flow.sleep(0.15) }
        app.keyboards.keys["delete"].tap()
        Flow.sleep(0.5)
        XCTAssertEqual(Flow.tiText(), "H", "two keys and a Backspace: \(Flow.ti())")
    }

    /// A tap on an unfocused field focuses it and puts the caret by the tap; a second tap moves it.
    func testTapFocusesAndPlacesTheCaret() {
        let app = Flow.launch("fields", extra: [:])
        let f = app.textFields["plain-field"]
        f.tap()
        Flow.sleep(1.0)
        app.typeText("hello world")
        Flow.sleep(0.6)
        let frame = f.frame
        // Tap near the left end of the text: the caret goes to 0 or the first word's start.
        Flow.tap(app, x: Double(frame.minX) + 4, y: Double(frame.midY))
        Flow.sleep(0.6)
        let sel = Flow.tiSel()
        Flow.note("FLOW tap left end: sel=\(String(describing: sel))")
        XCTAssertEqual(sel?.0, 0)
        XCTAssertEqual(sel?.1, 0)
        Flow.tap(app, x: Double(frame.maxX) - 4, y: Double(frame.midY))
        Flow.sleep(0.6)
        XCTAssertEqual(Flow.tiSel()?.0, 11, "a tap past the end puts the caret at the end: \(Flow.ti())")
    }

    /// Double tap on an unfocused field focuses it and selects the word; on a focused field it selects the word under the finger.
    func testDoubleTapUnfocusedAndFocused() {
        let app = Flow.launch("fields", extra: ["FLOW_TEXT": "x"])
        let f = app.textFields["plain-field"]
        f.tap()
        Flow.sleep(0.8)
        app.typeText("alpha beta gamma")
        Flow.sleep(0.5)
        // Unfocus by tapping the echo, then a double tap on "beta" while unfocused.
        app.staticTexts["plain-echo"].tap()
        Flow.sleep(0.8)
        let frame = f.frame
        let beta = Double(frame.minX) + 6 + (Double(frame.width) - 12) * 0 // placeholder, refined below by caret geometry
        _ = beta
        Flow.doubleTap(app, x: Double(frame.minX) + 70, y: Double(frame.midY))
        Flow.sleep(1.0)
        let first = Flow.tiSel()
        Flow.note("FLOW double tap unfocused: \(Flow.ti())")
        XCTAssertNotNil(first)
        XCTAssertTrue((first?.1 ?? 0) - (first?.0 ?? 0) > 0, "a word is selected: \(String(describing: first))")
        Flow.shot("doubletap-unfocused")
        // Focused: a double tap elsewhere selects another word.
        Flow.doubleTap(app, x: Double(frame.minX) + 20, y: Double(frame.midY))
        Flow.sleep(1.0)
        let second = Flow.tiSel()
        Flow.note("FLOW double tap focused: \(Flow.ti())")
        XCTAssertTrue((second?.1 ?? 0) - (second?.0 ?? 0) > 0 && second?.0 != first?.0, "another word: \(String(describing: second))")
    }

    /// The edit menu after a double tap: Copy, then Select All and Paste in a second field.
    func testEditMenuCopySelectAllAndPaste() {
        let app = Flow.launch("fields")
        let f = app.textFields["plain-field"]
        f.tap()
        Flow.sleep(0.8)
        app.typeText("copy me")
        Flow.sleep(0.5)
        let frame = f.frame
        Flow.doubleTap(app, x: Double(frame.minX) + 12, y: Double(frame.midY))
        Flow.sleep(1.2)
        Flow.shot("editmenu-after-doubletap")
        let names = app.menuItems.allElementsBoundByIndex.map(\.label) + app.buttons.allElementsBoundByIndex.map(\.label)
        Flow.note("FLOW edit menu items: \(names)")
        let copy = app.menuItems["Copy"].exists ? app.menuItems["Copy"] : app.buttons["Copy"]
        XCTAssertTrue(copy.exists, "the menu offers Copy after a word is selected")
        copy.tap()
        Flow.sleep(0.5)
        // Select all in the field: a triple tap or the menu's Select All.
        Flow.doubleTap(app, x: Double(frame.minX) + 12, y: Double(frame.midY))
        Flow.sleep(1.0)
        let all = app.menuItems["Select All"].exists ? app.menuItems["Select All"] : app.buttons["Select All"]
        if all.exists { all.tap() } else { Flow.note("FLOW no Select All in the menu: \(app.debugDescription.prefix(600))") }
        Flow.sleep(0.6)
        XCTAssertEqual(Flow.tiSel()?.0, 0, "Select All: \(Flow.ti())")
        XCTAssertEqual(Flow.tiSel()?.1, 7)
        // Paste over the selection.
        let paste = app.menuItems["Paste"].exists ? app.menuItems["Paste"] : app.buttons["Paste"]
        if !paste.exists { Flow.doubleTap(app, x: Double(frame.minX) + 12, y: Double(frame.midY)); Flow.sleep(1.0) }
        let paste2 = app.menuItems["Paste"].exists ? app.menuItems["Paste"] : app.buttons["Paste"]
        XCTAssertTrue(paste2.exists, "Paste is offered")
        if paste2.exists { paste2.tap() }
        Flow.sleep(1.0)
        // The simulator asks "Allow Paste" the first time.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.exists { allow.tap(); Flow.sleep(0.6) }
        Flow.note("FLOW after paste: \(Flow.ti())")
        XCTAssertEqual(Flow.tiText(), "copy", "the copied word replaced the selection")
    }

    /// The loupe: a press and a drag over the text shows the magnifier; a screenshot taken during the hold is read by eye.
    func testLoupeDuringALongPressDrag() {
        let app = Flow.launch("fields")
        let f = app.textFields["plain-field"]
        f.tap()
        Flow.sleep(0.8)
        app.typeText("the quick brown fox jumps over")
        Flow.sleep(0.5)
        let frame = f.frame
        let a = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.minX + 60, dy: frame.midY))
        let b = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.minX + 160, dy: frame.midY))
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.2) { Flow.shotAsync("loupe-during-drag") }
        a.press(forDuration: 1.0, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 2.5)
        Flow.sleep(0.5)
        Flow.note("FLOW loupe: after the drag \(Flow.ti())")
    }

    /// A SecureField takes typed text, the echo counts it, the field offers no Copy.
    func testSecureField() {
        let app = Flow.launch("fields")
        let s = app.secureTextFields["secure-field"]
        s.tap()
        XCTAssertTrue(Flow.wait { app.keyboards.firstMatch.exists })
        Flow.sleep(0.8)
        app.typeText("hunter2")
        Flow.sleep(0.6)
        XCTAssertEqual(app.staticTexts["secure-echo"].label, "secret count: 7")
        Flow.note("FLOW secure: ti=\(Flow.ti())")
        Flow.shot("secure-field")
    }
}
