import Foundation
@testable import MetalUI
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
import Testing

// Record 455 (`XS-W`..`XS-AA`): a scroller's thumb takes the pointer. Probe `docs/probes/swiftui-scroll-thumb.swift` (`TH1`..`TH13`):
// the knob follows the pointer by `scrollable / (track - knob)` (TH1), is pinned at an end without banking (TH3), a click in the
// track pages by the viewport less 10 (TH4), Option-click jumps the knob's centre to the pointer and the press carries on as a drag
// (TH5), a hidden indicator has no scroller (TH7), a faded overlay passes the click to the content (TH8), a knob press changes no
// first responder (TH11) and the binding follows the drag (TH12). Counts, frames and the simulated clock, never wall time.
// The fixture unless a test says otherwise: a 200 x 200 `ScrollView` over 100 rows of 20 (2000 of content): the thumb is 20 long
// and travels 180, so a point of pointer moves the content 10; its centre is at x 196.5, its strip is x 183 ... 200.

#if os(macOS)
private let onMacOS = true
#else
private let onMacOS = false
#endif
private let macOnly: Comment = "the jump on a track press is a macOS convention (`XS-X`); off macOS a press on the track always pages"

private let noContent = Size<Pixels>(width: Pixels(0), height: Pixels(0))

/// A 200 x 200 plain `ScrollView` over `rows` rows of 20 points. `jump` stands in for the system's "Jump to the spot that's clicked".
@MainActor private func rowsWindow(rows: Int = 100, jump: Bool = false) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollView {
                VStack(spacing: Pixels(0)) {
                    ForEach(0..<rows, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) }
                }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = jump
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// The first registered scroller with a thumb.
@MainActor private func scrollerRegion(_ w: TestWindow, _ index: Int = 0) throws -> Hitbox {
    let regions = w.window.lastHitboxes.filter { $0.scrollContent != noContent }
    return try #require(index < regions.count ? regions[index] : nil, "a scroller registered a thumb")
}

@MainActor private func scrollState(_ w: TestWindow, _ index: Int = 0) throws -> ScrollState {
    try #require(w.window.stateTable.stored(try scrollerRegion(w, index).id, as: ScrollState.self))
}

@MainActor private func offset(_ w: TestWindow, _ index: Int = 0) throws -> Double { try scrollState(w, index).offset }

/// `offset(_:)` for an expression that cannot throw (an `#expect`'s autoclosure): -1 when there is no scroller.
@MainActor private func off(_ w: TestWindow, _ index: Int = 0) -> Double { (try? offset(w, index)) ?? -1 }

/// A wheel step of nothing: it stamps the scroller, which lights its thumb (a zero event is `scroll(_:by:along: nil)`).
@MainActor private func reveal(_ w: TestWindow, at point: Point<Pixels> = pt(100, 100)) {
    w.scroll(at: point, byDeltaX: 0, deltaY: 0)
}

@MainActor private func event(_ w: TestWindow, _ x: Float, _ y: Float, _ flags: Modifiers = []) -> MouseEvent {
    MouseEvent(position: pt(x, y), modifiers: flags, clickCount: 1, buttonNumber: 0, timestamp: w.now)
}

/// A press that stays down: the frame that follows it is drawn.
@discardableResult
@MainActor private func press(_ w: TestWindow, _ x: Float, _ y: Float, _ flags: Modifiers = []) -> Bool {
    let claimed = w.send(.mouseDown(event(w, x, y, flags)))
    w.tick()
    return claimed
}

@discardableResult
@MainActor private func drag(_ w: TestWindow, _ x: Float, _ y: Float, _ flags: Modifiers = []) -> Bool {
    let claimed = w.send(.mouseDragged(event(w, x, y, flags)))
    w.tick()
    return claimed
}

@discardableResult
@MainActor private func release(_ w: TestWindow, _ x: Float, _ y: Float, _ flags: Modifiers = []) -> Bool {
    let claimed = w.send(.mouseUp(event(w, x, y, flags)))
    w.tick()
    return claimed
}

