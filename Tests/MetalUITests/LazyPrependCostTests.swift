import Foundation
import Testing
import MetalUICore
import MetalUILayout
import MetalUITestSupport
@testable import MetalUI

// Record 520 (`LZ-AC`): what a lazy stack costs with no insert (the idle frame and a wheel step) and on the frame an insert
// arrives, at the top and in the middle. The control is the same process with `lazyTopResetEnabled` off, which is the
// planner's path before the ruling; the scroller's one added read (`holdsRowAtTop`) is a bool in the context's padding.

private struct Leaf: ProposalElement {
    let key: Int

    func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Void) {
        (pass.requestNativeLeaf { proposal in
            let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 50
            return LayoutMeasurement(size: SizeD(width: width, height: 20))
        }, ())
    }

    func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, pass: inout PrepaintPass) {}
    func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, prepaint: inout Void,
               pass: inout PaintPass) {}
}

private let rootID = GlobalElementID.child(of: nil, at: 0, name: nil)

@MainActor private final class Box { var id: Int? }

@MainActor private func render(_ items: [Int], _ states: StateTable, _ position: Box?) -> Frame {
    let frame = Frame(contentSize: Size(width: Pixels(200), height: Pixels(200)), scaleFactor: 1, stateTable: states)
    var scroll = ProposalScrollView {
        LazyVStack(spacing: Pixels(0)) {
            ForEach(items, id: \.self) { Leaf(key: $0) }
        }.scrollTargetLayout(isEnabled: position != nil)
    }
    if let position {
        scroll = scroll.scrollPosition(id: Binding(get: { position.id }, set: { position.id = $0 }))
    }
    frame.render(&scroll)
    return frame
}

@MainActor private func settle(_ items: [Int], _ states: StateTable, _ position: Box?) {
    var frame = render(items, states, position)
    for _ in 0..<8 where frame.wantsAnotherFrame { frame = render(items, states, position) }
}

private struct Cost: Equatable, CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var description: String { "\(requests)/\(allocations)" }
}

#if canImport(Darwin)
/// The least of eight frames; `prepare` puts a fresh or restored state before each.
@MainActor private func least(_ items: [Int], _ position: Box?, prepare: () -> StateTable) throws -> Cost {
    var result = Cost(requests: -1, allocations: Int.max)
    for _ in 0..<8 {
        let states = prepare()
        var frame: Frame?
        let count = try #require(countAllocations { frame = render(items, states, position) })
        result = Cost(requests: frame?.elementRequests ?? -1, allocations: Swift.min(result.allocations, count))
    }
    return result
}

@MainActor private func measure(_ position: Box?) throws -> [String: Cost] {
    let items = Array(0..<150)
    let inserted = [1000] + items
    func settled(at offset: Double) -> StateTable {
        let states = StateTable()
        settle(items, states, position)
        states.withState(rootID, initial: ScrollState()) { $0.offset = offset }
        settle(items, states, position)
        return states
    }
    let top = settled(at: 0)
    var result: [String: Cost] = [:]
    result["idle"] = try least(items, position) { top }
    result["wheel step"] = try least(items, position) {
        let states = settled(at: 400)
        states.withState(rootID, initial: ScrollState()) { $0.offset = 420 }
        return states
    }
    result["insert at the top"] = try least(inserted, position) { settled(at: 0) }
    result["insert in the middle"] = try least(inserted, position) { settled(at: 400) }
    return result
}

/// Element requests are the control's in every case; allocations are at most the control's (equal under
/// `SWIFT_DETERMINISTIC_HASHING=1`), and an insert at the top costs fewer, building no lookup of the old ids.
@MainActor @Test func anInsertAtTheTopAndAStackWithNoneCostNoMoreThanBefore() throws {
    defer { lazyTopResetEnabled = true }
    let slack = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" ? 0 : 4
    for bound in [false, true] {
        let position = bound ? Box() : nil
        // Two rounds alternating, the least of each, so neither side owns the cold first round.
        lazyTopResetEnabled = false
        var control = try measure(position)
        lazyTopResetEnabled = true
        var branch = try measure(position)
        lazyTopResetEnabled = false
        control.merge(try measure(position)) { Cost(requests: $0.requests, allocations: min($0.allocations, $1.allocations)) }
        lazyTopResetEnabled = true
        branch.merge(try measure(position)) { Cost(requests: $0.requests, allocations: min($0.allocations, $1.allocations)) }
        for name in control.keys.sorted() {
            let before = try #require(control[name]), after = try #require(branch[name])
            print("LZ-AC cost bound=\(bound) \(name): control \(before) branch \(after)")
            if name == "insert at the top" {   // one unit fewer: the window does not move on by the new row
                #expect(after.requests <= before.requests, "\(name) bound=\(bound)")
            } else {
                #expect(after.requests == before.requests, "\(name) bound=\(bound)")
            }
            #expect(after.allocations <= before.allocations + slack, "\(name) bound=\(bound): \(after) \(before)")
        }
    }
}
#endif
