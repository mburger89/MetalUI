@testable import MetalUI
import MetalUICore
import MetalUITesting
import Testing

// Task 4 (`UK-D`): a touch becomes presses. The numbers are Task 2's (`UK-B`, `docs/probes/swiftui-ios-scroll.swift`): the press
// delay `IOS-S2` (0.15 s), the long press `IOS-S6` (0.5 s), the slop (10 pt) and the 44-point target. Each test names the
// mutation that reddens it.

@MainActor private final class TouchLog {
    var presses = 0
    var hovers = 0
    var counts: [Int] = []
    var pressedLooks: [Bool] = []
    var drags = 0
}

/// A style that records `isPressed` every time it is evaluated.
private struct SpyStyle: ButtonStyle {
    let log: TouchLog
    func makeBody(configuration: Configuration) -> some ElementGroup {
        log.pressedLooks.append(configuration.isPressed)
        return configuration.label
    }
}

private struct PlainButtons: Component {
    let log: TouchLog
    var width: Float = 100
    var height: Float = 30
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Button("Go") { log.presses += 1; log.counts.append(ClickDispatch.clickCount) }
                .buttonStyle(SpyStyle(log: log))
                .onHover { _ in log.hovers += 1 }
                .help("a tip")
                .frame(width: Pixels(width), height: Pixels(height))
        }
    }
}

private struct ScrolledButton: Component {
    let log: TouchLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Button("Go") { log.presses += 1 }
                    .buttonStyle(SpyStyle(log: log))
                    .frame(width: Pixels(100), height: Pixels(30))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(100), height: Pixels(800))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

@MainActor private func touchWindow<C: Component>(_ content: @escaping @MainActor () -> C) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func center(of w: TestWindow, _ label: String) throws -> Point<Pixels> {
    let f = try w.element(label: label).frame
    return Point(x: Pixels(f.origin.x.value + f.size.width.value / 2), y: Pixels(f.origin.y.value + f.size.height.value / 2))
}

/// **A tap fires a button once**, and leaves nothing pressed or hovered. Mutation: the touch's `mouseUp` not sent.
@Test @MainActor func aTapFiresAButtonOnce() throws {
    let log = TouchLog()
    let w = try touchWindow { PlainButtons(log: log) }
    let c = try center(of: w, "Go")
    w.tap(at: c)
    #expect(log.presses == 1, "\(log.presses)")
    #expect(w.window.touchSession == nil)
    #expect(w.window.active == nil && w.window.lastMousePosition == nil)
}

/// **A touch runs no hover callback and no tooltip** (a pointer's, with a control to show the pointer does): `onHover` stays 0
/// and a `.help` never shows after 2 s held. Mutation: `inputSource` never set to `.touch`.
@Test @MainActor func aTouchRunsNoHoverCallbackAndNoTooltip() throws {
    let log = TouchLog()
    let w = try touchWindow { PlainButtons(log: log) }
    let c = try center(of: w, "Go")
    w.touchDown(at: c)
    w.advance(by: 1)
    w.advance(by: 1)
    #expect(log.hovers == 0, "hover callbacks \(log.hovers)")
    #expect(w.window.visibleTooltip == nil, "no tooltip while a finger holds")
    w.touchUp(at: c)
    #expect(log.hovers == 0)
    // The control: a pointer over the same button hears the hover and shows the tooltip.
    w.hover(at: c)
    w.advance(by: 1)
    w.advance(by: 1)
    #expect(log.hovers > 0, "a pointer hovers")
    #expect(w.window.visibleTooltip != nil, "a pointer shows the tooltip")
}

/// **A held button is highlighted and a lift outside fires nothing.** `isPressed` is true while held; a lift 100 points away
/// fires 0. Mutation: the touch's delivered point ignores its own movement (the release lands on the button).
@Test @MainActor func aHeldButtonIsHighlightedAndLiftOutsideDoesNotFire() throws {
    let log = TouchLog()
    let w = try touchWindow { PlainButtons(log: log) }
    let c = try center(of: w, "Go")
    w.touchDown(at: c)
    #expect(log.pressedLooks.last == true, "pressed while held: \(log.pressedLooks)")
    let away = Point(x: Pixels(c.x.value + 100), y: c.y)
    w.touchMove(to: away)
    w.touchUp(at: away)
    #expect(log.presses == 0, "a lift 100 pt away fires \(log.presses)")
    #expect(log.pressedLooks.last == false, "not pressed after the lift")
}

/// **A quick tap inside a scroller fires before the delay** (`IOS-S2`): down and up 0.05 s apart, the action runs once, and not
/// before the lift. Mutation: a pending press dropped on `ended`.
@Test @MainActor func aQuickTapInsideAScrollerFiresBeforeTheDelay() throws {
    let log = TouchLog()
    let w = try touchWindow { ScrolledButton(log: log) }
    let c = try center(of: w, "Go")
    w.touchDown(at: c)
    #expect(log.presses == 0)
    w.advance(by: 0.05)
    w.touchUp(at: c)
    #expect(log.presses == 1, "\(log.presses)")
}

