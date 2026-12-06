import Testing
import Metal
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
import MetalUIScene
@testable import MetalUI
@testable import MetalUIRender

// A tab strip's overflow fade over a bar that is not an opaque colour (`TBS-T`, record 473; amends `TBS-S`): the tabs themselves are
// multiplied by a ramp at each clipped end (a mask scope around the scroller's content, `CM-A`), so they dissolve into whatever lies
// behind the bar. Every pixel test renders the window's scene through the Metal renderer over a red backdrop, with the selected tab
// filled pure blue, and reads the blue channel along row 3 (above the title's ink): 255 is the tab's own fill, 0 the backdrop.

@MainActor private final class FadeModel {
    var selected = "t0"
    var binding: Binding<String> { Binding(get: { self.selected }, set: { self.selected = $0 }) }
    let tabs: [TabStripItem<String>]
    init(count: Int) { tabs = (0..<count).map { TabStripItem(id: "t\($0)", title: "file\($0).swift") } }
}

private let red = Color(Hsla(h: 0, s: 1, l: 0.5, a: 1))
private let blue = Color(Hsla(h: 2.0 / 3.0, s: 1, l: 0.5, a: 1))
private func at(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: Pixels(x), y: Pixels(y)) }

/// A 400 x 120 window over a red backdrop holding the strip (14 tabs unless `count` says otherwise) with the indicator on.
@MainActor private func fadeWindow(_ m: FadeModel, bar: TabStripPaint, selectedFill: TabStripPaint = .color(blue),
                                   direction: LayoutDirection = .leftToRight, indicator: Bool = true) throws -> TestWindow {
    let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(120))) {
        VStack(spacing: Pixels(0)) {
            if indicator {
                TabStrip(selection: m.binding, tabs: m.tabs).stripBackground(bar).selectedTabFill(selectedFill)
                    .tabOverflowIndicator(.visible)
            } else {
                TabStrip(selection: m.binding, tabs: m.tabs).stripBackground(bar).selectedTabFill(selectedFill)
            }
            Color.clear
        }
        .background(red)
        .environment(\.layoutDirection, direction)
    }
    settle(w)
    return w
}

@MainActor private func settle(_ w: TestWindow) { for _ in 0..<12 { w.window.setNeedsRedraw(); w.advance(by: 0.05) } }

/// Scrolls the strip by `dx` (negative moves the content left, so the offset grows) and lets it settle.
@MainActor private func step(_ w: TestWindow, _ dx: Float) {
    w.scroll(at: at(100, 15), byDeltaX: dx, deltaY: 0)
    settle(w)
}

/// The blue channel of row `y` of the window's last scene, left to right.
@MainActor private func blueRow(_ w: TestWindow, y: Int = 3) throws -> [Int] {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let renderer = try Renderer(device: device)
    let px = try renderer.renderOffscreen(w.scene, size: Size(width: DevicePixels(400), height: DevicePixels(120)))
    return (0..<400).map { Int(px[(y * 400 + $0) * 4]) }
}

private func nonDecreasing(_ values: ArraySlice<Int>) -> Bool { zip(values, values.dropFirst()).allSatisfy { $0 <= $1 } }
private func nonIncreasing(_ values: ArraySlice<Int>) -> Bool { zip(values, values.dropFirst()).allSatisfy { $0 >= $1 } }

/// The scroller's right edge: where the "More tabs" button begins (a strip not mirrored).
@MainActor private func scrollerEnd(_ w: TestWindow) throws -> Int { Int(try w.element(label: "More tabs").frame.origin.x.value) }

/// **1** Over a clear bar the tab ink fades monotonically across the 24 points at a clipped start: the selected tab's fill,
/// cut by the edge, runs from nearly the backdrop at the edge to its own colour at 24. Mutation: the ramp's alphas reversed.
@MainActor @Test func overAClearBarTheTabFadesAcrossTheRampAtTheStart() throws {
    let w = try fadeWindow(FadeModel(count: 14), bar: .clear)
    step(w, -40)
    let row = try blueRow(w)
    #expect(nonDecreasing(row[0..<24]) && row[0] < 40 && row[23] > 200, "ramp \(Array(row[0..<26]))")
    #expect(row[24..<52].allSatisfy { $0 == 255 }, "past the ramp the fill is its own: \(Array(row[24..<52]))")
    #expect(w.lastFrameWork.groupsMasked == 1)
}

