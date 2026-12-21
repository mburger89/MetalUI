// Shared by every probe's UI test (iOS stage 2, Task 2): launch with the log path, real taps by window point,
// software-keyboard typing, screenshots, a poll helper.
import XCTest

@MainActor enum Probe {
    static let env = ProcessInfo.processInfo.environment
    static var logPath: String { env["PROBE_LOG"] ?? "/tmp/probe.log" }
    static var shotDir: String? { env["PROBE_SHOTS"] }

    static func log(_ line: String) {
        print(line)
        let data = (line + "\n").data(using: .utf8)!
        if let h = FileHandle(forWritingAtPath: logPath) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: URL(fileURLWithPath: logPath))
        }
    }

    /// Launches the app with `PROBE_LOG` and the extra environment; waits for it to be in the foreground.
    static func launch(_ extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        var e = extra
        e["PROBE_LOG"] = logPath
        app.launchEnvironment = e
        app.launch()
        return app
    }

    /// A real touch at a point in window coordinates (points), through the touch pipeline.
    static func tap(_ app: XCUIApplication, x: Double, y: Double) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }
    static func doubleTap(_ app: XCUIApplication, x: Double, y: Double) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).doubleTap()
    }
    static func press(_ app: XCUIApplication, x: Double, y: Double, for t: TimeInterval) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).press(forDuration: t)
    }
    static func drag(_ app: XCUIApplication, from: (Double, Double), to: (Double, Double), hold: TimeInterval = 0.05) {
        let a = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from.0, dy: from.1))
        let b = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: to.0, dy: to.1))
        a.press(forDuration: hold, thenDragTo: b)
    }

    /// Types by tapping the software keyboard's keys (no hardware keyboard involved).
    static func type(_ app: XCUIApplication, _ s: String) {
        for ch in s {
            let k = String(ch)
            if ch == " " { app.keyboards.keys["space"].tap(); continue }
            if ch == "\n" { app.keyboards.buttons.matching(NSPredicate(format: "label IN {'return','Return','done','Done','go','Go','search','Search','send','Send','next','Next','join','Join','continue','Continue'}")).firstMatch.tap(); continue }
            let key = app.keyboards.keys[k]
            if key.exists { key.tap() } else { log("type: no key \(k)") }
        }
    }

    /// The window-wide screenshot, saved as <PROBE_SHOTS>/<name>.png when the script gave a directory.
    @discardableResult static func shot(_ name: String) -> XCUIScreenshot {
        let s = XCUIScreen.main.screenshot()
        if let d = shotDir {
            try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: d + "/" + name + ".png"))
        }
        return s
    }

    /// Polls `cond` every 50 ms up to `timeout`; true if it held.
    static func wait(_ timeout: TimeInterval = 2, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; Thread.sleep(forTimeInterval: 0.05) }
        return cond()
    }
    static func sleep(_ t: TimeInterval) { Thread.sleep(forTimeInterval: t) }

    static func label(_ app: XCUIApplication, _ id: String) -> String {
        let e = app.staticTexts[id]
        return e.exists ? e.label : ""
    }
}