/// Every rect the scene presents that is a thumb: 3 or 6 across, radius 3.
@MainActor private func thumbs(_ w: TestWindow) -> [MUIRect] {
    w.scene.rects.filter { rect in
        rect.cornerRadii.topLeft == 3 && (min(rect.bounds.size.width, rect.bounds.size.height) == 3
            || min(rect.bounds.size.width, rect.bounds.size.height) == 6)
    }
}

@MainActor private func thumb(_ w: TestWindow) throws -> MUIRect {
    let found = thumbs(w)
    return try #require(found.first, "a thumb is painted")
}

// MARK: - Dragging

/// **XS-W (probe `TH1`).** The content moves in proportion to the thumb: a drag of 45 points on a thumb 20 long with 180 of travel
/// moves 1800 of scrollable by 45 / 180, which is 450. **Mutation:** the ratio uses the viewport and not `track - thumb`
/// (`offset(forThumbStart:)` dividing by `trackLength`: 405), or the sign flipped.
@Test @MainActor func draggingTheThumbMovesTheContentInProportion() throws {
    let w = try rowsWindow()
    reveal(w)
    w.drag(from: pt(197, 10), to: pt(197, 55))
    #expect(off(w) == 450, "\(off(w))")
    w.drag(from: pt(197, 55), to: pt(197, 30))   // the thumb is at 45 ... 65: back by 25 of its length
    #expect(off(w) == 200, "\(off(w))")
}

/// **XS-W (probe `TH3`).** At an end the content is pinned, and comes back only once the pointer passes the grab point: no banking.
/// +1000 gives the end (1800), and a further -30 (still 790 past the end of the travel) stays there; the pointer back inside the
/// travel moves it again. **Mutation:** incremental deltas in place of the absolute mapping (the -30 reads 1500).
@Test @MainActor func aThumbDragPastTheEndStopsAtTheEndAndComesBackOnlyPastTheGrabPoint() throws {
    let w = try rowsWindow()
    reveal(w)
    press(w, 197, 10)
    drag(w, 197, 1010)
    #expect(off(w) == 1800, "\(off(w))")
    drag(w, 197, 980)
    #expect(off(w) == 1800, "no banking: \(off(w))")
    drag(w, 197, 100)
    #expect(off(w) == 900, "back inside the travel the thumb follows again: \(off(w))")
    release(w, 197, 100)
}

/// **XS-W (probe `TH1`, `TH5`).** The thumb stays under the pointer where it was taken, not by its centre: a press 2 points below its
/// top and a drag of 10 reads 100. **Mutation:** the press jumps the thumb's centre to the pointer (the grab becomes 10: 80).
@Test @MainActor func theThumbFollowsTheGrabPointNotItsCentre() throws {
    let w = try rowsWindow()
    reveal(w)
    w.drag(from: pt(197, 2), to: pt(197, 12))
    #expect(off(w) == 100, "\(off(w))")
}

// MARK: - The track

