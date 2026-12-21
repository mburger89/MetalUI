// Test of probe IOS-P12: what XCUITest sees of the vended UITextInput view, for each of the two ways.
import XCTest

@MainActor final class P12Tests: XCTestCase {
    private func run(_ mode: String) throws {
        let app = Probe.launch(["PROBE_MODE": mode])
        Probe.sleep(1.5)
        let name = app.descendants(matching: .any).matching(identifier: "name").firstMatch
        Probe.log("P12 \(mode) exists=\(name.exists) type=\(name.exists ? "\(name.elementType.rawValue)" : "-") textFields=\(app.textFields.count) textViews=\(app.textViews.count) secure=\(app.secureTextFields.count)")
        if name.exists {
            Probe.log("P12 \(mode) label=\(name.label) value=\((name.value as? String) ?? "nil") hasKeyboardFocus=\(name.value(forKey: "hasKeyboardFocus") ?? "?") hasFocus=\(name.hasFocus)")
        }
        Probe.log("P12 \(mode) keyboard=\(app.keyboards.count)")
        let tree = app.debugDescription.split(separator: "\n").filter { $0.contains("Name") || $0.contains("Before") || $0.contains("After") || $0.contains("TextField") }
        for line in tree { Probe.log("P12 \(mode) tree: \(line.trimmingCharacters(in: .whitespaces))") }
        if name.exists {
            name.typeText("abc")
            Probe.sleep(1)
            Probe.log("P12 \(mode) typed ok value=\((name.value as? String) ?? "nil")")
        } else {
            app.typeText("abc")
            Probe.sleep(1)
            Probe.log("P12 \(mode) typed through app")
        }
        do {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .elementDetection])
            Probe.log("P12 \(mode) audit: no issues")
        } catch {
            Probe.log("P12 \(mode) audit: \(error)")
        }
        Probe.shot("p12-\(mode)")
        app.terminate()
    }
    func testModeA() throws { try run("a") }
    func testModeB() throws { try run("b") }
}
