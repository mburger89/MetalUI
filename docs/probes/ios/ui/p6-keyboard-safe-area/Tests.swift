// Test of probe P6: per CASE, launch, wait for the "before" frames, tap the field (keyboard up), wait 2 s, take a
// screenshot and terminate. The keyboard-down moment is not measured (no way to hide it without a field Return).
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