/// **MN-BA 6** (`XS-X`, record 544). A held track press draws only the frames that page it: none between repeats, and none
/// once the thumb covers the pointer. The first repeat stays 0.35 s after the press and the next ones 0.05 s apart.
/// **Mutations:** `scrollThumbSession?.needsTicks` drawing each tick again; `setNeedsRedraw()` dropped from a repeat.
@Test @MainActor func aHeldTrackPressDrawsOnlyItsPages() throws {
    let w = try rowsWindow()
    reveal(w)
    press(w, 190, 150)
    let pressed = w.now
    var pages: [Double] = []
    var offset = off(w)
    for _ in 0..<300 {
        let drawn = w.framesDrawn
        w.advance(by: 0.01)
        let paged = off(w) != offset
        offset = off(w)
        #expect(w.framesDrawn - drawn == (paged ? 1 : 0), "at \(w.now - pressed): paged \(paged)")
        if paged { pages.append(w.now - pressed) }
    }
    #expect(offset == 1330 && pages.count == 6, "\(offset) \(pages)")
    let first = try #require(pages.first)
    #expect(first > 0.35 - 1e-9 && first < 0.37, "first repeat \(first)")
    for (a, b) in zip(pages, pages.dropFirst()) { #expect(b - a > 0.05 - 1e-9 && b - a < 0.061, "cadence \(b - a)") }
    #expect(w.platformWindow.displayLinkPauses.last == true, "nothing left to page: paused")
    release(w, 190, 150)
}

/// **XS-X (probe `TH4`).** A click in the track pages toward the pointer by the viewport less 10 (190 of 200), below the thumb
/// forward and above it back, and the thumb is not jumped. **Mutation:** the sign of the page flipped, or a plain click jumping.
@Test @MainActor func aTrackClickPagesTowardThePointerByOnePage() throws {
    let w = try rowsWindow()
    reveal(w)
    let page = ScrollChrome.trackPageStep(viewport: 200)
    #expect(page == 190)
    w.click(at: pt(190, 100))
    #expect(off(w) == page, "forward: \(off(w))")
    w.click(at: pt(190, 5))
    #expect(off(w) == 0, "back: \(off(w))")
    w.click(at: pt(190, 100))
    w.click(at: pt(190, 150))
    #expect(off(w) == 2 * page, "each click is one page: \(off(w))")
}

/// **XS-X (probe `TH6`, the cadence is a human check `SCRT3`).** A held press pages again until the thumb covers the pointer, then
/// stops: seven pages bring the thumb (133 ... 153) over a pointer at 150, and 2 more seconds of hold add nothing.
/// **Mutation:** no stop (the content runs to its end, 1800), or no repeat (190).
@Test @MainActor func holdingATrackPressPagesAgainUntilTheThumbReachesThePointer() throws {
    let w = try rowsWindow()
    reveal(w)
    press(w, 190, 150)
    #expect(off(w) == 190)
    for _ in 0..<80 { w.advance(by: 0.05) }
    #expect(off(w) == 1330, "\(off(w))")
    for _ in 0..<40 {
        w.advance(by: 0.05)
        #expect(off(w) == 1330, "the thumb covers the pointer: \(off(w))")
    }
    release(w, 190, 150)
}

/// **XS-X (probe `TH5`).** Option-click in the track jumps the thumb's centre to the pointer (a thumb 20 long at 100 reads 900),
/// and the press carries on as a drag (to 130: 1200). **Mutation:** the modifier ignored (a page: 190).
@Test(.enabled(if: onMacOS, macOnly)) @MainActor func anOptionClickJumpsTheThumbCentreToThePointerAndKeepsDragging() throws {
    let w = try rowsWindow()
    reveal(w)
    press(w, 190, 100, [.option])
    #expect(off(w) == 900, "\(off(w))")
    drag(w, 190, 130, [.option])
    #expect(off(w) == 1200, "\(off(w))")
    release(w, 190, 130)
}

/// **XS-X (the system's setting).** With "Jump to the spot that's clicked" a plain click jumps and an Option-click pages (the
/// modifier inverts the setting). **Mutation:** the setting ignored (the plain click pages).
@Test(.enabled(if: onMacOS, macOnly)) @MainActor func theJumpSettingMakesAPlainClickJumpAndAnOptionClickPage() throws {
    let w = try rowsWindow(jump: true)
    reveal(w)
    w.click(at: pt(190, 100))
    #expect(off(w) == 900, "plain: \(off(w))")
    w.click(at: pt(190, 5), modifierFlags: [.option])
    #expect(off(w) == 710, "option pages back: \(off(w))")
}

/// **XS-X.** Off macOS there is no jump: a plain click, an Option (Alt) click, a Shift-click and a click with the setting stood in as on
/// all page toward the pointer by one page (190 of 200), and a press and drag from the track does not carry the thumb.
/// **Mutation:** the macOS rule compiled everywhere (the Option click and the setting jump to 900).
@Test(.enabled(if: !onMacOS, "the macOS arms are the two tests above")) @MainActor func offMacOSATrackPressAlwaysPages() throws {
    for (flags, jump) in [([], false), ([.option], false), ([.shift], false), ([], true)] as [(EventModifiers, Bool)] {
        let w = try rowsWindow(jump: jump)
        reveal(w)
        w.click(at: pt(190, 100), modifierFlags: flags)
        #expect(off(w) == 190, "modifiers \(flags.rawValue), setting \(jump): \(off(w))")
    }
}

// MARK: - The look of a held thumb

/// **XS-Y (probe `TH10`).** A thumb held by the pointer stays opaque for as long as it is held, even still for 3 seconds, and being
/// static it asks for no frames; once released it fades within a second.
/// **Mutation:** paint ignoring the phase (the thumb is gone at 3 s), or `noteActiveAnimation` while held.
@Test @MainActor func theThumbStaysOpaqueThroughAStillDragAndTheWindowIdles() async throws {
    let w = try rowsWindow()
    reveal(w)
    let alpha = try thumb(w).background.a   // the theme's own, at full strength
    press(w, 196, 10)
    w.advance(by: 3)
    w.window.setNeedsRedraw(); w.tick()   // a frame at 3 s: the thumb is painted as it is then
    let held = try thumb(w)
    #expect(held.bounds.size.width == 3 && held.bounds.size.height == 20 && held.background.a == alpha, "\(held.bounds) \(held.background.a)")
    #expect(!w.window.hasActiveAnimations, "a held thumb is static")
    try await w.runUntilIdle()
    release(w, 196, 10)
    #expect(thumbs(w).first?.bounds.size.width == 3, "released, it is the plain thumb, fading")
    w.advance(by: 1.1)
    #expect(thumbs(w).isEmpty, "gone within a second of the release")
}

// MARK: - Who takes the press

/// A scroller over one tappable slab, with the indicators as written.
@MainActor private func slab(_ visibility: ScrollIndicatorVisibility, taps: ThumbTaps) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollView {
                Color.gray.frame(width: Pixels(200), height: Pixels(2000)).onTapGesture { taps.runs += 1 }
            }.scrollIndicators(visibility).frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private final class ThumbTaps { var runs = 0 }

/// **XS-AA (probe `TH7`).** `.hidden` and `.never` have no scroller to press: an edge click reaches the content (a tap, no page) after
/// the facts were read, while `.automatic` pages. **Mutation:** the strip ignoring `indicator.hidden` (the click pages).
@Test @MainActor func aHiddenIndicatorHasNoThumbAndTheEdgePressReachesTheContent() throws {
    for visibility in [ScrollIndicatorVisibility.hidden, .never] {
        let taps = ThumbTaps()
        let w = try slab(visibility, taps: taps)
        reveal(w)
        let lookups = w.window.scrollThumbLookups
        w.click(at: pt(197, 100))
        #expect(taps.runs == 1, "\(visibility): the content took the click")
        #expect(off(w) == 0, "\(visibility): nothing paged")
        #expect(w.window.scrollThumbLookups > lookups, "\(visibility): the press looked, and read that the indicator is hidden")
    }
    let taps = ThumbTaps()
    let w = try slab(.automatic, taps: taps)
    reveal(w)
    w.click(at: pt(197, 100))
    #expect(taps.runs == 0 && (off(w)) == 190, "the separating arm: automatic pages (\(taps.runs), \(off(w)))")
}

/// **XS-AA (probe `TH8`).** A faded overlay scroller passes the click to the content: 2 seconds after the wheel the same edge press
/// taps the content and does not page. **Mutation:** the liveness test removed (it pages).
@Test @MainActor func aPressOnAFadedThumbThePointerDidNotHoverReachesTheContent() throws {
    let taps = ThumbTaps()
    let w = try slab(.automatic, taps: taps)
    reveal(w)
    w.advance(by: 2)
    w.click(at: pt(197, 100))
    #expect(taps.runs == 1 && (off(w)) == 0, "faded: tapped \(taps.runs), offset \(off(w))")
}

/// **XS-W (probe `TH11`).** A thumb press changes no focus, runs nothing under it and makes the scroller the active element: a
/// focused field elsewhere stays focused, the tap under the thumb does not run, `active` is the scroller.
/// **Mutation:** the stage moved after `focusOnPress` (the focus clears) or after the gestures (the tap runs).
@Test @MainActor func aThumbPressChangesNoFocusAndPressesNothingBeneath() throws {
    let taps = ThumbTaps()
    let text = ThumbText()
    let w = try harnessWindow(size: sz(200, 240)) {
        VStack(spacing: Pixels(0)) {
            TextField("name", text: Binding(get: { text.value }, set: { text.value = $0 })).frame(width: Pixels(200), height: Pixels(40))
            ScrollView {
                Color.gray.frame(width: Pixels(200), height: Pixels(2000)).onTapGesture { taps.runs += 1 }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    w.click(at: pt(50, 20))
    let focused = try #require(w.window.focusedElement, "the field took focus")
    reveal(w, at: pt(100, 150))
    #expect(press(w, 196, 50), "the thumb took the press")
    let scroller = try scrollerRegion(w).id
    #expect(w.window.active == scroller, "the scroller is the active element")
    release(w, 196, 50)
    #expect(w.window.focusedElement == focused, "focus unchanged")
    #expect(taps.runs == 0, "the tap under the thumb did not run")
}

@MainActor private final class ThumbText { var value = "" }

// MARK: - Nesting, axes, direction, margins

/// A 200 x 200 outer scroller (1000 of content: an inner scroller 100 tall over 1000 of rows, then 900 of filler).
@MainActor private func nested() throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollView {
                VStack(spacing: Pixels(0)) {
                    ScrollView {
                        VStack(spacing: Pixels(0)) { ForEach(0..<50, id: \.self) { i in Text("inner \(i)").frame(width: Pixels(200), height: Pixels(20)) } }
                    }.frame(width: Pixels(200), height: Pixels(100))
                    Color.gray.frame(width: Pixels(200), height: Pixels(900))
                }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w, at: pt(100, 150))   // the outer's
    reveal(w, at: pt(100, 50))    // the inner's
    return w
}

/// **XS-W.** Of two scrollers whose strips meet, the inner one's thumb is taken inside it and the outer one's outside it: at the top
/// the inner thumb (20 long, 80 of travel) is dragged 30 for 337.5 of its 900 (338 on the pixel grid) and the outer one stays;
/// below the inner scroller a click in the outer track pages the outer one only. **Mutation:** outermost first (the outer thumb takes
/// the drag: 150).
@Test @MainActor func aNestedScrollersOwnThumbWinsInsideItAndTheOuterOneOutside() throws {
    let w = try nested()
    let outer = try scrollerRegion(w, 0).id
    let inner = try scrollerRegion(w, 1).id
    w.drag(from: pt(196, 10), to: pt(196, 40))
    func state(_ id: GlobalElementID) -> Double { w.window.stateTable.stored(id, as: ScrollState.self)?.offset ?? -1 }
    #expect(state(inner) == 338, "inner \(state(inner))")
    #expect(state(outer) == 0, "outer \(state(outer))")
    w.click(at: pt(190, 150))
    #expect(state(outer) == 190, "outer paged: \(state(outer))")
    #expect(state(inner) == 338, "inner unmoved: \(state(inner))")
}

/// A 100 x 100 two-axis scroller over 300 x 400: the vertical thumb 23 long over a track of 92 (x 95 ... 98), the horizontal one
/// 30.67 long over 92 (y 95 ... 98), the corner shared.
@MainActor private func twoAxis(rtl: Bool = false) throws -> TestWindow {
    let w = try harnessWindow(size: sz(100, 100)) {
        ScrollView([.horizontal, .vertical]) {
            Color.gray.frame(width: Pixels(300), height: Pixels(400))
        }.frame(width: Pixels(100), height: Pixels(100), alignment: .topLeading).environment(\.layoutDirection, rtl ? LayoutDirection.rightToLeft : LayoutDirection.leftToRight)
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w, at: pt(50, 50))
    return w
}

/// **XS-W, `XS-D`.** Each thumb of a two-axis scroller drags its own axis (the vertical 10 of 69 of travel for 300: 43; the
/// horizontal 20 of 61.33 for 200: 65), and the shared corner takes nothing. **Mutation:** the axis slot swapped, or the corner
/// inset dropped from the hit geometry (the corner press is taken).
@Test @MainActor func aTwoAxisScrollerDragsEachThumbOnItsAxisAndNothingInTheCorner() throws {
    let w = try twoAxis()
    w.drag(from: pt(96, 10), to: pt(96, 20))
    let state = try scrollState(w)
    #expect(state.offset == 43 && state.cross.offset == 0, "vertical: \(state.offset) \(state.cross.offset)")
    w.drag(from: pt(10, 96), to: pt(30, 96))
    let after = try scrollState(w)
    #expect(after.offset == 43 && after.cross.offset == 65, "horizontal: \(after.offset) \(after.cross.offset)")
    let corner = try twoAxis()
    #expect(!press(corner, 96, 96), "the corner is nobody's")
    #expect(corner.window.scrollThumbSession == nil)
}

/// **XS-W, `LD-E`.** A right-to-left horizontal scroller's thumb travels from the right and its offset is logical: dragging the thumb
/// left by 45 reads 450. **Mutation:** `mirrored` ignored at input (the press at 190 is not on the thumb).
@Test @MainActor func aRightToLeftHorizontalThumbDragsTheLogicalOffset() throws {
    let w = try harnessWindow(size: sz(200, 30)) {
        ScrollView(.horizontal) { Color.gray.frame(width: Pixels(2000), height: Pixels(30)) }
            .frame(width: Pixels(200), height: Pixels(30))
            .environment(\.layoutDirection, LayoutDirection.rightToLeft)
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w, at: pt(100, 10))
    #expect(thumbs(w).first?.bounds.origin.x == 180, "the thumb starts at the right end: \(String(describing: thumbs(w).first?.bounds))")
    w.drag(from: pt(190, 26), to: pt(145, 26))
    #expect(off(w) == 450, "\(off(w))")
}

/// **XS-W (probe `TH2`, `XS-T`).** The thumb has a floor of 20: on a million points of content it is 20 and its whole travel reaches
/// the maximum exactly (999,800), where the unfloored length would read short. **Mutation:** the mapping using the unfloored length.
@Test @MainActor func theMinimumThumbOnALongDocumentMapsTheWholeTrack() throws {
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView { Color.gray.frame(width: Pixels(200), height: Pixels(1_000_000)) }.frame(width: Pixels(200), height: Pixels(200))
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w)
    #expect(thumbs(w).first?.bounds.size.height == 20)
    w.drag(from: pt(196, 10), to: pt(196, 190))
    #expect(off(w) == 999_800, "\(off(w))")
    w.drag(from: pt(196, 190), to: pt(196, 100))
    #expect(off(w) == 499_900, "half the travel is half the content: \(off(w))")
}

@MainActor private final class ThumbRows { var count = 100; var show = true }

/// **XS-W.** Each drag event maps through the newest geometry: when rows are appended between events the thumb under the pointer
/// is where the pointer left it in the new, longer content (start 60 of 180 travel, 4000 of content: 1267 on the pixel grid).
/// **Mutation:** the ratio captured at the press (the thumb lands at 28).
@Test @MainActor func contentThatGrowsDuringADragKeepsTheThumbUnderThePointer() throws {
    let model = ThumbRows()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollView {
                VStack(spacing: Pixels(0)) { ForEach(0..<model.count, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w)
    press(w, 196, 10)
    drag(w, 196, 60)
    #expect(off(w) == 500, "\(off(w))")
    model.count = 200
    w.window.setNeedsRedraw(); w.tick()
    drag(w, 196, 70)
    let region = try scrollerRegion(w)
    let geometry = try #require(w.window.scrollThumbTarget(at: pt(196, 70), now: w.now)).geometry
    #expect(region.scrollContent.height.value == 4000)
    #expect(abs(geometry.thumbStart - 60) < 0.2, "the thumb's start is the pointer less the grab: \(geometry.thumbStart)")
    release(w, 196, 70)
}

/// **XS-W.** A drag whose scroller left the frame ends: the next event claims nothing and writes no state for the id that is gone.
/// **Mutation:** the session not ended (the drag claims the event).
@Test @MainActor func theScrollerLeavingTheFrameEndsTheDrag() throws {
    let model = ThumbRows()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            if model.show {
                ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<100, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } } }.frame(width: Pixels(200), height: Pixels(200))
            }
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w)
    press(w, 196, 10)
    #expect(w.window.scrollThumbSession != nil)
    model.show = false
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let writes = w.window.stateTable.writeCount
    #expect(!w.send(.mouseDragged(event(w, 196, 60))), "nothing to drag")
    #expect(w.window.scrollThumbSession == nil)
    #expect(w.window.stateTable.writeCount == writes, "no state written for the id that is gone")
}

