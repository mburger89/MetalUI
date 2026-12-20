import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// iOS stage 2, Task 11 (`UT-J`, record 518): what a joined selection costs. A keystroke and an arrow in a 5,000-block page cost what
// they cost in a 50-block one; a window with no joined selection holds nothing and `TextInputDesktopCostTests` pins its frames.

// The allocation counter is libmalloc's (`MetalUITestSupport`, Darwin only).
#if canImport(Darwin)
private struct Work: Equatable, CustomStringConvertible {
    var requests = 0, prepaints = 0, allocations = 0
    var description: String { "requests \(requests) prepaints \(prepaints) allocations \(allocations)" }
}

/// A page of `count` blocks scrolled so block `member` is at the top and focused by a click; the cost of a typed letter and of an
/// arrow, with the joined selection or without it (the control: the same page and the same clicks).
@MainActor private func measure(count: Int, member: Int, joined: Bool) async throws -> (typed: Work, arrow: Work) {
    let doc = JoinedDoc(count: count)
    let w = try joinedWindow(doc, height: 150, joined: joined)
    joinedSettle(w)
    w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -Float(member) * joinedRowHeight)
    joinedSettle(w)
    w.click(at: pt(250, 15))
    joinedSettle(w, frames: 4)
    #expect(w.window.focusedElement != nil, "block \(member) of \(count) has the focus")
    func cost(_ act: @MainActor () -> Void) -> Work {
        w.resetFrameWork()
        let allocations = countAllocations { act() } ?? -1
        let frames = w.frameWork.reduce(FrameWork(), +)
        return Work(requests: frames.elementRequests, prepaints: frames.elementPrepaints, allocations: allocations)
    }
    let typed = cost { w.typeText("x") }
    let arrow = cost { w.typeKey(.leftArrow) }
    return (typed, arrow)
}

/// What the joined selection adds to a key: the joined run less the same page without it. **Mutation:** walk every member per key (a
/// loop over `hooks.count()` calling `hooks.text` in `dispatchJoinedKey`).
@Test @MainActor func aKeystrokeAndAnArrowAddTheSameAtMember25Of50AndMember2500Of5000() async throws {
    func added(_ count: Int, _ member: Int) async throws -> (typed: Int, arrow: Int, requests: Int) {
        let on = try await measure(count: count, member: member, joined: true)
        let off = try await measure(count: count, member: member, joined: false)
        return (on.typed.allocations - off.typed.allocations, on.arrow.allocations - off.arrow.allocations,
                (on.typed.requests - off.typed.requests) + (on.arrow.requests - off.arrow.requests))
    }
    let small = try await added(50, 25)
    let large = try await added(5000, 2500)
    print("JOINEDCOST small", small, "large", large)
    #expect(small.requests == large.requests, "the joined selection adds the same element requests: \(small) against \(large)")
    #expect(abs(small.typed - large.typed) <= 250, "a typed letter: \(small) against \(large)")
    #expect(abs(small.arrow - large.arrow) <= 250, "an arrow: \(small) against \(large)")
}
#endif

/// A drag that reaches one more member rebuilds that member: the frame after it asks a few more elements than the frame before, not a
/// number that grows with the span. **Mutation:** write every shown member's part on every change (drop the comparison in `updateJoinedParts`).
@Test @MainActor func aDragOverOneMoreMemberRebuildsThatMemberOnly() async throws {
    let doc = JoinedDoc(count: 20)
    let w = try joinedWindow(doc, height: 400)
    joinedSettle(w)
    doc.select((1, 2), (4, 3))
    joinedSettle(w, frames: 5)
    func frameAfter(_ head: Int) -> Int {
        w.resetFrameWork()
        doc.select((1, 2), (head, 3))
        w.window.setNeedsRedraw(); w.tick()
        w.window.setNeedsRedraw(); w.tick()
        return w.frameWork.reduce(FrameWork(), +).elementRequests
    }
    let five = frameAfter(5)
    let six = frameAfter(6)
    let twelve = frameAfter(12)
    print("JOINEDDRAG", five, six, twelve)
    #expect(five == six, "one more member costs the same as the one before: \(five) against \(six)")
    #expect(twelve <= five + 8 * (six - 0) / max(1, 8), "a span of seven more is not seven times the work: \(twelve)")
}

@Test @MainActor func aWindowWithNoJoinedSelectionHoldsNothingAndItsFieldsRecordNoExtras() throws {
    let w = try harnessWindow(size: sz(300, 100)) { TextField("a", text: .constant("x")) }
    w.click(at: pt(100, 50))
    w.typeText("y")
    #expect(w.window.stateTable.joinedText == nil)
    let target = w.window.focusedElement.flatMap { w.window.lastFocusRegistry.textTarget(for: $0) }
    #expect(target?.joined == nil && target?.metrics == nil, "a desktop field's target has no hosted extras")
}
