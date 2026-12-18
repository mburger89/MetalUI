import Foundation
import Testing
import MetalUICore
import MetalUILayout
import MetalUITestSupport
@testable import MetalUI

// A lazy stack's content mixing `if`, `if`/`else`, several `ForEach` blocks and `Section`s stays windowed (record 508,
// `LZ-AA`; MetalFlow's QueueView: a header, rows, an "EARLIER" label and more rows). The row counts are what the content
// builds in a 200-point scroller of 20-point rows: a window of 13 (record 134, `aWarmFrameRealizesTheSameWindowAndRebuildsNothing`).

@MainActor
private final class Built {
    var keys: [Int] = []
    func reset() { keys = [] }
}

private struct Leaf: ProposalElement {
    let key: Int
    let log: Built

    func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Void) {
        log.keys.append(key)
        return (pass.requestNativeLeaf { proposal in
            let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 50
            return LayoutMeasurement(size: SizeD(width: width, height: 20))
        }, ())
    }

    func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, pass: inout PrepaintPass) {}
    func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, prepaint: inout Void,
               pass: inout PaintPass) {}
}

private let rootID = GlobalElementID.child(of: nil, at: 0, name: nil)

@MainActor
private func setOffset(_ states: StateTable, _ offset: Double) {
    states.withState(rootID, initial: ScrollState()) { $0.offset = offset }
}

enum LazyMixShape: CaseIterable {
    case single, tupleOfBlocks, ifThenRows, ifElseRows, switchRows, sections, ifBesideSections, ifInsideSection
}

@MainActor
private func render(_ shape: LazyMixShape, _ states: StateTable, _ log: Built, show: Bool = true) -> Frame {
    log.reset()
    let frame = Frame(contentSize: Size(width: Pixels(200), height: Pixels(200)), scaleFactor: 1, stateTable: states)
    switch shape {
    case .single:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                ForEach(0..<150) { Leaf(key: $0, log: log) }
            }
        }
        frame.render(&root)
    case .tupleOfBlocks:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                Leaf(key: -1, log: log)
                ForEach(0..<75) { Leaf(key: $0, log: log) }
                Leaf(key: -2, log: log)
                ForEach(100..<175) { Leaf(key: $0, log: log) }
            }
        }
        frame.render(&root)
    case .ifThenRows:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                if show { Leaf(key: -1, log: log) }
                ForEach(0..<150) { Leaf(key: $0, log: log) }
                if show { Leaf(key: -2, log: log) }
            }
        }
        frame.render(&root)
    case .ifElseRows:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                if show { Leaf(key: -1, log: log) } else { Leaf(key: -3, log: log) }
                if show { ForEach(0..<150) { Leaf(key: $0, log: log) } } else { Leaf(key: -4, log: log) }
            }
        }
        frame.render(&root)
    case .switchRows:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                switch show {
                case true: ForEach(0..<150) { Leaf(key: $0, log: log) }
                case false: Leaf(key: -4, log: log)
                }
            }
        }
        frame.render(&root)
    case .sections:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                Section { ForEach(0..<75) { Leaf(key: $0, log: log) } } header: { Leaf(key: -1, log: log) }
                Section { ForEach(100..<175) { Leaf(key: $0, log: log) } } header: { Leaf(key: -2, log: log) }
            }
        }
        frame.render(&root)
    case .ifBesideSections:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                if show { Leaf(key: -5, log: log) }
                Section { ForEach(0..<75) { Leaf(key: $0, log: log) } } header: { Leaf(key: -1, log: log) }
                Section { ForEach(100..<175) { Leaf(key: $0, log: log) } } header: { Leaf(key: -2, log: log) }
            }
        }
        frame.render(&root)
    case .ifInsideSection:
        var root = ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                Section {
                    if show { Leaf(key: -5, log: log) }
                    ForEach(0..<150) { Leaf(key: $0, log: log) }
                } header: { Leaf(key: -1, log: log) }
            }
        }
        frame.render(&root)
    }
    return frame
}

@MainActor
private func settle(_ shape: LazyMixShape, _ states: StateTable, _ log: Built, show: Bool = true) -> Frame {
    var frame = render(shape, states, log, show: show)
    for _ in 0..<8 where frame.wantsAnotherFrame { frame = render(shape, states, log, show: show) }
    return frame
}

/// Every mixed shape builds a window, not its 150 rows, at the top and after a scroll; the first rows are the right ones.
@MainActor
@Test(arguments: LazyMixShape.allCases.filter { $0 != .ifInsideSection })
private func aMixedLazyStackBuildsOnlyItsWindow(_ shape: LazyMixShape) {
    let states = StateTable()
    let log = Built()
    let top = settle(shape, states, log)
    #expect(log.keys.count <= 16, "\(shape) built \(log.keys.count) at the top: \(log.keys)")
    #expect(top.lazyWork.unbounded == 0, "\(shape) \(top.lazyWork)")
    setOffset(states, 1600)
    _ = render(shape, states, log)
    let scrolled = render(shape, states, log)
    #expect(log.keys.count <= 16 && !log.keys.isEmpty, "\(shape) built \(log.keys.count) scrolled: \(log.keys)")
    #expect(scrolled.lazyWork.unbounded == 0, "\(shape) \(scrolled.lazyWork)")
}

