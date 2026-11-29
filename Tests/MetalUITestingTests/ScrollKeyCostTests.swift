import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 456, the steady-frame cost of `KF-AN`..`KF-AO` (CLAUDE.md: a shared-view change pins the element requests of an app that does not use
// the feature): an app that never presses a page key pays nothing per frame, a key that scrolls nothing looks nothing up, and a key page
// costs what a wheel step of the same distance costs. Allocations are Darwin only (`countAllocations`).

/// An eager scroller of 30 rows of 20 points under a 200 x 200 viewport, the first row a focusable `Box`: master's shape for the numbers.
private struct CostScroller: Component {
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Box().focusable().frame(width: Pixels(200), height: Pixels(20)).accessibilityIdentifier("first")
                ForEach(Array(1..<30), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

private let skVerifyingNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

@MainActor private func costWindow(keys: Bool = true) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { CostScroller() } }
    w.window.testingDisablesScrollKeys = !keys
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// **A key that scrolls nothing looks nothing up.** "a" with the focus inside the scroller, Space, a modified Page key, and Page Down with
/// nothing focused: `scrollKeyLookups` stays 0; Page Down with a focus makes exactly one lookup. Mutation: the lookup before the key-name check.
@Test @MainActor func aKeyThatScrollsNothingLooksUpNoScroller() throws {
    let w = try costWindow()
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    w.typeKey("a")
    w.typeKey(.space)
    w.typeKey(.pageDown, modifierFlags: .option)
    w.typeKey(.downArrow)
    #expect(w.window.scrollKeyLookups == 0, "\(w.window.scrollKeyLookups)")
    w.window.focus(nil)
    w.tick()
    w.typeKey(.pageDown)
    w.typeKey(.end)
    #expect(w.window.scrollKeyLookups == 0, "nothing focused: no lookup")
    w.typeKey(.tab)
    w.typeKey(.pageDown)
    #expect(w.window.scrollKeyLookups == 1, "one page key, one lookup")
}

/// **An idle frame and a wheel step cost what they cost on master** (`1030f5d9`, the same fixture and the same sequence, measured in a scratch
/// worktree: 63 element requests, 2318 allocations idle, 2386 for a wheel step of -40 after one warm window) and what a twin with the stage
/// off costs. Mutation: any per-frame registration or `Frame` field for the stage (the idle allocations move).
@Test(.enabled(if: !rsVerifying, skVerifyingNote)) @MainActor func anIdleFrameAndAWheelStepCostWhatTheyCostOnMaster() throws {
    var measured: [(idle: (requests: Int, allocations: Int), wheel: (requests: Int, allocations: Int))] = []
    for keys in [true, false, true, false] {
        let w = try costWindow(keys: keys)
        let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
        let wheel = try measure(w) { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40) }
        measured.append((idle, wheel))
    }
    let on = measured[2], off = measured[3]
    #expect(on.idle.requests == 63 && on.wheel.requests == 63, "requests \(on)")
    #expect(on.idle.requests == off.idle.requests && on.wheel.requests == off.wheel.requests)
    #if canImport(Darwin)
    #expect(on.idle.allocations == 2318, "idle allocations \(on.idle.allocations)")
    #expect(on.wheel.allocations == 2386, "wheel allocations \(on.wheel.allocations)")
    #expect(on.idle.allocations == off.idle.allocations && on.wheel.allocations == off.wheel.allocations, "\(on) against \(off)")
    #endif
}

/// **A key page costs what a wheel step of the page costs, and the stage's own work is one lookup**: the same element requests as a wheel step of
/// -190; against the same key with the stage off (an unclaimed Page Down, the two key events and their frame) the stage adds at most the 24
/// allocations measured at record 456 (the focus chain, one scroll-region search and the state write). The second round is read: the first
/// of a process is warm-up.
/// Mutation: a scan of every hitbox per key (the lookup `lastIndex` replaced by a filter that builds an array).
@Test(.enabled(if: !rsVerifying, skVerifyingNote)) @MainActor func aKeyPageFrameCostsWhatAWheelStepOfThePageCosts() throws {
    var last: (key: (requests: Int, allocations: Int), wheel: (requests: Int, allocations: Int), off: (requests: Int, allocations: Int))?
    for _ in 0..<2 {
        let key = try costWindow(), wheel = try costWindow(), off = try costWindow(keys: false)
        for w in [key, off] where w.window.focusedElement == nil { w.typeKey(.tab) }
        let k = try measure(key) { key.typeKey(.pageDown) }
        let h = try measure(wheel) { wheel.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -190) }
        let o = try measure(off) { off.typeKey(.pageDown) }
        last = (k, h, o)
    }
    let read = try #require(last)
    #expect(read.key.requests == read.wheel.requests && read.key.requests == read.off.requests, "requests \(read)")
    #if canImport(Darwin)
    #expect(read.key.allocations - read.off.allocations <= 24, "the stage's own allocations: \(read)")
    #endif
}
