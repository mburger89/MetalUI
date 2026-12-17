// Test of probe IOS-P6: per CASE, launch, wait for the "before" frames, tap the field (keyboard up), wait, hide the keyboard
// by the app's own request (a tap on the status-bar-free top margin does nothing, so the test types Return on the keyboard,
// which a single-line field ends nothing: dismissal is `app.keyboards` swipe down on the keyboard's top, i.e. the iPhone's
// "hide" is not available; the test relaunches instead and reads only before/up).
import XCTest

@MainActor final class P6Tests: XCTestCase {
    func run(_ mode: String) {
        let app = Probe.launch(["CASE": mode])
        XCTAssertTrue(Probe.wait(5) { app.descendants(matching: .any)["field"].exists })
        Probe.sleep(1.5)
        app.descendants(matching: .any)["field"].firstMatch.tap()
        XCTAssertTrue(Probe.wait(5) { app.keyboards.count > 0 })
        Probe.sleep(2.0)
        Probe.shot("p6-\(mode)-up")
        app.terminate()
    }
    func testPlain() { run("plain") }
    func testContainer() { run("container") }
    func testKeyboard() { run("keyboard") }
    func testAll() { run("all") }
    func testContainerBottom() { run("containerBottom") }
    func testBgKeyboard() { run("bgKeyboard") }
    func testBgAll() { run("bgAll") }
    func testBar() { run("bar") }
}