/// **CMG-C, `XS-Z`.** The indicator margins move the strip with the thumb: a trailing margin of 4 puts the strip at 179 ... 196 (a
/// press at 198 is the content's, at 180 the thumb's), and the along margins shorten the track. **Mutation:** `indicator` not stored
/// or not read (the default strip 183 ... 200 takes 198 and misses 180).
@Test @MainActor func theIndicatorMarginsMoveTheZoneWithTheThumb() throws {
    let taps = ThumbTaps()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollView { Color.gray.frame(width: Pixels(200), height: Pixels(2000)).onTapGesture { taps.runs += 1 } }
                .contentMargins(.trailing, Pixels(4), for: .scrollIndicators)
                .contentMargins(.vertical, Pixels(20), for: .scrollIndicators).frame(width: Pixels(200), height: Pixels(200))
        }
    }
    w.window.testingScrollerJumpsOnTrackClick = false
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    reveal(w)
    let painted = try thumb(w).bounds
    #expect(painted.origin.x == 191 && painted.origin.y == 20, "\(painted)")
    w.click(at: pt(198, 100))
    #expect(taps.runs == 1 && (off(w)) == 0, "outside the moved strip it is the content's: \(taps.runs) \(off(w))")
    w.drag(from: pt(180, 30), to: pt(180, 50))
    #expect(off(w) > 0, "inside it the thumb takes it: \(off(w))")
}

