// Test of probe IOS-P10: launches the app and waits for it to finish walking its fields.
import XCTest

@MainActor final class P10Tests: XCTestCase {
    func testTraits() {
        let app = Probe.launch()
        let done = Probe.wait(120) {
            ((try? String(contentsOfFile: Probe.logPath, encoding: .utf8)) ?? "").contains("P10 done")
        }
        XCTAssertTrue(done)
        Probe.shot("p10-end")
        app.terminate()
    }
}
