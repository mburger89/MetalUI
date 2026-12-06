import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 460 (`SP-R`): reporting a scroller's phase costs nothing until the app asks for it, and little then. The numbers in the first
// test are master `6ba5b973`'s (the same constants as `ScrollThumbCostTests`, whose fixture this is: an eager 30-row `ScrollView` in
// 200 x 200, settled by six redrawn frames, a debug build, `--build-system native`, the harness text system): 61 element requests for an
// idle frame and for a wheel step, 6625 allocations for the idle frame and 7011 for the second wheel step of -40.

private let masterElementRequests = 61
private let masterIdleAllocations = 6625
private let masterWheelAllocations = 7011

/// Counts the changes without a capture, so the modifier's closure allocates nothing when a frame builds it.
nonisolated(unsafe) private var phaseChanges = 0

@MainActor private func costWindow(reporting: Bool, framed: Bool = false) throws -> TestWindow {
    switch (reporting, framed) {
    case (true, false):
        return try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(height: Pixels(20)) } } }
                .onScrollPhaseChange { _, _ in phaseChanges += 1 }
        }
    case (false, false):
        return try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(height: Pixels(20)) } } }
        }
    case (true, true):
        return try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } } }
                .onScrollPhaseChange { _, _ in phaseChanges += 1 }.frame(width: Pixels(200), height: Pixels(200))
        }
    case (false, true):
        return try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } } }
                .frame(width: Pixels(200), height: Pixels(200))
        }
    }
}

/// The idle frame and two wheel steps of the fixture: (requests, allocations) of each.
@MainActor private func measure(_ w: TestWindow) async throws -> (idle: (Int, Int), wheel1: (Int, Int), wheel2: (Int, Int))? {
    #if canImport(Darwin)
    try await w.runUntilIdle()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    w.window.setNeedsRedraw()
    let idle = try #require(countAllocations { w.tick() })
    let idleRequests = w.lastFrameWork.elementRequests
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    let first = try #require(countAllocations { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40) })
    let firstRequests = w.lastFrameWork.elementRequests
    let second = try #require(countAllocations { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40) })
    return ((idleRequests, idle), (firstRequests, first), (w.lastFrameWork.elementRequests, second))
    #else
    return nil
    #endif
}

/// **SP-R.** A scroller without the modifier costs master's element requests and allocations on an idle frame and a wheel step, and makes
/// no registry. **Mutation:** the registry made, or a lookup in a frame, for every scroller (the allocations rise), or a new field on
/// `ScrollState`, `Frame` or `Hitbox` (the stride 736 and the allocations move).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aScrollerWithoutTheModifierCostsWhatItCostOnMaster() async throws {
    #if canImport(Darwin)
    let w = try costWindow(reporting: false)
    let m = try #require(try await measure(w))
    print("SP cost: idle \(m.idle) wheel \(m.wheel1) \(m.wheel2)")
    #expect(m.idle.0 == masterElementRequests && m.wheel1.0 == masterElementRequests && m.wheel2.0 == masterElementRequests)
    #expect(m.idle.1 == masterIdleAllocations, "idle allocations \(m.idle.1)")
    // Master's `masterWheelAllocations` (7011); 6668 after `CM-K` (record 478: `Scene.finalize` merges its runs instead of sorting). Pinned down, never up.
    #expect(m.wheel2.1 <= 6_668 && m.wheel2.1 <= masterWheelAllocations, "wheel allocations \(m.wheel2.1)")
    #expect(MemoryLayout<Hitbox>.stride == 736)
    #expect(w.window.stateTable.scrollPhases == nil, "no registry")
    #endif
}

/// **SP-R.** With the modifier an idle frame costs the same element requests and allocations as without it (a steady frame reads and
/// writes nothing of the phase beyond one dictionary lookup), and a wheel step adds no element request. **Mutation:** the registration
/// allocating per frame (idle allocations differ), or an element request per registered scroller.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aScrollerWithTheModifierCostsTheSameIdleFrameAndNoMoreElementRequestsOnAWheelStep() async throws {
    #if canImport(Darwin)
    phaseChanges = 0
    let on = try costWindow(reporting: true), off = try costWindow(reporting: false)
    let a = try #require(try await measure(on)), b = try #require(try await measure(off))
    print("SP cost with the modifier: idle \(a.idle) wheel \(a.wheel1) \(a.wheel2); without: idle \(b.idle) wheel \(b.wheel1) \(b.wheel2)")
    #expect(a.idle == b.idle, "idle frame: \(a.idle) against \(b.idle)")
    #expect(a.wheel1.0 == b.wheel1.0 && a.wheel2.0 == b.wheel2.0, "wheel steps' requests: \(a.wheel1.0), \(a.wheel2.0) against \(b.wheel1.0), \(b.wheel2.0)")
    #expect(phaseChanges > 0, "the modifier reports")
    withExtendedLifetime((on, off)) {}
    #endif
}