/// **XS-Z.** What a press finds is what paint filled: for one axis, two axes (the corner inset), margins and right-to-left, the
/// painted thumb rect is the geometry the strip lookup returns at its centre. **Mutation:** a second copy of the formula in the input
/// code (the input leaving out the corner inset: the two-axis rects differ).
@Test @MainActor func thePaintedThumbIsTheThumbAPressFinds() throws {
    func check(_ w: TestWindow, _ label: String) throws {
        let found = thumbs(w)
        #expect(!found.isEmpty, "\(label): a thumb is painted")
        for painted in found {
            let centre = pt(painted.bounds.origin.x + painted.bounds.size.width / 2, painted.bounds.origin.y + painted.bounds.size.height / 2)
            let hit = try #require(w.window.scrollThumbTarget(at: centre, now: w.now), "\(label): found at \(centre)")
            let rect = hit.geometry.rect
            #expect(abs(rect.origin.x.value - painted.bounds.origin.x) < 0.01 && abs(rect.origin.y.value - painted.bounds.origin.y) < 0.01
                    && abs(rect.size.width.value - painted.bounds.size.width) < 0.01 && abs(rect.size.height.value - painted.bounds.size.height) < 0.01,
                    "\(label): painted \(painted.bounds) geometry \(rect)")
        }
    }
    let one = try rowsWindow()
    one.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -300)
    try check(one, "one axis")
    let both = try twoAxis()
    both.scroll(at: pt(50, 50), byDeltaX: -30, deltaY: 0)
    both.scroll(at: pt(50, 50), byDeltaX: 0, deltaY: -70)
    #expect(thumbs(both).count == 2)
    try check(both, "two axes")
    let margins = try harnessWindow(size: sz(200, 200)) {
        ScrollView { Color.gray.frame(width: Pixels(200), height: Pixels(1000)) }
            .contentMargins(.trailing, Pixels(4), for: .scrollIndicators).contentMargins(.vertical, Pixels(12), for: .scrollIndicators)
            .frame(width: Pixels(200), height: Pixels(200))
    }
    margins.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -150)
    try check(margins, "margins")
    let rtl = try harnessWindow(size: sz(200, 30)) {
        ScrollView(.horizontal) { Color.gray.frame(width: Pixels(2000), height: Pixels(30)) }
            .frame(width: Pixels(200), height: Pixels(30))
            .environment(\.layoutDirection, LayoutDirection.rightToLeft)
    }
    rtl.scroll(at: pt(100, 10), byDeltaX: 200, deltaY: 0)
    try check(rtl, "right to left")
}