/// An `if` INSIDE a `Section` is still read eagerly (a `Section` has no pass to reserve slots with; divergence 636 narrowed).
@MainActor
@Test func anIfInsideASectionStillMakesTheContainerEagerAndCounted() {
    let log = Built()
    let frame = render(.ifInsideSection, StateTable(), log)
    #expect(frame.lazyWork.unbounded >= 1 && log.keys.count == 152, "\(frame.lazyWork) \(log.keys.count)")
}

/// A mixed container's rows sit where an eager `VStack`'s would (identity and order are the eager path's).
@MainActor
@Test func theMixedContentWindowStartsWithTheHeaderThenTheRows() {
    let states = StateTable()
    let log = Built()
    _ = settle(.tupleOfBlocks, states, log)
    #expect(Array(log.keys.prefix(4)) == [-1, 0, 1, 2], "\(log.keys)")
    _ = settle(.ifThenRows, states, log)
    #expect(Array(log.keys.prefix(3)) == [-1, 0, 1], "\(log.keys)")
    let hidden = Built()
    _ = settle(.ifThenRows, StateTable(), hidden, show: false)
    #expect(Array(hidden.keys.prefix(2)) == [0, 1], "\(hidden.keys)")
}

/// Toggling an `if` ahead of the rows changes the rows' count by one and builds a window again, not the rest.
@MainActor
@Test func anIfFlippingKeepsTheStackWindowed() {
    let states = StateTable()
    let log = Built()
    _ = settle(.ifThenRows, states, log, show: true)
    let off = settle(.ifThenRows, states, log, show: false)
    #expect(log.keys.count <= 16, "\(log.keys.count)")
    #expect(off.lazyWork.unbounded == 0)
    _ = settle(.ifThenRows, states, log, show: true)
    #expect(log.keys.count <= 16, "\(log.keys.count)")
}

#if canImport(Darwin)
/// The least allocations of eight identical frames (one frame's count moves by a few with the cache's state).
@MainActor
private func leastAllocations(_ shape: LazyMixShape, _ states: StateTable, _ log: Built) throws -> (requests: Int, allocations: Int) {
    var least = Int.max
    var requests = 0
    for _ in 0..<8 {
        var frame: Frame?
        let count = try #require(countAllocations { frame = render(shape, states, log) })
        least = Swift.min(least, count)
        requests = frame?.elementRequests ?? -1
    }
    return (requests, least)
}

/// The stacks with no conditional at their own level cost what they cost on master (`LZ-AA`: the level check is one cached
/// lookup per frame): element requests exactly (14 idle, 16 a wheel step; measured on master `90fa8285`), allocations at most
/// master's under `SWIFT_DETERMINISTIC_HASHING=1` (1022 idle, 1174 a step, the header-and-blocks tuple 1032; identical on this
/// branch, two runs each).
@MainActor
@Test func aStackWithNoConditionalCostsWhatItDid() throws {
    let states = StateTable()
    let log = Built()
    _ = settle(.single, states, log)
    let idle = try leastAllocations(.single, states, log)
    setOffset(states, 400)
    _ = settle(.single, states, log)
    setOffset(states, 420)
    let step = try leastAllocations(.single, states, log)
    print("LZ-AA cost single: idle \(idle) step \(step)")
    #expect(idle.requests == 14 && step.requests == 16, "\(idle) \(step)")
    let pinned = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"   // the figures are this seed's
    if pinned { #expect(idle.allocations <= 1022 && step.allocations <= 1174, "\(idle) \(step)") }
    let blocks = StateTable()
    _ = settle(.tupleOfBlocks, blocks, log)
    let tuple = try leastAllocations(.tupleOfBlocks, blocks, log)
    print("LZ-AA cost tupleOfBlocks: \(tuple)")
    #expect(tuple.requests == 14, "\(tuple)")
    if pinned { #expect(tuple.allocations <= 1032, "\(tuple)") }
}

/// Mixed shapes cost a window now, not 150 rows: master read `if` 152 built, 153 requests, 4590 allocations.
@MainActor
@Test func aMixedStackCostsAWindowNotEveryRow() throws {
    for shape in [LazyMixShape.ifThenRows, .ifElseRows, .switchRows, .ifBesideSections] {
        let states = StateTable()
        let log = Built()
        _ = settle(shape, states, log)
        let cost = try leastAllocations(shape, states, log)
        print("LZ-AA cost \(shape): \(cost)")
        #expect(cost.requests == 14 && cost.allocations < 1400, "\(shape) \(cost)")
    }
}
#endif
