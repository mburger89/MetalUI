@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 521 (`UV-D`): `Window.handleAccessibilityScroll` reveals a node and pages a scroller for a touch accessibility client.
// Counts and offsets, never time. Each window has an accessibility client, so the tree is published every frame.

@MainActor private func settle(_ w: TestWindow, frames: Int = 3) { for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() } }

private let activeClient = HeadlessPlatformWindow.Options(accessibilityClientActive: true)

/// The stored offset of the `index`th scroller (primary slot, or the cross slot).
@MainActor private func offset(_ w: TestWindow, axis: ScrollAxis = .vertical, scroller index: Int = 0) throws -> Double {
    let boxes = w.window.lastHitboxes.filter { $0.scroll != nil && $0.scrollContent.height.value + $0.scrollContent.width.value > 0 }
    let box = try #require(boxes.dropFirst(index).first, "a scroller registered")
    let state = try #require(w.window.stateTable.peek(box.id, as: ScrollState.self))
    return axis == box.scroll ? state.offset : state.cross.offset
}

@MainActor private func node(_ w: TestWindow, _ label: String) throws -> AccessibilityNodeID { try w.element(label: label).id }

@MainActor @discardableResult private func reveal(_ w: TestWindow, _ label: String) throws -> AccessibilityScrollStatus? {
    let status = w.window.handleAccessibilityScroll(.reveal(try node(w, label)))
    settle(w)
    return status
}

private struct SlabItem: Identifiable { let id: Int }
private struct OutlineSlab: Identifiable { let id: Int; var kids: [OutlineSlab]? { nil } }

/// A labelled node that fills its frame, so its geometry is the frame and not a glyph box.
@MainActor private func slab(_ label: String, _ width: Float, _ height: Float) -> some Element {
    Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(width), height: Pixels(height)).accessibilityLabel(label)
}

@MainActor private func rows(count: Int, height: Float = 44, width: Float = 200) -> some ElementGroup {
    ForEach(Array(0..<count), id: \.self) { i in slab("row \(i)", width, height) }
}

/// Forty 44-point rows in a 200 x 400 `ScrollView`.
@MainActor private func columnWindow(options: HeadlessPlatformWindow.Options = activeClient) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400), options: options) {
        ScrollView { VStack(spacing: Pixels(0)) { rows(count: 40) } }.frame(width: Pixels(200), height: Pixels(400))
    }
    settle(w)
    return w
}

/// **A reveal scrolls only for a node wholly beyond an edge, and then with 150 to spare** (`UV-D`, measured): in a 400 point viewport row 9
/// (396 to 440) is partly inside and moves nothing, row 10 (440 to 484) gives 484 - 400 + 150 = 234, row 0 then goes to 0 (clamped).
/// Mutations: scroll for a partly visible row (row 9 moves); no slack (row 10 gives 84).
@Test @MainActor func aRevealScrollsOnlyForANodeBeyondTheEdgeAndWithRoomToSpare() throws {
    let w = try columnWindow()
    #expect(try offset(w) == 0)
    #expect(try reveal(w, "row 9") == nil, "partly inside")
    #expect(try reveal(w, "row 5") == nil, "inside")
    #expect(try offset(w) == 0)
    let status = try reveal(w, "row 10")
    #expect(try offset(w) == 234)
    #expect(status == AccessibilityScrollStatus(offset: 234, viewport: 400, content: 1760))
    try reveal(w, "row 0")
    #expect(try offset(w) == 0)
}