/// A custom scroll region: `PrepaintPass.registerScrollRegion` (public), nothing the framework paints a thumb for.
private struct ThumbCustomScroller: Element, StyledElement {
    var style = Style()
    var decoration = Decoration()
    var elementID: ElementID?
    var handlers: Handlers = Handlers()
    func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, LayoutNodeID) {
        let node = pass.frame.requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: 200, height: 200)) }
        return (node, node)
    }
    func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutNodeID, pass: inout PrepaintPass) {
        pass.registerScrollRegion(bounds, id: id, axis: .vertical)
        // A slot with a stamp: were the region a thumb, it would be live.
        pass.withState(id, initial: ScrollState(offset: 0, lastScrollTime: 0, viewportExtent: 200)) { _ in }
    }
    func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutNodeID, prepaint: inout Void, pass: inout PaintPass) {}
}

/// **XS-Z.** A custom scroll region has no thumb: the public registration records no content, so no strip is found and an edge
/// press is the content's. **Mutation:** the public registration records a content size (`Frame.registerScrollRegion(_:id:axis:)`
/// passing twice the viewport).
@Test @MainActor func aCustomScrollRegionHasNoThumb() throws {
    let w = try harnessWindow(size: sz(200, 200)) { ThumbCustomScroller() }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.window.lastHitboxes.contains { $0.scroll != nil }, "the custom scroller registered a region")
    #expect(w.window.lastHitboxes.allSatisfy { $0.scrollContent == noContent })
    #expect(w.window.scrollThumbTarget(at: pt(197, 100), now: 0.1) == nil)
    #expect(!press(w, 197, 100), "the press is nobody's")
}

