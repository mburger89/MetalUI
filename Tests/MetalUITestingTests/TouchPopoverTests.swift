@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Foundation
import Testing

// `UC-I` (spec §3.7): a popover on a touch window. At regular width (an iPad) it is a bubble: radius 34, no padding, at least 68
// square, an arrow 13 tall whose tip touches the anchor, shortened to the room beside its anchor (probe
// `swiftui-ios-list-popover.swift` `IOS-P1`..`P6`). At compact width (an iPhone) it is a page sheet from the top safe inset to
// the window's bottom, whatever its content's size, which a downward drag closes (`swiftui-ios-popover-compact.swift`
// `IOS-C1`..`C8`). Each test names the mutation that reddens it.

private func px(_ v: Float) -> Pixels { Pixels(v) }
private func pnt(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: px(x), y: px(y)) }

@MainActor private final class Shown { var open = true; var closes = 0 }

@MainActor private func binding(_ shown: Shown) -> Binding<Bool> {
    Binding(get: { shown.open }, set: { shown.open = $0; if !$0 { shown.closes += 1 } })
}

private func regular() -> PlatformInterfaceTraits { PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false) }
private func compact() -> PlatformInterfaceTraits { PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: true) }

/// A `width` by `height` anchor with its top-left corner at (`left`, `top`) in a `window`-sized root.
@MainActor private func placed<A: Element>(_ window: Size<Pixels>, top: Float, left: Float, width: Float = 55, height: Float = 20,
                                           _ anchor: A) -> some Element {
    Column {
        Box().frame(width: px(1), height: px(top))
        Row {
            Box().frame(width: px(left), height: px(1))
            anchor
            Box().frame(width: px(window.width.value - left - width), height: px(1))
        }
        Box().frame(width: px(1), height: px(window.height.value - top - height))
    }
}

@MainActor private func open<P: ElementGroup>(_ window: Size<Pixels>, traits: PlatformInterfaceTraits = regular(),
                                              insets: Edges<Pixels>? = nil, shown: Shown, top: Float = 390, left: Float = 272,
                                              edge: Edge? = nil, @ElementBuilder content: @escaping @MainActor () -> P) throws -> TestWindow {
    let w = try TestWindow(size: window, options: .init(interfaceTraits: traits), textSystem: harnessTextSystem) {
        placed(window, top: top, left: left,
               Box().frame(width: px(55), height: px(20)).popover(isPresented: binding(shown), arrowEdge: edge, content: content))
    }
    if let insets { w.platformWindow.simulateSafeAreaInsets(insets) }
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    return w
}

@MainActor private func panel(_ w: TestWindow) throws -> Bounds<Pixels> {
    try #require(w.window.lastOpenPopovers.last, "a popover is open").bounds
}

private func edges(_ b: Bounds<Pixels>) -> (minX: Float, minY: Float, maxX: Float, maxY: Float) {
    (b.origin.x.value, b.origin.y.value, b.origin.x.value + b.size.width.value, b.origin.y.value + b.size.height.value)
}

private let regularWindow = Size(width: px(600), height: px(800))
private let phone = Size(width: px(402), height: px(874))
private let phoneInsets = Edges(top: px(62), right: px(0), bottom: px(34), left: px(0))
private typealias Presentation = AnchoredPresentation<Box<EmptyGroup>>

// MARK: - The bubble