/// **2** The same at a clipped finish: the tab at the scroller's end dissolves toward the edge. Mutation: the finish end not masked.
@MainActor @Test func overAClearBarTheTabFadesAcrossTheRampAtTheFinish() throws {
    let m = FadeModel(count: 14)
    let w = try fadeWindow(m, bar: .clear)
    m.selected = "t13"; settle(w)
    let end = try scrollerEnd(w)
    var row = try blueRow(w)
    #expect(row[(end - 24)..<(end - 2)].allSatisfy { $0 == 255 }, "nothing is clipped at the end, nothing fades: \(Array(row[(end - 26)..<end]))")
    step(w, 40)
    row = try blueRow(w)
    #expect(nonIncreasing(row[(end - 24)..<end]) && row[end - 1] < 40 && row[end - 24] > 200, "ramp \(Array(row[(end - 26)..<end]))")
    #expect(row[(end - 52)..<(end - 24)].allSatisfy { $0 == 255 })
}

/// **3** Not clipped, not faded: at the start nothing hides before the first tab, so its fill is whole to the very edge, and the
/// mask scope is opened for the finish end only. Mutation: both ends always ramp.
@MainActor @Test func anEndThatIsNotClippedIsNotFaded() throws {
    let w = try fadeWindow(FadeModel(count: 14), bar: .clear)
    let row = try blueRow(w)
    #expect(row[0..<40].allSatisfy { $0 == 255 }, "\(Array(row[0..<30]))")
    #expect(w.lastFrameWork.groupsMasked == 1)
    let fits = try fadeWindow(FadeModel(count: 3), bar: .clear)
    #expect(fits.lastFrameWork.maskScopesPushed == 0 && fits.scene.groups.isEmpty, "tabs that fit open no scope")
}

/// **4** Right to left: the content starts at the physical right, so the start is unfaded there and the physical left, beside the
/// button, is the finish. After a step the right end ramps. Mutation: `startIsLeft` ignores `mirrored`.
@MainActor @Test func underRightToLeftTheRampSitsOnThePhysicallyClippedEnd() throws {
    let w = try fadeWindow(FadeModel(count: 14), bar: .clear, direction: .rightToLeft)
    var row = try blueRow(w)
    #expect(row[376..<400].allSatisfy { $0 == 255 }, "the start end, the first tab whole: \(Array(row[372..<400]))")
    step(w, 40)
    row = try blueRow(w)
    #expect(nonIncreasing(row[376..<400]) && row[399] < 40 && row[376] > 200, "ramp \(Array(row[372..<400]))")
}

/// **5** A bar of an opaque colour is master's: the colour strips and no group, so no pixel of the tab ink is multiplied.
/// A colour with alpha below 1 is not opaque and takes the mask. Mutation: the opacity test removed (the colour strips always).
@MainActor @Test func anOpaqueBarKeepsTheColourStripsAndATranslucentOneTakesTheMask() throws {
    for paint in [TabStripPaint.automatic, .color(Color(Hsla(h: 0.1, s: 0.2, l: 0.3, a: 1)))] {
        let w = try fadeWindow(FadeModel(count: 14), bar: paint)
        let strips = w.scene.rects.filter { $0.bounds.size.width == 2 && $0.bounds.size.height == 31 && $0.background.a > 0 && $0.background.a < 1 }
        #expect(strips.count == ScrollEdgeFade.steps && w.scene.groups.isEmpty && w.lastFrameWork.maskScopesPushed == 0, "\(paint)")
    }
    let w = try fadeWindow(FadeModel(count: 14), bar: .color(Color(Hsla(h: 0.1, s: 0.2, l: 0.3, a: 0.5))))
    let strips = w.scene.rects.filter { $0.bounds.size.width == 2 && $0.bounds.size.height == 31 && $0.background.a > 0 && $0.background.a < 1 }
    #expect(strips.isEmpty && w.lastFrameWork.groupsMasked == 1)
}

/// **6** A material bar fades the tabs by mask and is not cut to a bounding box (`CM-D`): the bar's backdrop is outside the scroller's
/// scope, so the scope holds no backdrop and is built. A material the scope itself holds (a selected tab filled with one) is the
/// documented exception: the scope is not built and the tab ink is clipped, not faded. Mutation: a material bar gets the colour strips.
@MainActor @Test func aMaterialBarIsNotCutToABoundingBox() throws {
    let w = try fadeWindow(FadeModel(count: 14), bar: .material(.regularMaterial))
    #expect(w.lastFrameWork.groupsMasked == 1 && w.scene.groupMasks.contains { $0 != nil })
    let inside = try fadeWindow(FadeModel(count: 14), bar: .clear, selectedFill: .material(.regularMaterial))
    #expect(inside.lastFrameWork.groupsMasked == 0, "a backdrop inside the scope keeps the bounding clip (divergence 224)")
}