// MARK: - The scroll position binding

@MainActor private final class ThumbPosition {
    var id: Int?
    var writes = 0
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

/// **SP-P (record 452) and XS-W.** A thumb drag and a track page reach a bound `scrollPosition` through the committed offset: one write
/// for each frame that changed the id, none after the drag settles, and the page reports its row once, for a plain `ScrollView` and
/// a `ProposalScrollView` alike. **Mutation:** the thumb writing a field other than `ScrollState.offset` (the binding stays where it
/// was), or `setNeedsRedraw` dropped from the stage.
@Test @MainActor func aThumbDragAndATrackPageUpdateTheBoundScrollPosition() throws {
    for proposal in [false, true] {
        let box = ThumbPosition()
        let binding = box.binding
        let w = try harnessWindow(size: sz(200, 200)) {
            VStack(spacing: Pixels(0)) {
                if proposal {
                    ProposalScrollView {
                        VStack(spacing: Pixels(0)) {
                            ForEach(0..<400) { index in ProposalText("row \(index)").frame(width: Pixels(200), height: Pixels(20)) }
                        }.scrollTargetLayout()
                    }.scrollPosition(id: binding)
                } else {
                    ScrollView {
                        VStack(spacing: Pixels(0)) {
                            ForEach(0..<400, id: \.self) { index in Text("row \(index)").frame(width: Pixels(200), height: Pixels(20)) }
                        }.scrollTargetLayout()
                    }.scrollPosition(id: binding).frame(width: Pixels(200), height: Pixels(200))
                }
            }
        }
        w.window.testingScrollerJumpsOnTrackClick = false
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        let label = proposal ? "proposal" : "plain"
        reveal(w)
        let writes0 = box.writes
        press(w, 196, 10)
        var changes = 0, last = box.id
        for y in stride(from: Float(10), through: 60, by: 10) {
            drag(w, 196, y)
            if box.id != last { changes += 1; last = box.id }
        }
        release(w, 196, 60)
        // 50 of 180 travel over 7800 scrollable: 2166.7, which is 2167 on the pixel grid and nearest row 108.
        #expect(off(w) == 2167, "\(label): \(off(w))")
        #expect(box.id == 108, "\(label): the binding follows the committed offset: \(String(describing: box.id))")
        #expect(changes == 5 && box.writes - writes0 == changes, "\(label): one write for each frame the id changed: \(box.writes - writes0) / \(changes)")
        let writes = box.writes
        for _ in 0..<20 { w.tick() }
        #expect(box.writes == writes, "\(label): settled, nothing is written")
        w.click(at: pt(190, 150))
        #expect(off(w) == 2357, "\(label): a page of 190: \(off(w))")
        #expect(box.writes == writes + 1 && box.id == 118, "\(label): a page reports its row once: \(box.writes - writes) \(String(describing: box.id))")
    }
}