/// **The panel sits 13 points from the anchor on each edge and the arrow's tip is on the anchor** (`IOS-P1`..`P4`). Mutation:
/// the touch look's gap is 8 (the desktop's).
@Test @MainActor func theArrowTouchesTheAnchorOnEachEdge() throws {
    let anchor = (minX: Float(272), minY: Float(390), maxX: Float(327), maxY: Float(410))
    for edge in [Edge.top, .bottom, .leading, .trailing] {
        let shown = Shown()
        let w = try open(regularWindow, shown: shown, edge: edge) { Box().frame(width: px(100), height: px(60)) }
        let p = edges(try panel(w))
        let look = PopoverLook.touch
        let arrow = try #require(Presentation.arrowPoints(panel: try panel(w),
                                                             anchor: Bounds(origin: pnt(272, 390), size: Size(width: px(55), height: px(20))),
                                                             look: look), "an arrow on \(edge)")
        switch edge {
        case .top:
            #expect(abs(p.maxY - (anchor.minY - 13)) < 0.01, "\(edge): panel bottom \(p.maxY)")
            #expect(abs(arrow.tip.y.value - anchor.minY) < 0.01 && arrow.tip.x.value >= anchor.minX && arrow.tip.x.value <= anchor.maxX)
        case .bottom:
            #expect(abs(p.minY - (anchor.maxY + 13)) < 0.01, "\(edge): panel top \(p.minY)")
            #expect(abs(arrow.tip.y.value - anchor.maxY) < 0.01 && arrow.tip.x.value >= anchor.minX && arrow.tip.x.value <= anchor.maxX)
        case .leading:
            #expect(abs(p.maxX - (anchor.minX - 13)) < 0.01, "\(edge): panel right \(p.maxX)")
            #expect(abs(arrow.tip.x.value - anchor.minX) < 0.01 && arrow.tip.y.value >= anchor.minY && arrow.tip.y.value <= anchor.maxY)
        case .trailing:
            #expect(abs(p.minX - (anchor.maxX + 13)) < 0.01, "\(edge): panel left \(p.minX)")
            #expect(abs(arrow.tip.x.value - anchor.maxX) < 0.01 && arrow.tip.y.value >= anchor.minY && arrow.tip.y.value <= anchor.maxY)
        }
    }
}

/// **A short popover is 68 by 68 with its content centred** (`IOS-P1`: a 39.5 by 20.5 text in a 68 by 68 panel). Mutation: the
/// touch look's minimum is 0.
@Test @MainActor func aShortPopoverIs68Tall() throws {
    let shown = Shown()
    let w = try open(regularWindow, shown: shown) { Button("In") {}.frame(width: px(40), height: px(20)) }
    let p = try panel(w)
    #expect(p.size.width.value == 68 && p.size.height.value == 68, "\(p)")
    let content = try w.element(label: "In").frame
    let c = edges(content), q = edges(p)
    #expect(abs((c.minX + c.maxX) / 2 - (q.minX + q.maxX) / 2) < 0.51 && abs((c.minY + c.maxY) / 2 - (q.minY + q.maxY) / 2) < 0.51,
            "content \(content) in \(p)")
}

/// **A popover taller than the room beside its anchor is cut to the room and stays off the anchor** (`IOS-P5`: 900 asked,
/// 553.5 given, never over the anchor). Mutation: the desktop's clamp (the panel clamped inside the window over the anchor).
@Test @MainActor func aTallPopoverStopsAtTheAnchor() throws {
    let shown = Shown()
    let w = try open(regularWindow, shown: shown, top: 500) { Box().frame(width: px(300), height: px(900)) }
    let p = edges(try panel(w))
    // Above the anchor: 500 - 13 (arrow) - 8 (margin) = 479 tall, from y = 8.
    #expect(abs(p.maxY - (500 - 13)) < 0.01 && abs(p.minY - 8) < 0.01, "panel \(p)")
    #expect(p.maxY <= 500, "off the anchor")
}

/// **A popover with no room above goes below, and its bottom keeps the margin and the safe area** (`IOS-P5`). Mutation: drop
/// the bottom inset from the limit (the panel then ends 8 points above a 40-point inset only by luck: the test uses 40).
@Test @MainActor func aPopoverKeepsClearOfTheBottomSafeArea() throws {
    let shown = Shown()
    let insets = Edges(top: px(0), right: px(0), bottom: px(40), left: px(0))
    let w = try open(regularWindow, insets: insets, shown: shown, top: 100) { Box().frame(width: px(300), height: px(900)) }
    let p = edges(try panel(w))
    #expect(abs(p.maxY - (800 - 40)) < 0.01, "bottom \(p.maxY)")   // the window less the safe inset (it is more than the 8 margin)
    // The root shrinks by the inset, so the anchor sits a little above 100: the arrow's tip is on its bottom edge.
    let tip = try #require(w.window.lastOpenPopovers.last?.arrow).origin.y.value
    #expect(abs(p.minY - (tip + 13)) < 0.01 && p.minY > 100, "top \(p.minY), tip \(tip)")
}

/// **A popover's bottom keeps 8 points from the window's bottom edge** (`IOS-P5`: a 900-tall popover under a centred anchor ends
/// at 1172 in a 1180-tall window). Mutation: `PopoverLook.touch.margin` back to 20 (the panel ends at 780).
@Test @MainActor func aTallPopoversBottomIsEightPointsFromTheWindow() throws {
    let shown = Shown()
    let w = try open(regularWindow, shown: shown, top: 100) { Box().frame(width: px(300), height: px(900)) }
    #expect(PopoverLook.touch.margin == 8)
    let bottom = edges(try panel(w)).maxY
    #expect(abs(bottom - (800 - 8)) < 0.01, "bottom \(bottom)")
}

