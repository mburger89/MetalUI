// Shared by the flows (iOS stage 2, Task 13): launch iOSDemo with a demo, real touches by window point, the app's log.
import XCTest

@MainActor enum Flow {
    static let env = ProcessInfo.processInfo.environment
    static var logPath: String { env["FLOW_LOG"] ?? "/tmp/flow.log" }
    static var shotDir: String? { env["FLOW_SHOTS"] }

    /// A line in the log the script prints (and stdout).
    static func note(_ line: String) {
        print(line)
        let data = Data((line + "\n").utf8)
        if let h = FileHandle(forWritingAtPath: logPath) { h.seekToEndOfFile(); h.write(data); try? h.close() }
    }

    /// Launches iOSDemo with `METALUI_DEMO=<demo>` and `PROBE_LOG` (the app writes its text-input state there).
    static func launch(_ demo: String, extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.example.iOSDemo")
        var e = extra
        e["METALUI_DEMO"] = demo
        e["PROBE_LOG"] = appLogPath
        app.launchEnvironment = e
        try? FileManager.default.removeItem(atPath: appLogPath)
        app.launch()
        sleep(1.0)
        return app
    }
    /// The app's own log, in a path both processes can reach (the simulator shares the host's /tmp).
    static var appLogPath: String { logPath + ".app" }

    static func appLines() -> [String] { ((try? String(contentsOfFile: appLogPath, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    /// The app's latest `TI ...` line.
    static func ti() -> String { appLines().last(where: { $0.hasPrefix("TI ") }) ?? "TI none" }
    static func tiText() -> String? {
        guard let r = ti().range(of: #"text="((?:[^"\\]|\\.)*)""#, options: .regularExpression) else { return nil }
        return String(ti()[r].dropFirst(6).dropLast(1))
    }
    static func tiSel() -> (Int, Int)? {
        guard let r = ti().range(of: #"sel=(\d+),(\d+)"#, options: .regularExpression) else { return nil }
        let p = ti()[r].dropFirst(4).split(separator: ",").compactMap { Int($0) }
        return p.count == 2 ? (p[0], p[1]) : nil
    }

    static func tap(_ app: XCUIApplication, x: Double, y: Double) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }
    static func doubleTap(_ app: XCUIApplication, x: Double, y: Double) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).doubleTap()
    }
    static func drag(_ app: XCUIApplication, from: (Double, Double), to: (Double, Double), hold: TimeInterval = 0.05) {
        let a = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from.0, dy: from.1))
        let b = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: to.0, dy: to.1))
        a.press(forDuration: hold, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.3)
    }
    @discardableResult static func shot(_ name: String) -> XCUIScreenshot {
        let s = XCUIScreen.main.screenshot()
        if let d = shotDir {
            try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: d + "/" + name + ".png"))
        }
        return s
    }
    static func wait(_ timeout: TimeInterval = 3, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; Thread.sleep(forTimeInterval: 0.05) }
        return cond()
    }
    static func sleep(_ t: TimeInterval) { Thread.sleep(forTimeInterval: t) }
}

extension Flow {
    /// A screenshot from a background thread (taken while a blocking gesture holds the main thread).
    nonisolated static func shotAsync(_ name: String) {
        DispatchQueue.main.async { MainActor.assumeIsolated { _ = Flow.shot(name) } }
    }
}
