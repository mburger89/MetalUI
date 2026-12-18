// Test of probe IOS-P1: one real tap on every character of a text (three points across each character) and in the
// gaps around it, on an unfocused and on a focused field, from two starting carets, logging where the caret lands.
import XCTest

@MainActor final class P1Tests: XCTestCase {
    struct Geom { var y = 0.0; var field = [Double](); var xs: [(Int, Double)] = [] }

    func parse(_ s: String) -> Geom {
        var g = Geom()
        for part in s.split(separator: " ") {
            if part.hasPrefix("y=") { g.y = Double(part.dropFirst(2)) ?? 0 }
            if part.hasPrefix("field=") { g.field = part.dropFirst(6).split(separator: ",").compactMap { Double($0) } }
            if part.hasPrefix("x=") {
                g.xs = part.dropFirst(2).split(separator: ";").compactMap {
                    let kv = $0.split(separator: ":"); return kv.count == 2 ? (Int(kv[0])!, Double(kv[1])!) : nil }
            }
        }
        return g
    }

    /// The app's latest `P1 status` line, read from the log file: no accessibility query, so no wait for the app to idle.
    func status(_ app: XCUIApplication) -> String {
        let lines = ((try? String(contentsOfFile: Probe.logPath, encoding: .utf8)) ?? "").split(separator: "\n")
        return lines.last(where: { $0.hasPrefix("P1 status ") }).map { String($0.dropFirst(10)) } ?? ""
    }

    /// One trial: put the field in `focus` state with the caret at the end farther from x, tap at x, return the status.
    func trial(_ app: XCUIApplication, g: Geom, x: Double, focus: Bool, reset: Int? = nil) -> String {
        if reset != nil {
            app.buttons[focus ? "f-reset" : "u-reset"].tap()
            Probe.sleep(focus ? 1.3 : 0.7)
            Probe.tap(app, x: x, y: g.y)
            Probe.sleep(0.5)
            return status(app).replacingOccurrences(of: " fr=1", with: "").replacingOccurrences(of: " fr=0", with: " .") + " from-\(reset!)"
        }
        let far = x < (g.xs.first!.1 + g.xs.last!.1) / 2 ? "end" : "start"
        app.buttons["\(focus ? "f" : "u")-\(far)"].tap()
        Probe.sleep(focus ? 1.3 : 0.7)
        Probe.tap(app, x: x, y: g.y)
        Probe.sleep(0.5)
        return status(app).replacingOccurrences(of: " fr=1", with: "").replacingOccurrences(of: " fr=0", with: " .") + " from-\(far)"
    }

    func runText(_ text: String, style: String = "rounded", spell: String = "off", reset: Int? = nil, fractions: [Double] = [0.2, 0.5, 0.8], states: [Bool] = [false, true], boundaries: Bool = false, custom: ((Geom) -> [(String, Double)])? = nil) {
        var app = Probe.launch(["TEXT": text, "STYLE": style, "SPELL": spell, "RESET": reset.map(String.init) ?? ""])
        XCTAssertTrue(Probe.wait(5) { !Probe.label(app, "geom").isEmpty })
        Probe.sleep(0.3)
        let g = parse(Probe.label(app, "geom"))
        Probe.log("P1 text=\(text.debugDescription) style=\(style) spell=\(spell) field=\(g.field) y=\(g.y)")
        // Tap points: (label, x).
        var pts: [(String, Double)] = []
        if let custom { pts = custom(g) } else {
        pts.append(("left-edge", g.field[0] + 3))
        if let first = g.xs.first { pts.append(("before-first-6", first.1 - 6)) }
        for k in 0..<max(0, g.xs.count - 1) {
            let a = g.xs[k], b = g.xs[k + 1]
            for f in fractions {
                pts.append(("c\(a.0)-\(b.0)@\(Int(f * 100))", a.1 + (b.1 - a.1) * f))
            }
            if boundaries { pts.append(("b\(a.0)", a.1)) }
        }
        if let last = g.xs.last {
            pts.append(("past-end+6", last.1 + 6)); pts.append(("past-end+40", last.1 + 40))
            pts.append(("right-edge", g.field[0] + g.field[2] - 3))
        }
        }
        app.buttons["f-start"].tap(); Probe.sleep(1.2); Probe.shot("p1-keyboard")
        var done = 0
        for (label, x) in pts {
            // Each rebuilt field leaves animations behind in the app; after about 30 XCUITest stops finding it idle and waits 60 s
            // per tap, so the app is relaunched every 20 taps.
            if done > 0 && done % 20 == 0 {
                app.terminate()
                app = Probe.launch(["TEXT": text, "STYLE": style, "SPELL": spell, "RESET": reset.map(String.init) ?? ""])
                XCTAssertTrue(Probe.wait(5) { !Probe.label(app, "geom").isEmpty })
                Probe.sleep(0.5)
            }
            done += 1
            var res: [String] = []
            for focus in states {
                res.append("\(focus ? "focused" : "unfocused")[\(trial(app, g: g, x: x, focus: focus, reset: reset))]")
            }
            if let m = res.joined().range(of: #"sel=(\d+),(\d+)"#, options: .regularExpression) {
                let p = res.joined()[m].dropFirst(4).split(separator: ",")
                if p[0] != p[1] { Probe.shot("p1-range-\(label)") }
            }
            Probe.log("P1 tap \(label) x=\(String(format: "%.2f", x)) \(res.joined(separator: "  "))")
        }
        app.terminate()
    }