/// **A panel pushed from its anchor by the window's edge keeps its arrow on the anchor** (the tip stays where the straight
/// edge begins). Mutation: the inset is `radius + half the base`.
@Test @MainActor func thePanelNearAnEdgeKeepsItsArrowOnTheAnchor() throws {
    let shown = Shown()
    let w = try open(regularWindow, shown: shown, top: 400, left: 5) { Box().frame(width: px(300), height: px(100)) }
    let panelBounds = try panel(w)
    let p = edges(panelBounds)
    #expect(p.minX == 8, "clamped to the margin: \(p)")
    let anchor = Bounds<Pixels>(origin: pnt(5, 400), size: Size(width: px(55), height: px(20)))
    let arrow = try #require(Presentation.arrowPoints(panel: panelBounds, anchor: anchor, look: .touch))
    #expect(arrow.tip.x.value >= 5 && arrow.tip.x.value <= 60, "the tip \(arrow.tip.x.value) is in front of the anchor")
    #expect(arrow.tip.x.value >= p.minX + 34, "and clear of the corner")
}

/// **A tap outside closes it; a tap on the arrow does not** (the arrow is the popover's). Mutation: the open entry's `arrow`
/// is left `nil`.
@Test @MainActor func aTapOutsideClosesItAndATapOnTheArrowDoesNot() throws {
    let shown = Shown()
    let w = try open(regularWindow, shown: shown, top: 500, left: 272) { Box().frame(width: px(100), height: px(100)) }
    let panelBounds = try panel(w)
    let anchor = Bounds<Pixels>(origin: pnt(272, 500), size: Size(width: px(55), height: px(20)))
    let arrow = try #require(Presentation.arrowBounds(panel: panelBounds, anchor: anchor, look: .touch))
    let a = edges(arrow)
    w.tap(at: pnt((a.minX + a.maxX) / 2, (a.minY + a.maxY) / 2))
    #expect(shown.open && shown.closes == 0, "a tap on the arrow leaves it open")
    w.tap(at: pnt(10, 10))
    #expect(!shown.open && shown.closes == 1, "a tap outside closes it")
}

/// **A popover with the desktop's window is drawn as before**: radius 10, padded 12, 8 from the anchor, no arrow, no
/// minimum. Mutation: the look is the touch look whatever the traits.
@Test @MainActor func aDesktopPopoverKeepsItsLook() throws {
    let shown = Shown()
    let w = try open(regularWindow, traits: .desktop, shown: shown, top: 500) { Box().frame(width: px(40), height: px(20)) }
    let p = try panel(w)
    #expect(p.size.width.value == 64 && p.size.height.value == 44, "padded by 12: \(p)")
    #expect(abs(edges(p).maxY - (500 - 8)) < 0.01)
    #expect(w.window.lastOpenPopovers.last?.arrow == nil && w.window.lastOpenPopovers.last?.isCompactSheet == false)
}

// MARK: - The compact page sheet

/// **At compact width a popover is a page sheet whatever its content's size, the content centred at its own size**
/// (`IOS-C1`..`C4`: 402 by 812 from y = 62, a 120 by 60 content at (141, 421)). Mutation: lay it out as the bubble (drop the
/// `.compactSheet` placement).
@Test @MainActor func aCompactPopoverIsAPageSheet() throws {
    for (size, label) in [(Size(width: px(120), height: px(60)), "small"), (Size(width: px(300), height: px(900)), "tall"),
                          (Size(width: px(40), height: px(40)), "tiny")] {
        let shown = Shown()
        let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown, top: 440, left: 173) {
            Button("Content") {}.frame(width: size.width, height: size.height)
        }
        let p = try panel(w)
        #expect(p.origin.x.value == 0 && p.origin.y.value == 62 && p.size.width.value == 402 && p.size.height.value == 812,
                "\(label): \(p)")
        let content = try w.element(label: "Content").frame
        #expect(content.size.width.value < 200 && content.size.height.value < 100, "\(label): at its own size, not stretched \(content)")
        let c = edges(content)
        #expect(abs((c.minX + c.maxX) / 2 - 201) < 0.01 && abs((c.minY + c.maxY) / 2 - 451) <= 0.5,
                "\(label): centred in the safe region (centre y 451, within the half point the label's pixel snap moves a 21-point text): \(content)")
        #expect(w.window.lastOpenPopovers.last?.isModal == false && w.window.lastOpenPopovers.last?.isCompactSheet == true)
    }
}

