// Flow group 5 (iOS stage 5, task L8): real touches and keys over the native views page (`METALUI_DEMO=native`): a `WKWebView`, a
// `UITextField`, a `UISwitch`, a `UISlider` and an inner `UIScrollView` hosted by `UIViewRepresentable` inside a MetalUI `ScrollView`.
import XCTest

@MainActor final class NativeViewFlows: XCTestCase {
    func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func firstRowY(_ app: XCUIApplication) -> Double { Double(el(app, "nv-first-row").frame.minY) }
    func logLines(_ prefix: String) -> [String] { Flow.appLines().filter { $0.hasPrefix(prefix) } }
    func centre(_ e: XCUIElement) -> (Double, Double) { (Double(e.frame.midX), Double(e.frame.midY)) }

    /// These flows found a crash on any touch on a hosted view (`UR-F`): the container's recognizers were made before
    /// `UIApplicationMain` and never joined the window's gesture environment, so UIKit threw as soon as one stayed possible.
    func launch() -> XCUIApplication {
        let app = Flow.launch("native")
        XCTAssertTrue(Flow.wait(10) { app.textFields["hosted-field"].exists }, "the page is up")
        Flow.sleep(1.5)
        return app
    }

    func testTapIntoTheHostedFieldAndType() {
        let app = launch()
        app.textFields["hosted-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        app.typeText("hi")
        Flow.sleep(0.8)
        Flow.shot("hosted-field-typed")
        XCTAssertEqual(Flow.tiText(), "hi", "typeText reached the UITextField: \(Flow.ti())")
        XCTAssertTrue(Flow.wait(3) { app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'field: hi'")).firstMatch.exists },
                      "the binding carried the text to MetalUI's echo")
    }

    func testHostedFieldToMetalUIFieldKeepsTheKeyboard() {
        let app = launch()
        // The page does not scroll to keep a field above the keyboard, and the MetalUI field sits at y 681 on an iPhone while a
        // shown keyboard starts at about 517 (measured with screenshots): a tap at the field landed on the keyboard, on its "V" key
        // or on the QuickType word "The" (the hosted field read "Vm" and "The m"). So the page is scrolled to put both fields
        // above the keyboard first, and the tap waits until the keyboard has stopped rising.
        let echo = el(app, "nv-echo")
        Flow.drag(app, from: (Double(echo.frame.midX), Double(echo.frame.midY)), to: (Double(echo.frame.midX), Double(echo.frame.midY) - 320))
        Flow.sleep(1.0)
        app.textFields["hosted-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        Flow.sleep(1.5)
        let mui = el(app, "nv-metalui-field")
        Flow.tap(app, x: Double(mui.frame.midX), y: Double(mui.frame.midY))
        var vanished = false
        let end = Date().addingTimeInterval(1.5)
        while Date() < end { if !app.keyboards.firstMatch.exists { vanished = true }; Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertFalse(vanished, "the keyboard stays while focus moves between a UITextField and a MetalUI field")
        app.typeText("m")
        Flow.sleep(0.6)
        XCTAssertEqual(Flow.tiText(), "m", "the MetalUI field took the key: \(Flow.ti())")
    }

    func testDragOnTheWebViewScrollsThePage() {
        let app = launch()
        let web = app.webViews.firstMatch
        let rowBefore = firstRowY(app)
        let w = web.frame
        let offsetsBefore = logLines("NV web offset=").count
        Flow.drag(app, from: (Double(w.midX), Double(w.maxY) - 40), to: (Double(w.midX), Double(w.minY) + 60))
        Flow.sleep(1.0)
        let rowAfter = firstRowY(app)
        let moved = logLines("NV web offset=").dropFirst(offsetsBefore).compactMap { Int($0.dropFirst(14)) }
        Flow.note("FLOW web drag: first row \(rowBefore) -> \(rowAfter), the web view's offsets after the drag began \(moved)")
        Flow.shot("web-drag")
        XCTAssertLessThan(rowAfter, rowBefore - 50, "the page's first row moved up")
        XCTAssertTrue(moved.allSatisfy { $0 <= 0 }, "the web view's own content did not scroll (it has nothing to scroll): \(moved)")
    }

    /// The inverse of the web drag above (`UT3`): a hosted scroll view keeps a drag it can still scroll. The second web view's page is
    /// taller than its view, so a drag up on it scrolls its content and the page stays where it is.
    func testDragOnAWebViewWithRoomScrollsItsContentAndNotThePage() {
        let app = launch()
        let echo = el(app, "nv-echo")
        // Bring the second web view up: a drag that starts on MetalUI's own text scrolls the page.
        let e = echo.frame
        Flow.drag(app, from: (Double(e.midX), Double(e.midY)), to: (Double(e.midX), Double(e.midY) - 330))
        Flow.sleep(1.0)
        let web = app.webViews.element(boundBy: 1)
        XCTAssertTrue(Flow.wait(5) { web.exists && web.frame.maxY < app.windows.firstMatch.frame.maxY - 20 }, "the tall web view is on screen: \(web.frame)")
        let lastBefore = Double(el(app, "nv-last-row").frame.minY)
        let w = web.frame
        Flow.drag(app, from: (Double(w.midX), Double(w.maxY) - 20), to: (Double(w.midX), Double(w.minY) + 30))
        Flow.sleep(1.0)
        let lastAfter = Double(el(app, "nv-last-row").frame.minY)
        let offsets = logLines("NV tall offset=").compactMap { Int($0.dropFirst(15)) }
        Flow.note("FLOW tall web drag: the web view's offsets \(offsets.suffix(3)), last row \(lastBefore) -> \(lastAfter)")
        Flow.shot("web-tall-drag")
        XCTAssertGreaterThan(offsets.last ?? 0, 40, "the web view's own content scrolled")
        XCTAssertEqual(lastAfter, lastBefore, accuracy: 1, "the page stayed put")
    }

    func testTapOnTheSwitchTogglesIt() {
        let app = launch()
        let sw = app.switches["hosted-switch"]
        XCTAssertEqual(sw.value as? String, "0")
        let (x, y) = centre(sw)
        Flow.tap(app, x: x, y: y)
        XCTAssertTrue(Flow.wait(3) { sw.value as? String == "1" }, "a tap toggled the switch (value \(sw.value ?? "?"))")
        XCTAssertTrue(Flow.wait(3) { app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'switch: on'")).firstMatch.exists }, "the binding reached MetalUI")
    }

    func testHorizontalDragOnTheSwitchMovesItAndNotThePage() {
        let app = launch()
        let sw = app.switches["hosted-switch"]
        let rowBefore = firstRowY(app)
        let f = sw.frame
        Flow.drag(app, from: (Double(f.minX) + 10, Double(f.midY)), to: (Double(f.maxX) + 20, Double(f.midY) - 6))
        Flow.sleep(1.0)
        Flow.note("FLOW switch horizontal drag: first row \(rowBefore) -> \(firstRowY(app)), switch value \(sw.value ?? "?")")
        XCTAssertEqual(sw.value as? String, "1", "the thumb followed the finger")
        XCTAssertEqual(firstRowY(app), rowBefore, accuracy: 1, "the page stayed put")
    }

    /// The control for the drags on hosted views: a drag that starts on MetalUI's own text scrolls the page, whatever the device.
    func testDragOnMetalUITextScrollsThePage() {
        let app = launch()
        let rowBefore = firstRowY(app)
        let e = el(app, "nv-echo").frame
        Flow.drag(app, from: (Double(e.midX), Double(e.midY)), to: (Double(e.midX), Double(e.midY) - 250))
        Flow.sleep(1.0)
        Flow.shot("control-drag")
        Flow.note("FLOW control drag: first row \(rowBefore) -> \(firstRowY(app)), echo \(e)")
        XCTAssertLessThan(firstRowY(app), rowBefore - 50, "the page scrolled")
    }

    func testTapOnTheWebButtonReachesThePage() {
        let app = launch()
        let button = app.webViews.buttons["Press me"]
        XCTAssertTrue(Flow.wait(5) { button.exists })
        button.tap()
        XCTAssertTrue(Flow.wait(4) { app.webViews.staticTexts["Pressed"].exists }, "the page's script ran (title and heading are \"Pressed\")")
    }

    func testPopoverOverTheWebView() {
        let app = launch()
        let press = app.webViews.buttons["Press me"]
        XCTAssertTrue(Flow.wait(5) { press.exists })
        let trigger = el(app, "nv-popover")
        Flow.tap(app, x: Double(trigger.frame.midX), y: Double(trigger.frame.midY))
        let inner = el(app, "nv-popover-button")
        XCTAssertTrue(Flow.wait(4) { inner.exists }, "the popover opened")
        Flow.sleep(0.8)
        Flow.shot("popover-over-web")
        let f = inner.frame
        Flow.note("FLOW popover: button \(f) web button \(press.frame) overlap=\(f.intersects(press.frame))")
        Flow.tap(app, x: Double(f.midX), y: Double(f.midY))
        Flow.sleep(1.0)
        XCTAssertFalse(inner.exists, "the popover's button was hit and closed it")
        XCTAssertFalse(app.webViews.staticTexts["Pressed"].exists, "the page's button, under the popover, was not pressed")
    }

    func testRotateWithAHostedView() {
        let app = launch()
        defer { XCUIDevice.shared.orientation = .portrait; Flow.sleep(1.0) }
        XCUIDevice.shared.orientation = .landscapeLeft
        Flow.sleep(3.0)
        Flow.shot("native-landscape")
        let web = app.webViews.firstMatch
        Flow.note("FLOW rotate: web \(web.frame) window \(app.windows.firstMatch.frame)")
        let win = app.windows.firstMatch.frame
        // The page's 16-point padding plus the safe area (an iPhone's notch side in landscape): the view sits symmetric in the window.
        XCTAssertGreaterThanOrEqual(Double(web.frame.minX), 16 - 2, "leading edge after rotation")
        XCTAssertEqual(Double(web.frame.minX), Double(win.width - web.frame.maxX), accuracy: 3, "the web view is centred in the page")
        XCTAssertEqual(Double(web.frame.width), Double(win.width) - 2 * Double(web.frame.minX), accuracy: 3, "the web view spans the padded page width")
        XCTAssertEqual(Double(web.frame.height), 260, accuracy: 2)
        XCUIDevice.shared.orientation = .portrait
        Flow.sleep(2.5)
        XCTAssertEqual(Double(app.webViews.firstMatch.frame.width), Double(app.windows.firstMatch.frame.width) - 32, accuracy: 3, "and back")
    }

    func testVoiceOverFindsTheHostedViews() throws {
        throw XCTSkip("VoiceOver is driven by docs/probes/ios/voiceover (a host-side harness); XCUITest cannot run it. The tree is covered by the iOSBackendTests accessibility tests and human check IOSNV.")
    }

    func testDragOnTheSliderThumbMovesTheSliderAndNotThePage() {
        let app = launch()
        let slider = app.sliders["hosted-slider"]
        let rowBefore = firstRowY(app)
        let f = slider.frame
        Flow.drag(app, from: (Double(f.minX) + Double(f.width) * 0.5, Double(f.midY)), to: (Double(f.minX) + Double(f.width) * 0.92, Double(f.midY) - 30))
        Flow.sleep(0.8)
        let values = logLines("NV slider=").compactMap { Double($0.dropFirst(10)) }
        Flow.note("FLOW slider: values \(values.suffix(3)) first row \(rowBefore) -> \(firstRowY(app))")
        XCTAssertGreaterThan(values.last ?? 0, 0.8, "the thumb followed the finger")
        XCTAssertEqual(firstRowY(app), rowBefore, accuracy: 1, "the page stayed put")
    }

    func testVerticalDragFromTheSwitchScrollsThePage() {
        let app = launch()
        let sw = app.switches["hosted-switch"]
        let rowBefore = firstRowY(app)
        let (x, y) = centre(sw)
        Flow.drag(app, from: (x, y), to: (x, y - 250))
        Flow.sleep(1.0)
        let rowAfter = firstRowY(app)
        Flow.note("FLOW switch drag: first row \(rowBefore) -> \(rowAfter), switch value \(sw.value ?? "?")")
        XCTAssertLessThan(rowAfter, rowBefore - 50, "the page scrolled")
        XCTAssertEqual(sw.value as? String, "0", "the switch did not toggle")
    }

    func testDragOnAnInnerScrollViewAtItsEndScrollsThePage() {
        let app = launch()
        let inner = app.scrollViews["hosted-inner"].exists ? app.scrollViews["hosted-inner"] : el(app, "hosted-inner")
        let f = inner.frame
        Flow.drag(app, from: (Double(f.midX), Double(f.maxY) - 10), to: (Double(f.midX), Double(f.minY) + 10))
        Flow.sleep(0.8)
        let offsets = logLines("NV inner offset=").compactMap { Int($0.dropFirst(16)) }
        Flow.note("FLOW inner scroll: offsets \(offsets.suffix(3))")
        XCTAssertEqual(offsets.last, 60, "the inner view scrolled to its end")
        let rowBefore = firstRowY(app)
        let g = inner.frame
        Flow.drag(app, from: (Double(g.midX), Double(g.maxY) - 10), to: (Double(g.midX), Double(g.minY) - 150))
        Flow.sleep(1.0)
        let rowAfter = firstRowY(app)
        Flow.note("FLOW inner scroll at its end: first row \(rowBefore) -> \(rowAfter)")
        XCTAssertLessThan(rowAfter, rowBefore - 30, "a drag at the inner view's end scrolls the page")
    }

    func testCommandKFiresTheShortcutWhileTheHostedFieldIsFocused() {
        let app = launch()
        app.textFields["hosted-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        app.typeKey("k", modifierFlags: .command)
        Flow.sleep(1.0)
        Flow.note("FLOW shortcut: \(logLines("NV shortcut="))")
        XCTAssertEqual(logLines("NV shortcut=").last, "NV shortcut=1", "the MetalUI Button's shortcut ran")
        XCTAssertEqual(Flow.tiText(), "", "the field took no character")
    }

    func testCommandASelectsTheFieldTextAndFiresNoButton() {
        let app = launch()
        app.textFields["hosted-field"].tap()
        XCTAssertTrue(Flow.wait(5) { app.keyboards.firstMatch.exists })
        app.typeText("abc")
        Flow.sleep(0.5)
        app.typeKey("a", modifierFlags: .command)
        Flow.sleep(1.0)
        Flow.note("FLOW select all: \(Flow.ti())")
        XCTAssertTrue(Flow.wait(2) { Flow.tiSel().map { $0.0 == 0 && $0.1 == 3 } ?? false }, "the whole text is selected: \(Flow.ti())")
        XCTAssertTrue(logLines("NV shortcut=").isEmpty, "no Button fired")
        XCTAssertEqual(Flow.tiText(), "abc")
    }
}