    func testA_HelloWonderfulWorld() { runText("hello wonderful world", spell: "on") }
    func testA2_HelloWonderfulWorldNoSpell() { runText("hello wonderful world", states: [false]) }
    // The remaining texts: unfocused only, a tap on every boundary and a quarter and three quarters across each gap.
    func testB_WordLengths() { runText("a ab abc abcd abcdefghijklmnopq", reset: 1, fractions: [0.25, 0.75], states: [false], boundaries: true) }
    func testC_Punctuation() { runText("foo.bar it's a-b 3.14 x@y.z", fractions: [0.25, 0.75], states: [false], boundaries: true) }
    func testD_Spaces() { runText(" x  y   z ", fractions: [0.25, 0.75], states: [false], boundaries: true) }
    // The threshold inside a word: taps d points to the right of the caret x of the word's third boundary (word start + 2).
    func testF_Threshold() {
        runText("hello wonderful world abc foo", fractions: [], states: [false], custom: { g in
            var out: [(String, Double)] = []
            for (name, start) in [("hello", 0), ("wonderful", 6), ("world", 16), ("abc", 22), ("foo", 26)] {
                for d in [0.0, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0] { out.append(("\(name)+2@\(d)", g.xs[start + 2].1 + d)) }
            }
            return out
        })
    }
    // Long words that the spell checker knows (the unknown 17-letter word of test B opens a replacement bubble).
    func testH_LongWords() { runText("internationalization responsibilities", reset: 1, fractions: [0.5], states: [false], boundaries: true) }
    func testE_NonASCII() { runText("héllo 日本語 😀ab", fractions: [0.25, 0.75], states: [false], boundaries: true) }
}

extension P1Tests {
    /// With the spell checker on, a tap on a flagged word selects it and opens the replacement bubble; the bubble covers the
    /// buttons, so every tap here is a fresh launch.
    func testG_Misspelled() {
        for (name, frac) in [("wonderfull", 0.5), ("wrold", 0.5), ("hello", 0.5)] {
            let text = "hello wonderfull wrold"
            for focused in [false, true] {
                let app = Probe.launch(["TEXT": text, "SPELL": "on"])
                XCTAssertTrue(Probe.wait(5) { !Probe.label(app, "geom").isEmpty })
                Probe.sleep(0.5)
                let g = parse(Probe.label(app, "geom"))
                let start = name == "hello" ? 0 : (name == "wonderfull" ? 6 : 17)
                let len = name == "hello" ? 5 : (name == "wonderfull" ? 10 : 5)
                let x = g.xs[start + Int(Double(len) * frac)].1
                if focused { app.buttons["f-start"].tap(); Probe.sleep(1.2) } else { app.buttons["u-start"].tap(); Probe.sleep(0.6) }
                Probe.tap(app, x: x, y: g.y); Probe.sleep(1.0)
                Probe.log("P1 misspelled word=\(name) tapx=\(String(format: "%.2f", x)) \(focused ? "focused" : "unfocused") -> \(status(app))")
                Probe.shot("p1-misspelled-\(name)-\(focused ? "f" : "u")")
                app.terminate()
            }
        }
    }
}