/// **SP-R.** A thumb drag's frame with the modifier costs the element requests of one without, and the window holds one registry entry
/// for the scroller whatever frames are drawn. **Mutation:** the drag frame registering twice, or a redo from the delivery.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aThumbDragFrameWithTheModifierCostsTheRequestsOfOneWithout() async throws {
    #if canImport(Darwin)
    phaseChanges = 0
    func dragFrame(_ w: TestWindow) async throws -> (requests: Int, allocations: Int)? {
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        let at = w.now
        w.send(.mouseDown(MouseEvent(position: pt(197, 10), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: at)))
        w.tick()
        w.send(.mouseDragged(MouseEvent(position: pt(197, 20), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: at)))
        w.window.setNeedsRedraw()
        guard let allocations = countAllocations({ w.tick() }) else { return nil }
        let requests = w.lastFrameWork.elementRequests
        w.send(.mouseUp(MouseEvent(position: pt(197, 20), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: at)))
        w.tick()
        return (requests, allocations)
    }
    let on = try costWindow(reporting: true, framed: true), off = try costWindow(reporting: false, framed: true)
    let a = try #require(try await dragFrame(on)), b = try #require(try await dragFrame(off))
    print("SP cost of a drag frame with the modifier \(a), without \(b); entries \(on.window.stateTable.scrollPhases?.entries.count ?? -1)")
    #expect(a.requests == b.requests, "\(a) against \(b)")
    #expect(a.allocations == b.allocations, "\(a) against \(b)")
    #expect(on.window.stateTable.scrollPhases?.entries.count == 1)
    withExtendedLifetime((on, off)) {}
    #endif
}

/// **SP-R.** Waiting on a deadline draws no frame. With `.scrollIndicators(.hidden)` (no fade to draw frames anyway), a notch from the event
/// through the idle transition draws the frames and element requests the same notch draws without the modifier, and only the delivery of its two actions in allocations. **Mutation:**
/// the deadline in `awaitsATimer` again (a frame per tick until it runs out: about six more frames), or the early return in
/// `drawFrameIfNeeded` removed (the link never pauses, and the frames count differs).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aPendingDeadlineDrawsNoFrameFromTheNotchThroughTheIdleTransition() async throws {
    #if canImport(Darwin)
    phaseChanges = 0
    func hidden(reporting: Bool) throws -> TestWindow {
        if reporting {
            return try harnessWindow(size: sz(200, 200)) {
                ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(height: Pixels(20)) } } }
                    .scrollIndicators(.hidden).onScrollPhaseChange { _, _ in phaseChanges += 1 }
            }
        }
        return try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(height: Pixels(20)) } } }
                .scrollIndicators(.hidden)
        }
    }
    func notch(_ w: TestWindow) async throws -> (frames: Int, requests: Int, allocations: Int)? {
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        let before = w.framesDrawn
        var requests = 0
        guard let allocations = countAllocations({
            w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40)
            requests += w.lastFrameWork.elementRequests
            for _ in 0..<30 {
                let drawn = w.framesDrawn
                w.advance(by: 1.0 / 60)
                if w.framesDrawn != drawn { requests += w.lastFrameWork.elementRequests }
            }
        }) else { return nil }
        return (w.framesDrawn - before, requests, allocations)
    }
    let on = try hidden(reporting: true), off = try hidden(reporting: false)
    // The first notch of a process pays for runtime metadata and conformance caches that neither window's registry owns: about 50
    // allocations in `topmostHitbox`, `contextualTarget` and `dispatchFocusTraversal`, and about 16 more for the types only a scroller
    // with the modifier instantiates (its registry, entry and closure). Alone, they would land on whichever window is measured first, so
    // a throwaway window of each shape takes them first (+23 unwarmed against +7 warmed, and +5 on a second notch of the same windows).
    for reporting in [false, true] { _ = try #require(try await notch(try hidden(reporting: reporting))) }
    phaseChanges = 0
    let a = try #require(try await notch(on)), b = try #require(try await notch(off))
    print("SP deadline cost with the modifier \(a), without \(b); changes \(phaseChanges)")
    #expect(phaseChanges == 2, "the notch reported its two changes: \(phaseChanges)")
    #expect(a.frames == b.frames && a.requests == b.requests, "frames and requests: \(a) against \(b)")
    // What the modifier adds is the delivery of its two actions (the queued transitions), not a frame: 7 allocations measured.
    #expect(a.allocations - b.allocations <= 4 * phaseChanges, "allocations: \(a) against \(b)")
    #expect(on.window.stateTable.scrollPhases?.hasDeadline == false)
    #expect(on.platformWindow.displayLinkPauses.last == true, "the link pauses once no deadline is left")
    // The link keeps ticking while a deadline is pending: a notch's tick before its tenth of a second is not a pause.
    on.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40)
    for _ in 0..<5 { on.advance(by: 0.01) }
    #expect(on.window.stateTable.scrollPhases?.hasDeadline == true)
    #expect(on.platformWindow.displayLinkPauses.last != true, "the link is not paused while the deadline is pending")
    withExtendedLifetime((on, off)) {}
    #endif
}