/// **A lazy list keeps going** (`UV-D`, V11): from row 0, revealing the next row again and again reaches every row of 200, in order, in a
/// `LazyVStack`, a `List` and an outline `List`. Mutation: the published-parent walk skipped.
@Test @MainActor func revealingTheLastRealisedRowRealisesMore() throws {
    let lazy = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ScrollView { LazyVStack(spacing: Pixels(0)) { rows(count: 200) } }.frame(width: Pixels(200), height: Pixels(400))
    }
    let list = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ProposalScrollView { List((0..<200).map { SlabItem(id: $0) }, rowHeight: Pixels(44)) { slab("row \($0.id)", 200, 44) } }
            .frame(width: Pixels(200), height: Pixels(400))
    }
    let outline = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ProposalScrollView { List((0..<200).map { OutlineSlab(id: $0) }, children: \.kids) { slab("row \($0.id)", 200, 44) } }
            .frame(width: Pixels(200), height: Pixels(400))
    }
    for (name, w) in [("lazy", lazy), ("list", list), ("outline", outline)] {
        settle(w, frames: 12)
        var last = -1.0
        for i in 1..<200 {
            let present = (try? node(w, "row \(i)")) != nil
            #expect(present, "\(name): row \(i) is realised after revealing row \(i - 1)")
            guard present else { break }
            try reveal(w, "row \(i)")
            let now = try offset(w)
            #expect(now >= last, "\(name): row \(i) moved forward")
            last = now
        }
        #expect(last > 150 * 20, "\(name): the walk reached the end (\(last))")
    }
}

/// **A row taller than the viewport shows its far edge 150 inside** (`UV-D`, measured). Mutation: it aligns the near edge.
@Test @MainActor func aRowTallerThanTheViewportShowsItsFarEdge() throws {
    let w = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(500))
                slab("tall", 200, 600)
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(300))
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
    settle(w)
    try reveal(w, "tall")
    #expect(try offset(w) == 850, "1100 - 400 + 150")
}

/// **Right-to-left reveals the right way** (`UV-D`): a horizontal scroller's logical offset runs from the right edge, so an item at the far
/// left grows it. Mutation: the mirrored sign dropped (the offset stays 0).
@Test @MainActor func aRightToLeftRowRevealsTheRightWay() throws {
    let w = try harnessWindow(size: sz(300, 100), options: activeClient) {
        ScrollView(.horizontal) {
            HStack(spacing: Pixels(0)) {
                ForEach(Array(0..<20), id: \.self) { i in slab("item \(i)", 100, 100) }
            }
        }.frame(width: Pixels(300), height: Pixels(100)).environment(\.layoutDirection, LayoutDirection.rightToLeft)
    }
    settle(w)
    #expect(try offset(w, axis: .horizontal) == 0)
    try reveal(w, "item 5")
    #expect(try offset(w, axis: .horizontal) == 450, "item 5 is 300 to 200 left of the edge, 150 to spare")
}

/// **A scaled scroller reveals in its own points** (`UV-D`): at scale 2 row 10 is still 440 to 484 in the scroller's layout. Mutation: window points
/// are used (the offset is 468).
@Test @MainActor func aScaledScrollerRevealsInItsOwnPoints() throws {
    let w = try harnessWindow(size: sz(400, 1200), options: activeClient) {
        ScrollView { VStack(spacing: Pixels(0)) { rows(count: 40) } }.frame(width: Pixels(200), height: Pixels(400))
            .scaleEffect(2, anchor: .topLeading)
    }
    settle(w)
    try reveal(w, "row 10")
    #expect(try offset(w) == 234)
}

/// **Nested scrollers each move what is left** (`UV-D`): a horizontal strip below the fold moves the page by its bottom and the strip by its item.
@Test @MainActor func nestedScrollersEachMoveWhatIsLeft() throws {
    let w = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(600))
                ScrollView(.horizontal) {
                    HStack(spacing: Pixels(0)) {
                        ForEach(Array(0..<10), id: \.self) { i in slab("cell \(i)", 100, 50) }
                    }
                }.frame(width: Pixels(200), height: Pixels(50))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(600))
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
    settle(w)
    try reveal(w, "cell 6")
    let boxes = w.window.lastHitboxes.filter { $0.scroll != nil && $0.scrollContent.width.value + $0.scrollContent.height.value > 0 }
    let page = try #require(boxes.first { $0.scroll == .vertical })
    let strip = try #require(boxes.first { $0.scroll == .horizontal })
    #expect(try #require(w.window.stateTable.peek(page.id, as: ScrollState.self)).offset == 400, "the strip (600 to 650) is beyond 400 by 250 and 150 to spare")
    #expect(try #require(w.window.stateTable.peek(strip.id, as: ScrollState.self)).offset == 650, "item 6 (600 to 700) is beyond 200 by 500 and 150 to spare")
}

