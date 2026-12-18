// P1 (tap to caret) and P6 (keyboard safe area) against MetalUI, to compare with the SwiftUI probes' recorded output.
import XCTest

@MainActor final class ProbeFlows: XCTestCase {
    func p6(_ mode: String) {
        let app = Flow.launch("p6", extra: ["CASE": mode])
        Flow.sleep(1.5)
        app.textFields["field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(2.0)
        app.terminate()
        for l in Flow.appLines().filter({ $0.hasPrefix("P6 ") }) { Flow.note(l) }
    }
    func testP6Plain() { p6("plain") }
    func testP6Container() { p6("container") }
    func testP6Keyboard() { p6("keyboard") }
    func testP6All() { p6("all") }
    func testP6ContainerBottom() { p6("containerBottom") }

    /// P1: taps across "wonderful" (offsets 6..15) in "hello wonderful world" on a focused and an unfocused field.
    func testP1TapAcrossAWord() {
        let text = "hello wonderful world"
        for focused in [false, true] {
            let app = Flow.launch("p1", extra: ["TEXT": text])
            Flow.sleep(1.2)
            let f = app.textFields["field"].frame
            if focused { app.textFields["field"].tap(); Flow.sleep(1.5) }
            var results: [String] = []
            for dx in stride(from: 52.0, through: 140.0, by: 8.0) {
                if !focused { Flow.launchFresh(app) }
                Flow.tap(app, x: Double(f.minX) + dx, y: Double(f.midY))
                Flow.sleep(0.6)
                results.append("\(Int(dx)):\(Flow.tiSel().map { "\($0.0)" } ?? "-")")
            }
            Flow.note("P1 \(focused ? "focused" : "unfocused") field.minX=\(f.minX): \(results.joined(separator: " "))")
            app.terminate()
        }
    }
}

extension Flow {
    /// Resigns the field so the next tap is on an unfocused field: a tap on the Focus button's row above.
    static func launchFresh(_ app: XCUIApplication) {
        if app.keyboards.firstMatch.exists { app.buttons["focus"].tap(); Flow.sleep(0.8) }
    }
}
