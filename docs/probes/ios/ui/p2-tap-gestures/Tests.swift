// Test of probe IOS-P2: double tap, triple tap, tap on a selection, long press and drag, swipe; double tap on an
// unfocused field. Each gesture starts from a prepared state (U = unfocused, F = focused; S = caret at start,
// E = caret at end) and logs the field's selection, first-responder state and the edit-menu items showing.
import XCTest

@MainActor final class P2Tests: XCTestCase {
    var g = (y: 0.0, xs: [Double]())

/// The app's latest `P2 status` line, read from the log file (no accessibility query, so no wait for the app to idle).
    func status(_ app: XCUIApplication) -> String {
        let lines = ((try? String(contentsOfFile: Probe.logPath, encoding: .utf8)) ?? "").split(separator: "\n")
        return lines.last(where: { $0.hasPrefix("P2 status ") }).map { String($0.dropFirst(10)) } ?? ""
    }
    func menu(_ app: XCUIApplication) -> String {
        let names = ["Cut", "Copy", "Paste", "Select", "Select All", "Look Up", "Share…", "Share", "Replace…", "Delete", "Learn…", "Format", "Bold", "Insert from Camera", "Scan Text", "AutoFill"]
        var seen: [String] = []
        for n in names where app.menuItems[n].exists || app.buttons[n].exists { seen.append(n) }
        return seen.isEmpty ? "-" : seen.joined(separator: ",")
    }
    func x(_ off: Int) -> Double { g.xs[off] }

    func prepare(_ app: XCUIApplication, _ id: String) {
        app.buttons[id].tap(); Probe.sleep(id.hasPrefix("f") ? 0.6 : 0.3)
        // Tap the status label's area away? No: the buttons keep the state we want.
    }

    /// One gesture from a prepared state, each in a fresh launch (a word selection leaves an edit menu or replacement bubble that
    /// covers the buttons, and rebuilt fields leave animations behind).
    func gesture(_ name: String, prep: String, env: [String: String] = [:], _ act: (XCUIApplication, Double, [Double]) -> Void) {
        let app = Probe.launch(["TEXT": "hello wonderful world"].merging(env) { $1 })
        XCTAssertTrue(Probe.wait(5) { !Probe.label(app, "geom").isEmpty })
        Probe.sleep(0.5)
        var y = 0.0
        var xs: [Double] = []
        for part in Probe.label(app, "geom").split(separator: " ") {
            if part.hasPrefix("y=") { y = Double(part.dropFirst(2))! }
            if part.hasPrefix("x=") { xs = part.dropFirst(2).split(separator: ";").map { Double($0.split(separator: ":")[1])! } }
        }
        app.buttons[prep].tap(); Probe.sleep(prep.hasPrefix("f") ? 1.4 : 0.8)
        let before = status(app)
        act(app, y, xs)
        Probe.sleep(0.9)
        Probe.log("P2 \(name) [from \(prep): \(before)] -> \(status(app)) menu=\(menu(app))")
        Probe.shot("p2-" + name.replacingOccurrences(of: " ", with: "-"))
        app.terminate()
    }

    func testGestures() {
        // Offsets: 'hello' 0..5, 'wonderful' 6..15, 'world' 16..21. x(i) is the caret x of offset i.
        gesture("double-tap unfocused in wonderful", prep: "u-end") { app, y, x in Probe.doubleTap(app, x: x[10], y: y) }
        gesture("double-tap focused in wonderful", prep: "f-end") { app, y, x in Probe.doubleTap(app, x: x[10], y: y) }
        gesture("double-tap focused in hello", prep: "f-end") { app, y, x in Probe.doubleTap(app, x: x[3], y: y) }
        gesture("double-tap focused in world", prep: "f-start") { app, y, x in Probe.doubleTap(app, x: x[18], y: y) }
        gesture("double-tap focused first letter of wonderful", prep: "f-end") { app, y, x in Probe.doubleTap(app, x: (x[6] + x[7]) / 2, y: y) }
        gesture("double-tap focused last letter of wonderful", prep: "f-end") { app, y, x in Probe.doubleTap(app, x: (x[14] + x[15]) / 2, y: y) }
        gesture("double-tap focused on the space 5-6", prep: "f-end") { app, y, x in Probe.doubleTap(app, x: (x[5] + x[6]) / 2, y: y) }
        gesture("double-tap focused past the end", prep: "f-start") { app, y, x in Probe.doubleTap(app, x: x[21] + 40, y: y) }
        gesture("double-tap unfocused past the end", prep: "u-start") { app, y, x in Probe.doubleTap(app, x: x[21] + 40, y: y) }
        gesture("triple-tap focused in wonderful", prep: "f-end") { app, y, x in
            let c = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x[10], dy: y)); c.tap(); c.tap(); c.tap() }
        gesture("triple-tap unfocused in wonderful", prep: "u-end") { app, y, x in
            let c = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x[10], dy: y)); c.tap(); c.tap(); c.tap() }
        gesture("tap inside the selection of wonderful", prep: "f-end") { app, y, x in
            Probe.doubleTap(app, x: x[10], y: y); Probe.sleep(0.8); Probe.log("P2   after the double tap: \(self.status(app)) menu=\(self.menu(app))")
            Probe.tap(app, x: x[12], y: y) }
        gesture("tap outside the selection after a double tap", prep: "f-end") { app, y, x in
            Probe.doubleTap(app, x: x[10], y: y); Probe.sleep(0.8)
            Probe.tap(app, x: x[3], y: y) }
        gesture("long-press focused at 10", prep: "f-end") { app, y, x in Probe.press(app, x: x[10], y: y, for: 1.2) }
        gesture("long-press unfocused at 10", prep: "u-end") { app, y, x in Probe.press(app, x: x[10], y: y, for: 1.2) }
        gesture("long-press at 3 then drag to 17", prep: "f-end") { app, y, x in Probe.drag(app, from: (x[3], y), to: (x[17], y), hold: 1.2) }
        gesture("swipe 3 to 17 focused", prep: "f-end") { app, y, x in Probe.drag(app, from: (x[3], y), to: (x[17], y), hold: 0.05) }
        gesture("swipe 3 to 17 unfocused", prep: "u-end") { app, y, x in Probe.drag(app, from: (x[3], y), to: (x[17], y), hold: 0.05) }
    }

    /// Triple taps need one tap(withNumberOfTaps:) call (three separate taps are three single taps to XCUITest's timing), and that call taps an
    /// element's centre, so the text is centred in its field and the centre falls on a word.
    func testTripleTap() {
        for (name, prep) in [("triple-tap focused at the centre", "f-end"), ("triple-tap unfocused at the centre", "u-end")] {
            gesture(name, prep: prep, env: ["ALIGN": "center"]) { app, y, x in
                app.textFields.firstMatch.tap(withNumberOfTaps: 3, numberOfTouches: 1) }
        }
        gesture("double-tap focused at the centre", prep: "f-end", env: ["ALIGN": "center"]) { app, y, x in
            app.textFields.firstMatch.tap(withNumberOfTaps: 2, numberOfTouches: 1) }
    }

    /// Long press at a boundary and four points either side of it (the loupe's caret), focused.
    func testLongPressOffsets() {
        for d in [-6.0, -3.0, 0.0, 3.0, 6.0] {
            gesture("long-press focused at b10 \(d >= 0 ? "+" : "")\(Int(d))", prep: "f-end") { app, y, x in Probe.press(app, x: x[10] + d, y: y, for: 1.2) }
        }
    }
}