/// **A press inside a scroller is highlighted only after the delay** (`IOS-S2`): not pressed at `pressDelay - 0.01`, pressed at
/// `pressDelay + 0.01`. Mutation: the delay 0 (press at the down), or never delivered on the tick.
@Test @MainActor func aPressInsideAScrollerHighlightsOnlyAfterTheDelay() throws {
    let log = TouchLog()
    let w = try touchWindow { ScrolledButton(log: log) }
    let c = try center(of: w, "Go")
    w.touchDown(at: c)
    w.advance(by: TouchConstants.pressDelay - 0.01)
    #expect(log.pressedLooks.last == false, "before the delay: \(log.pressedLooks)")
    w.advance(by: 0.02)
    #expect(log.pressedLooks.last == true, "after the delay: \(log.pressedLooks)")
    w.touchUp(at: c)
    #expect(log.presses == 1)
}

/// **A cancelled touch fires nothing**, held or pending, and leaves nothing pressed. Mutation: `cancelled` treated as `ended`.
@Test @MainActor func aCancelledTouchFiresNothing() throws {
    for scrolled in [false, true] {
        let log = TouchLog()
        let w = scrolled ? try touchWindow { ScrolledButton(log: log) } : try touchWindow { PlainButtons(log: log) }
        let c = try center(of: w, "Go")
        w.touchDown(at: c)
        w.advance(by: 0.2)
        w.touchCancel(at: c)
        #expect(log.presses == 0, "scrolled \(scrolled): \(log.presses)")
        #expect(w.window.active == nil && w.window.touchSession == nil)
        #expect(log.pressedLooks.last == false)
    }
}

/// **A touch just outside a small button hits it** (the 44-point target): a 20 x 20 button, a tap 10 pt beyond its right edge
/// fires once; a tap 30 pt beyond fires nothing. Mutation: `minimumTarget` 20.
@Test @MainActor func aTouchJustOutsideASmallButtonHitsIt() throws {
    let log = TouchLog()
    let w = try touchWindow { PlainButtons(log: log, width: 20, height: 20) }
    let f = try w.element(label: "Go").frame
    let y = Pixels(f.origin.y.value + f.size.height.value / 2)
    w.tap(at: Point(x: Pixels(f.origin.x.value + f.size.width.value + 10), y: y))
    #expect(log.presses == 1, "10 pt beyond: \(log.presses)")
    w.tap(at: Point(x: Pixels(f.origin.x.value + f.size.width.value + 30), y: y))
    #expect(log.presses == 1, "30 pt beyond fires nothing more: \(log.presses)")
}

private struct MenuTarget: Component {
    let log: TouchLog
    var content: some ElementGroup {
        Button("Target") { log.presses += 1 }.contextMenu { Button("Copy") {} }.frame(width: Pixels(100), height: Pixels(30))
    }
}

/// **A long press opens the context menu** (`IOS-S6`): open after `longPressDuration`, not before, and the button did not fire.
/// Mutation: the long press not armed.
@Test @MainActor func aLongPressOpensTheContextMenu() throws {
    func menuIsOpen(_ w: TestWindow) -> Bool { w.window.menuSession != nil || !w.platformWindow.presentedMenus.isEmpty }
    let log = TouchLog()
    let w = try touchWindow { MenuTarget(log: log) }
    let c = try center(of: w, "Target")
    w.touchDown(at: c)
    w.advance(by: TouchConstants.longPressDuration - 0.1)
    #expect(!menuIsOpen(w), "not yet")
    w.advance(by: 0.2)
    #expect(menuIsOpen(w), "after the duration")
    w.touchUp(at: c)
    #expect(log.presses == 0, "the button did not fire: \(log.presses)")
}

/// **A double tap reports click count 2**: the second tap's `tapCount` is the click's. Mutation: `clickCount` fixed at 1.
@Test @MainActor func aDoubleTapReportsClickCountTwo() throws {
    let log = TouchLog()
    let w = try touchWindow { PlainButtons(log: log) }
    let c = try center(of: w, "Go")
    w.tap(at: c, tapCount: 1)
    w.tap(at: c, tapCount: 2)
    #expect(log.counts == [1, 2], "\(log.counts)")
}

private struct DragBox: Component {
    let log: TouchLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Color(red: 0.2, green: 0.4, blue: 0.8).frame(width: Pixels(100), height: Pixels(60))
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in log.drags += 1 }).accessibilityLabel("Drag")
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(100), height: Pixels(800))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

/// **A held-back press that moves past the slop is delivered, then dragged** (Task 5 takes the scroll from here): a drag
/// gesture inside a scroller hears the movement. Mutation: a pending press's moves dropped.
@Test @MainActor func aPendingPressThatMovesPastTheSlopIsDeliveredThenDragged() throws {
    let log = TouchLog()
    let w = try touchWindow { DragBox(log: log) }
    let c = try center(of: w, "Drag")
    w.touchDown(at: c)
    #expect(log.drags == 0, "held back")
    w.touchMove(to: Point(x: c.x, y: Pixels(c.y.value + 5)))
    #expect(log.drags == 0, "within the slop")
    w.touchMove(to: Point(x: c.x, y: Pixels(c.y.value + 30)))
    #expect(log.drags > 0, "past the slop the press is delivered and the drag follows: \(log.drags)")
    w.touchUp(at: Point(x: c.x, y: Pixels(c.y.value + 30)))
}