/// **A popover's content does not scroll the page under it** (`UV-D`): its node lies on another layer. Mutation: the layer test dropped.
@Test @MainActor func aPopoversContentDoesNotScrollThePageUnderIt() throws {
    var shown = true
    let w = try harnessWindow(size: sz(300, 800), options: activeClient) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(20))
                Text("anchor").frame(width: Pixels(100), height: Pixels(40))
                    .popover(isPresented: Binding(get: { shown }, set: { shown = $0 })) {
                        slab("inside", 120, 200)
                    }
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(800))
            }
        }.frame(width: Pixels(300), height: Pixels(100)).frame(width: Pixels(300), height: Pixels(800), alignment: .top)
    }
    settle(w)
    let inside = try node(w, "inside")
    let geometry = try #require(w.window.accessibility.lastPublished.geometry[inside])
    #expect(geometry.layer > 0, "the popover is on its own layer")
    #expect(geometry.frame.maxY.value > 100, "it reaches below the page's viewport, which would scroll the page: \(geometry.frame)")
    #expect(w.window.handleAccessibilityScroll(.reveal(inside)) == nil)
    settle(w)
    #expect(try offset(w) == 0)
    _ = shown
}

/// **The safe area is not visible** (`UV-D`): in a 434 point window with a bottom inset of 34 the viewport shows 0 to 400, so row 10 (about 420 to 462)
/// is wholly beyond it and is revealed (its bottom - 400 + 150); without the cut it would be partly inside 434 and stay. Mutation: the cut dropped.
@Test @MainActor func theSafeAreaIsNotCountedAsVisible() throws {
    let w = try harnessWindow(size: sz(200, 434), options: activeClient) {
        VStack(spacing: Pixels(0)) {
            ScrollView { VStack(spacing: Pixels(0)) { rows(count: 40, height: 42) } }.frame(width: Pixels(200), height: Pixels(434))
        }.ignoresSafeArea().frame(width: Pixels(200), height: Pixels(434))
    }
    w.platformWindow.simulateSafeAreaInsets(Edges(top: Pixels(0), right: Pixels(0), bottom: Pixels(34), left: Pixels(0)))
    settle(w)
    let frame = try #require(w.window.accessibility.lastPublished.geometry[try node(w, "row 10")]).frame
    #expect(frame.minY.value > 400 && frame.minY.value < 434, "row 10 is under the inset: \(frame)")
    #expect(try reveal(w, "row 10") != nil)
    let moved = try offset(w)
    #expect(moved == Double(frame.maxY.value) - 400 + 150, "got \(moved)")
}

/// **A page moves by the viewport and stops at the end** (`UV-D`, measured: no overlap): 400 of 1000 gives 400, then 600, then nothing; `above` at 0 is nothing; an inner
/// scroller at its end passes the page to the outer one; with no node the scroller at the window's centre moves. Mutation: no clamp.
@Test @MainActor func aPageMovesByTheStepAndStopsAtTheEnd() throws {
    let w = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ScrollView { VStack(spacing: Pixels(0)) { rows(count: 25, height: 40) } }.frame(width: Pixels(200), height: Pixels(400))
    }
    settle(w)
    #expect(w.window.handleAccessibilityScroll(.page(nil, .above)) == nil)
    var status = w.window.handleAccessibilityScroll(.page(nil, .below))
    settle(w)
    #expect(try offset(w) == 400)
    #expect(status == AccessibilityScrollStatus(offset: 400, viewport: 400, content: 1000))
    status = w.window.handleAccessibilityScroll(.page(nil, .below))
    settle(w)
    #expect(try offset(w) == 600, "clamped to the end")
    #expect(status?.offset == 600, "the answer is the clamped offset")
    #expect(status?.page == 3 && status?.pageCount == 3)
    #expect(w.window.handleAccessibilityScroll(.page(nil, .below)) == nil)
    #expect(w.window.handleAccessibilityScroll(.page(try node(w, "row 20"), .below)) == nil)
    #expect(w.window.handleAccessibilityScroll(.page(try node(w, "row 20"), .above)) != nil)
    settle(w)
    #expect(try offset(w) == 200)
}