/// **A tap in the strip above the sheet closes it; a tap inside does not.** Mutation: the sheet is modal.
@Test @MainActor func aTapAboveTheCompactSheetClosesIt() throws {
    let shown = Shown()
    let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown) { Button("Content") {}.frame(width: px(120), height: px(60)) }
    w.tap(at: pnt(200, 300))
    #expect(shown.open, "a tap inside leaves it")
    w.tap(at: pnt(200, 30))
    #expect(!shown.open && shown.closes == 1)
}

/// **Dragging the sheet down past a quarter of its height closes it, a faster flick closes it, a short slow drag springs back.**
/// The thresholds are MetalUI's. Mutation: `releaseCompactSheetDrag` never closes (the first two fail) or always closes (the
/// last fails).
@Test @MainActor func draggingTheSheetDownClosesItAndAShortDragSpringsBack() throws {
    func fixture() throws -> (TestWindow, Shown) {
        let shown = Shown()
        let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown) { Button("Content") {}.frame(width: px(120), height: px(60)) }
        return (w, shown)
    }
    // A short, slow drag: the sheet follows the finger, then eases back.
    let (w, shown) = try fixture()
    w.touchDown(at: pnt(200, 200))
    w.touchMove(to: pnt(200, 215)); w.touchMove(to: pnt(200, 250))
    let dragged = try panel(w).origin.y.value
    #expect(dragged > 62, "the sheet follows the finger: \(dragged)")
    w.touchUp(at: pnt(200, 250))
    #expect(shown.open, "40 points is short of a quarter of 812")
    w.advance(by: 0.5)
    let settled = try panel(w).origin.y.value
    #expect(settled == 62 && w.window.compactSheetDrag == nil, "sprung back")
    // A long drag: closes.
    let (long, longShown) = try fixture()
    long.touchDown(at: pnt(200, 200))
    for y in stride(from: Float(215), through: 500, by: 35) { long.touchMove(to: pnt(200, y)) }
    long.touchUp(at: pnt(200, 500))
    #expect(!longShown.open && longShown.closes == 1, "pulled 300 points")
    // A fast flick: closes.
    let (fast, fastShown) = try fixture()
    fast.touchDown(at: pnt(200, 200))
    fast.touchMove(to: pnt(200, 215)); fast.advance(by: 0.01)
    fast.touchMove(to: pnt(200, 245)); fast.advance(by: 0.01)
    fast.touchMove(to: pnt(200, 275))
    fast.touchUp(at: pnt(200, 275))
    #expect(!fastShown.open, "moving down at 3000 points a second")
    // An upward drag moves nothing.
    let (up, upShown) = try fixture()
    up.touchDown(at: pnt(200, 400)); up.touchMove(to: pnt(200, 380)); up.touchMove(to: pnt(200, 300)); up.touchUp(at: pnt(200, 300))
    let upTop = try panel(up).origin.y.value
    #expect(upShown.open && upTop == 62)
}

/// **A scroller in the sheet keeps its drag**: a downward drag on it scrolls, the sheet stays. Mutation: ask the sheet before
/// the scroller (`beginCompactSheetDrag` ahead of `beginTouchScroll`).
@Test @MainActor func aScrollerInTheSheetKeepsItsDrag() throws {
    let shown = Shown()
    let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown) {
        ScrollView { Column { for _ in 0..<20 { Box().frame(width: px(300), height: px(60)) } } }
            .frame(width: px(300), height: px(300))
    }
    let sheetTop = try panel(w).origin.y.value
    w.touchDown(at: pnt(200, 451))
    w.touchMove(to: pnt(200, 470)); w.touchMove(to: pnt(200, 520)); w.touchMove(to: pnt(200, 700))
    w.touchUp(at: pnt(200, 700))
    w.advance(by: 0.6)
    #expect(shown.open && w.window.compactSheetDrag == nil, "the sheet was not dragged")
    let after = try panel(w).origin.y.value
    #expect(after == sheetTop)
}

