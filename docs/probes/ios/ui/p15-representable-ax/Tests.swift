// Test of probe P15: XCUITest's accessibility tree around a representable (iOS stage 5, Task L0). Arms UA1..UA3.
import XCTest

@MainActor final class P15Tests: XCTestCase {
    func dump(_ app: XCUIApplication, _ c: String) {
        Probe.log("P15 ===== case \(c)")
        let all = app.descendants(matching: .any).allElementsBoundByIndex
        var n = 0
        for e in all where e.exists {
            let t = e.elementType.rawValue
            // only the app's own tree: skip keyboard and status items
            if e.frame.height <= 0 { continue }
            Probe.log("P15 el type=\(t) id=\"\(e.identifier)\" label=\"\(e.label)\" frame=\(Int(e.frame.minX)),\(Int(e.frame.minY)),\(Int(e.frame.width)),\(Int(e.frame.height))")
            n += 1; if n > 40 { break }
        }
        for line in app.debugDescription.split(separator: "\n") where line.contains("Button") || line.contains("StaticText") || line.contains("Other, ") { Probe.log("P15 dbg \(line.trimmingCharacters(in: .whitespaces))") }
    }
    func run(_ c: String, _ extra: (XCUIApplication) -> Void = { _ in }) {
        let app = Probe.launch(["CASE": c]); _ = Probe.wait(8) { app.staticTexts["Before"].exists }; Probe.sleep(0.8)
        dump(app, c); extra(app); app.terminate()
    }
    func testUA1() { run("ua1") { app in
        Probe.log("P15 buttons[RepButton] exists=\(app.buttons["RepButton"].exists)")
        app.buttons["RepButton"].tap(); Probe.sleep(0.6) } }
    func testUA2a() { run("ua2a") { app in Probe.log("P15 buttons[Custom label] exists=\(app.buttons["Custom label"].exists) buttons[RepButton] exists=\(app.buttons["RepButton"].exists)") } }
    func testUA2b() { run("ua2b") { app in Probe.log("P15 buttons[RepButton] exists=\(app.buttons["RepButton"].exists) buttonCount=\(app.buttons.count)") } }
    func testUA2c() { run("ua2c") { app in Probe.log("P15 any[repId] exists=\(app.descendants(matching: .any)["repId"].exists) buttons[RepButton] exists=\(app.buttons["RepButton"].exists)") } }
    func testUA3() { run("ua3") { app in
        Probe.log("P15 buttons Sub1 exists=\(app.buttons["Sub1"].exists) Sub2 exists=\(app.buttons["Sub2"].exists)")
        app.buttons["Sub2"].tap(); Probe.sleep(0.6) } }
}
