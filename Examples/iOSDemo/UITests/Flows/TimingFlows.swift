// Flow 3 of Task 13: FrameTiming while the keyboard rises. The app logs every frame's sample (`METALUI_FLOW_TIMING=1`); the test
// reads the lines between the tap and the end of the rise.
import XCTest

@MainActor final class TimingFlows: XCTestCase {
    func run(_ demo: String, field: String, name: String) {
        let app = Flow.launch(demo, extra: ["METALUI_FLOW_TIMING": "1"])
        Flow.sleep(2.5)
        let before = Flow.appLines().count
        app.textFields[field].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(3.0)
        let lines = Flow.appLines().dropFirst(before).filter { $0.hasPrefix("FT ") }
        let totals = lines.compactMap { l -> Double? in
            guard let r = l.range(of: #"total=([\d.]+)"#, options: .regularExpression) else { return nil }
            return Double(l[r].dropFirst(6))
        }
        let skips = lines.filter { !$0.hasSuffix("skips=0") }.count
        let sorted = totals.sorted()
        Flow.note("TIMING \(name): frames=\(lines.count) worst=\(sorted.last ?? 0) median=\(sorted.isEmpty ? 0 : sorted[sorted.count / 2]) skippedFrames=\(skips)")
        for l in lines { Flow.note("TIMING \(name) \(l)") }
        app.terminate()
    }
    /// The second focus (the keyboard is already up): another block's tap moves the focus and the first hitch must not repeat.
    func testFocusMovesWithTheKeyboardUp() {
        let app = Flow.launch("blocks", extra: ["METALUI_FLOW_TIMING": "1"])
        Flow.sleep(2.0)
        app.textFields["block-2"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(2.5)
        let before = Flow.appLines().count
        app.textFields["block-4"].tap()
        Flow.sleep(1.5)
        let lines = Flow.appLines().dropFirst(before).filter { $0.hasPrefix("FT ") }
        let totals = lines.compactMap { l -> Double? in
            guard let r = l.range(of: #"total=([\d.]+)"#, options: .regularExpression) else { return nil }
            return Double(l[r].dropFirst(6))
        }
        Flow.note("TIMING refocus: frames=\(lines.count) worst=\(totals.max() ?? 0)")
        for l in lines.prefix(6) { Flow.note("TIMING refocus \(l)") }
        app.terminate()
    }
    func testKeyboardRisesOverBlocks() { run("blocks", field: "block-2", name: "blocks") }
    func testKeyboardRisesOverBottomField() { run("bottom", field: "bottom-field", name: "bottom") }
}