/// **A drag gesture of the content wins over the sheet's drag.** Mutation: drop the `dragMinimum` guard.
@Test @MainActor func aDragGestureInTheSheetKeepsItsDrag() throws {
    let shown = Shown()
    let log = Shown()
    let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown) {
        Box().frame(width: px(300), height: px(300)).gesture(DragGesture().onChanged { _ in log.closes += 1 })
    }
    w.touchDown(at: pnt(200, 451))
    w.touchMove(to: pnt(200, 480)); w.touchMove(to: pnt(200, 700))
    w.touchUp(at: pnt(200, 700))
    #expect(shown.open && w.window.compactSheetDrag == nil && log.closes > 0, "the content's drag took it")
}

/// **Unfolding turns the sheet into a bubble and the content keeps its state** (a Slide Over becoming a full window). Mutation:
/// key the sheet's content apart from the bubble's.
@Test @MainActor func unfoldingTurnsTheSheetIntoAPopover() throws {
    let shown = Shown()
    let w = try open(phone, traits: compact(), insets: phoneInsets, shown: shown) { Counter() }
    w.tap(at: try w.element(label: "Count 0").frame.center)
    _ = try w.element(label: "Count 1")
    let sheetHeight = try panel(w).size.height.value
    #expect(sheetHeight == 812)
    w.setInterfaceTraits(regular())
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let bubble = try panel(w)
    #expect(bubble.size.height.value < 300, "a bubble now: \(bubble)")
    let counter = try w.element(label: "Count 1")
    w.tap(at: counter.frame.center)
    _ = try w.element(label: "Count 2")
    w.setInterfaceTraits(compact())
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    _ = try w.element(label: "Count 2")
}

private struct Counter: Component {
    @State var n = 0
    var content: some ElementGroup { Button("Count \(n)") { n += 1 }.frame(width: px(100), height: px(50)) }
}

extension Bounds where Unit == Pixels {
    fileprivate var center: Point<Pixels> {
        Point(x: px(origin.x.value + size.width.value / 2), y: px(origin.y.value + size.height.value / 2))
    }
}

// MARK: - Cost

enum TouchPopoverCostState { case none, closed, open }

@MainActor private func idleFrame(_ state: TouchPopoverCostState, traits: PlatformInterfaceTraits = .desktop) throws -> (requests: Int, allocations: Int) {
    let flag = Shown()
    flag.open = state == .open
    let flagBinding = binding(flag)
    let w = try TestWindow(size: Size(width: px(400), height: px(400)), options: .init(interfaceTraits: traits), textSystem: harnessTextSystem) {
        Column {
            Box().frame(width: px(1), height: px(190))
            Row {
                Box().frame(width: px(150), height: px(1))
                if state == .none {
                    Box().frame(width: px(100), height: px(50))
                } else {
                    Box().frame(width: px(100), height: px(50))
                        .popover(isPresented: flagBinding) { Box().frame(width: px(60), height: px(30)) }
                }
            }
        }
    }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    var requests = 0
    #if canImport(Darwin)
    let counted = countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05); requests = w.lastFrameWork.elementRequests }
    return (requests, counted ?? Int.max)
    #else
    // The allocation counter is libmalloc's (`MetalUITestSupport`): off Darwin only the element requests are measured, and the
    // allocation count reads 0 so the `<=` pins hold trivially there.
    w.window.setNeedsRedraw(); w.advance(by: 0.05); requests = w.lastFrameWork.elementRequests
    return (requests, 0)
    #endif
}

/// **The cost twin: a desktop window costs what it did** (the literals are `PopoverChainCostTests`'s, measured on master
/// `4694a3f5` and held at `d4d9ee3f`: none 7 / 492, closed 7 / 498, open 12 / 851 under `SWIFT_DETERMINISTIC_HASHING=1`).
/// Mutation: a lookup of the traits for a closed popover too.
@MainActor
@Test(arguments: [("none", TouchPopoverCostState.none, 7, 492), ("closed", .closed, 7, 498), ("open", .open, 12, 851)])
func aDesktopPopoverCostsWhatItDid(name: String, state: TouchPopoverCostState, requests: Int, allocations: Int) throws {
    let (r, a) = try idleFrame(state)
    #expect(r == requests, "\(name) requests \(r)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(a <= allocations, "\(name) allocations \(a)")
    }
}

/// **A touch window's idle popover asks the same requests** (the arrow adds a hitbox, not an element). Printed so the report
/// has both numbers.
@MainActor @Test func aTouchPopoverAsksTheSameElementRequests() throws {
    let desktop = try idleFrame(.open)
    let touch = try idleFrame(.open, traits: regular())
    print("UC-I cost: desktop open \(desktop), touch open \(touch)")
    #expect(touch.requests == desktop.requests, "desktop \(desktop) touch \(touch)")
}