/// **7** The "More tabs" button is not faded: every primitive of the masked group lies left of it, and its glyph is in the window's
/// own scene. Mutation: a mask (an ellipse clip) around the whole `HStack`, button included.
@MainActor @Test func theMoreTabsButtonIsNotFaded() throws {
    let w = try fadeWindow(FadeModel(count: 14), bar: .clear)
    step(w, -40)
    let end = Float(try scrollerEnd(w))
    let button = try w.element(label: "More tabs")
    #expect(end > 300)
    #expect(!w.scene.groups.isEmpty)
    for quad in w.scene.groups { #expect(quad.bounds.origin.x + quad.bounds.size.width <= end + 1, "group box \(quad.bounds)") }
    #expect(w.scene.glyphs.contains { $0.bounds.origin.x >= end && $0.bounds.origin.x < end + 28 }, "the button's glyph is drawn plain: \(button.frame)")
}

/// **8** The faded region still takes the pointer: a click at x = 10, inside the start ramp, selects the tab under it. Mutation:
/// the ramp's scope hides the tab from hit testing (a hit-test barrier in the scope).
@MainActor @Test func aClickInTheFadedRegionReachesTheTab() throws {
    let m = FadeModel(count: 14)
    let w = try fadeWindow(m, bar: .clear)
    m.selected = "t5"; settle(w)
    let under = try #require(m.tabs.first { tab in
        guard let e = try? w.element(label: tab.title) else { return false }
        return e.visibleFrame.origin.x.value <= 10 && e.visibleFrame.origin.x.value + e.visibleFrame.size.width.value > 10
    })
    #expect(under.id != "t5")
    w.click(at: at(10, 15))
    settle(w)
    #expect(m.selected == under.id, "selected \(m.selected), expected \(under.id)")
}

#if canImport(Darwin)  // `countAllocatedBytes` exists only on Darwin (`PA-J`)
/// A frame's (element requests, allocations) after `body`.
@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    w.resetFrameWork()
    let seen = try #require(countAllocatedBytes { body() })
    return (w.lastFrameWork.elementRequests, seen.allocations)
}

/// **9** Cost. Idle: nothing is pending or animating after it settles, and a redrawn idle frame asks as many requests as the same strip
/// over an opaque bar; a scroll step likewise. Measured with both ends clipped (the 14-tab strip at tab 7).
@MainActor @Test func aClearBarsFadeCostsWhatIsPinnedWhenPaintedAndNothingAtRest() throws {
    var rows: [(String, (Int, Int), (Int, Int))] = []
    for (name, paint, indicator) in [("opaque", TabStripPaint.automatic, true), ("clear", .clear, true),
                                      ("opaque, no modifier", .automatic, false), ("clear, no modifier", .clear, false)] {
        let m = FadeModel(count: 14)
        let w = try fadeWindow(m, bar: paint, indicator: indicator)
        m.selected = "t7"; settle(w)
        #expect(!w.window.needsRedraw && !w.window.hasActiveAnimations, "\(name) is idle at rest")
        let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
        let scroll = try measure(w) { w.scroll(at: at(100, 15), byDeltaX: -30, deltaY: 0) }
        rows.append((name, (idle.requests, idle.allocations), (scroll.requests, scroll.allocations)))
    }
    print("TBS-T cost (requests, allocations) idle / scroll step: \(rows)")
    // Requests exact; allocations at most the numbers measured here (rows: opaque 292 / 16,702 and 294 / 24,379, clear 290 / 17,572
    // and 292 / 25,260, the two without the modifier 280 / 15,401, 282 / 22,850 and 279 / 15,355, 281 / 22,803). Record 473 pinned the
    // clear bar at 21,716 / 29,476 against the opaque fade's 17,137 / 25,088; `CM-K` (record 478) took the mask's per-leaf work out, and
    // the clear bar is within 3 % of what the opaque fade cost before it. Pins are master's numbers for the three rows that did not change (opaque,
    // the two without the modifier: a few hundred of run-to-run drift on a shared machine) and the brief's +5 % for the clear bar. Nothing on a frame that is not drawn.
    #expect(rows[0].1.0 == 292 && rows[0].1.1 <= 17_150 && rows[0].2.0 == 294 && rows[0].2.1 <= 25_100, "\(rows[0])")
    #expect(rows[1].1.0 == 290 && rows[1].1.1 <= 18_000 && rows[1].2.0 == 292 && rows[1].2.1 <= 26_300, "\(rows[1])")
    #expect(rows[2].1.0 == 280 && rows[2].1.1 <= 16_700 && rows[2].2.0 == 282 && rows[2].2.1 <= 24_200, "\(rows[2])")
    #expect(rows[3].1.0 == 279 && rows[3].1.1 <= 16_700 && rows[3].2.0 == 281 && rows[3].2.1 <= 24_200, "\(rows[3])")
}
#endif