@Test @MainActor func anInnerScrollerAtItsEndPassesThePageToTheOuterOne() throws {
    let w = try harnessWindow(size: sz(200, 400), options: activeClient) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ScrollView { VStack(spacing: Pixels(0)) { rows(count: 10, height: 40) } }.frame(width: Pixels(200), height: Pixels(200))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(800))
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
    settle(w)
    let inner = try node(w, "row 3")
    #expect(w.window.handleAccessibilityScroll(.page(inner, .below)) != nil)
    settle(w)
    #expect(try offset(w, scroller: 1) == 200, "the inner scroller (200 of 400) moved by its viewport, to its end")
    #expect(try offset(w, scroller: 0) == 0)
    #expect(w.window.handleAccessibilityScroll(.page(inner, .below)) != nil)
    settle(w)
    #expect(try offset(w, scroller: 0) == 400, "the inner scroller is at its end, so the page goes to the outer")
}

/// **A page reports its phases and ends a coast** (`UV-D`): interacting, then idle a tenth of a second later; a bound `scrollPosition(id:)`
/// follows. Mutation: the coast and the phase are not yielded (no `interacting`).
@MainActor private final class PhaseLog { var text: [String] = [] }
@MainActor private final class IDBox { var id: Int?
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0 }) } }

@Test @MainActor func aPageEndsACoastAndReportsItsPhases() throws {
    let log = PhaseLog(), position = IDBox()
    let binding = position.binding
    let w = try harnessWindow(size: sz(200, 200), options: activeClient) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ForEach(0..<100, id: \.self) { i in slab("row \(i)", 200, 20) }
            }.scrollTargetLayout()
        }.scrollPosition(id: binding, anchor: .top).onScrollPhaseChange { log.text.append("\($0)->\($1)") }
            .frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    #expect(w.window.handleAccessibilityScroll(.page(nil, .below)) != nil)
    settle(w)
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    #expect(position.id == 10, "200 points is row 10 at the top, got \(String(describing: position.id))")
    w.advance(by: 0.2)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **Escape closes a menu, a popover and a sheet, and an unhandled one answers false** (`UV-D` 7.3): the platform sends it through `onInput`.
@Test @MainActor func escapeClosesAPopoverAndASheetAndAnUnhandledOneAnswersFalse() throws {
    var popover = true, sheet = false
    let w = try harnessWindow(size: sz(300, 300), options: activeClient) {
        VStack(spacing: Pixels(0)) { Text("page").frame(width: Pixels(300), height: Pixels(300)) }
            .popover(isPresented: Binding(get: { popover }, set: { popover = $0 })) { Text("p").frame(width: Pixels(80), height: Pixels(40)) }
            .sheet(isPresented: Binding(get: { sheet }, set: { sheet = $0 })) { Text("s").frame(width: Pixels(100), height: Pixels(60)) }
    }
    settle(w)
    let escape = KeyEvent(charactersIgnoringModifiers: String(KeyEquivalent.escape.character),
                          characters: String(KeyEquivalent.escape.character), modifiers: [], timestamp: 1)
    #expect(w.send(.keyDown(escape)))
    _ = w.send(.keyUp(escape))
    settle(w)
    #expect(!popover, "Escape closed the popover")
    sheet = true
    settle(w)
    #expect(w.send(.keyDown(escape)))
    settle(w)
    #expect(!sheet, "Escape closed the sheet")
    #expect(!w.send(.keyDown(escape)), "nothing is open, so nothing handled it")
}
