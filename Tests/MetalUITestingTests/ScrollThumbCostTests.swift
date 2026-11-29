import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 455 (`XS-Z`): a thumb costs nothing until the pointer is on it. The numbers below were measured on master `1030f5d9` (before
// the change, in a scratch worktree of it) with the fixture here: an eager 30-row `ScrollView` in 200 x 200, settled by six redrawn
// frames, a debug build, `--build-system native`, the harness text system: one hitbox of 736 bytes' stride, 61 element requests
// for an idle frame and for a wheel step, 6625 allocations for the idle frame and 7012 then 7011 for two wheel steps of -40.

private let masterHitboxStride = 736
private let masterIdleAllocations = 6625
private let masterWheelAllocations = 7011
private let masterElementRequests = 61

/// `framed`: the scroller is given its 200 x 200 (the fixture that measured master's numbers is not: the drag and hover tests need
/// a viewport to scroll in).
@MainActor private func costWindow(disabled: Bool, framed: Bool = false) throws -> TestWindow {
    let w: TestWindow
    if framed {
        w = try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } } }
                .frame(width: Pixels(200), height: Pixels(200))
        }
    } else {
        w = try harnessWindow(size: sz(200, 200)) {
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { i in Text("row \(i)").frame(height: Pixels(20)) } } }
        }
    }
    w.window.testingDisablesScrollThumb = disabled
    w.window.testingScrollerJumpsOnTrackClick = false
    return w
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

/// **XS-Z.** The thumb's content extent is a field of the hitbox, which must not grow it: the stride is master's 736 (the field fits
/// by narrowing `clipDepth` to `Int32`), and a scroller registers the one hitbox it did, a thumb adding none.
/// **Mutation:** the field appended without narrowing `clipDepth` (the stride grows to 744).
@Test @MainActor func theHitboxStrideIsMastersAndAThumbAddsNoHitbox() throws {
    #expect(MemoryLayout<Hitbox>.stride == masterHitboxStride, "\(MemoryLayout<Hitbox>.stride)")
    let w = try costWindow(disabled: false)
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.window.lastHitboxes.count == 1, "master registered one hitbox for this fixture: \(w.window.lastHitboxes.count)")
}

/// **XS-Z.** An idle frame and a wheel step cost what they cost on master, and what a twin with the thumb input switched off costs,
/// and neither looks for a thumb: input does that, never a frame. **Mutation:** a count of strips in prepaint or a new `Frame` field
/// (the allocations differ), a thumb lookup on a wheel event (`scrollThumbLookups` rises).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func anIdleFrameAndAWheelStepCostWhatTheyCostOnMaster() async throws {
    #if canImport(Darwin)
    let on = try costWindow(disabled: false), off = try costWindow(disabled: true)
    let a = try #require(try await measure(on)), b = try #require(try await measure(off))
    print("ST cost: idle \(a.idle) wheel \(a.wheel1) \(a.wheel2) twin idle \(b.idle) wheel \(b.wheel1) \(b.wheel2)")
    #expect(a.idle == b.idle && a.wheel1 == b.wheel1 && a.wheel2 == b.wheel2, "the twin: \(a) against \(b)")
    #expect(a.idle.0 == masterElementRequests && a.wheel1.0 == masterElementRequests && a.wheel2.0 == masterElementRequests)
    #expect(a.idle.1 == masterIdleAllocations, "idle allocations \(a.idle.1)")
    #expect(a.wheel2.1 == masterWheelAllocations, "wheel allocations \(a.wheel2.1)")
    // The harness's wheel verb moves the pointer first (a mouse move looks for a strip); a wheel event itself, and every frame, do not.
    let looked = on.window.scrollThumbLookups
    for _ in 0..<5 {
        on.send(.scrollWheel(ScrollEvent(position: pt(100, 100), delta: Point(x: Pixels(0), y: Pixels(-10)), modifiers: [], timestamp: on.now)))
        on.tick()
    }
    for _ in 0..<5 { on.window.setNeedsRedraw(); on.tick() }
    #expect(on.window.scrollThumbLookups == looked, "no frame and no wheel event looked for a thumb: \(on.window.scrollThumbLookups - looked)")
    withExtendedLifetime((on, off)) {}
    #endif
}

/// **XS-Y.** A pointer resting in the strip draws no frame: hovered, the thumb is static, and two more seconds draw nothing.
/// **Mutation:** `noteActiveAnimation` while the thumb is held.
@Test @MainActor func aPointerRestingInTheZoneDrawsNoFrames() throws {
    let w = try costWindow(disabled: false, framed: true)
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 0)
    w.advance(by: 2)
    w.hover(at: pt(196, 100))
    let frames = w.window.framesDrawn
    w.advance(by: 1)
    w.advance(by: 1)
    #expect(w.window.framesDrawn == frames, "\(w.window.framesDrawn - frames) frames drawn while the pointer rested")
    #expect(!w.window.hasActiveAnimations)
}

/// **XS-W.** A frame that follows a thumb drag costs what a frame that follows a wheel of the same distance costs: element requests and
/// allocations equal, in the same process (a drag of 10 points moves this content 30). **Mutation:** the drag writing a second state or
/// leaving a redo behind (the counts differ).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aDragFrameCostsWhatAWheelFrameOfTheSameDistanceCosts() async throws {
    #if canImport(Darwin)
    func settled(_ w: TestWindow) async throws {
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    }
    let dragged = try costWindow(disabled: false, framed: true), wheeled = try costWindow(disabled: false, framed: true)
    try await settled(dragged); try await settled(wheeled)
    dragged.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 0)
    wheeled.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
    for _ in 0..<6 { dragged.window.setNeedsRedraw(); dragged.tick(); wheeled.window.setNeedsRedraw(); wheeled.tick() }
    let thumbCentre = try #require(dragged.window.scrollThumbTarget(at: pt(196, 10), now: dragged.now, requiringLive: false))
    #expect(thumbCentre.onThumb)
    dragged.send(.mouseDown(MouseEvent(position: pt(196, 10), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: dragged.now)))
    dragged.tick()
    // Two drag steps and two wheel steps of the same distance: the second of each is the steady one.
    var drag: [(Int, Int)] = [], wheel: [(Int, Int)] = []
    for y in [Float(20), 30] {
        dragged.send(.mouseDragged(MouseEvent(position: pt(196, y), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: dragged.now)))
        drag.append((try #require(countAllocations { dragged.tick() }), dragged.lastFrameWork.elementRequests))
        wheeled.send(.scrollWheel(ScrollEvent(position: pt(100, 100), delta: Point(x: Pixels(0), y: Pixels(-30)), modifiers: [], timestamp: wheeled.now)))
        wheel.append((try #require(countAllocations { wheeled.tick() }), wheeled.lastFrameWork.elementRequests))
    }
    print("ST drag \(drag) wheel \(wheel)")
    let scroller = try #require(dragged.window.lastHitboxes.first { $0.scrollContent.height.value > 0 }).id
    #expect(dragged.window.stateTable.stored(scroller, as: ScrollState.self)?.offset == 60)
    #expect(drag[1].0 == wheel[1].0 && drag[1].1 == wheel[1].1, "the steady frames: \(drag) against \(wheel)")
    withExtendedLifetime((dragged, wheeled)) {}
    #endif
}
