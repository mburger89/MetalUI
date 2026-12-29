import Foundation
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Observation
import Testing
@testable import MetalUI

// Record 543 (`DSA-K`, Bismuth gap 16): what a default scroll anchor does after a shrink or a short start. Each arm is
// an arm of `docs/probes/swiftui-default-scroll-anchor-edges.swift` (the same name), with SwiftUI's offsets: 20 point
// rows in a 200 point viewport. A wheel here moves exactly what is asked (SwiftUI's phased wheel moved 148 of 150),
// so an arm's offsets after a wheel differ from the probe's by that and no more.

@MainActor @Observable private final class Model {
    var rows: Int
    var block: Float
    var viewport: Float = 200
    init(rows: Int, block: Float) { self.rows = rows; self.block = block }
}

private enum Anchors: Sendable {
    case none, bottom, sizeChanges, initialOnly, topAligned, initialTopAligned, initialAndSizeChanges
}

private enum Step: Sendable {
    case up(Float), bottom, rows(Int), add(Int), block(Float), viewport(Float)
}

private struct Arm: Sendable, CustomTestStringConvertible {
    var name: String
    var anchors = Anchors.bottom
    var count = 100
    var block: Float = 0
    var lazy = true
    /// The offset at the start and after each step.
    var steps: [Step]
    var offsets: [Double]
    var testDescription: String { name }
}

@MainActor private func scroller(_ model: Model, _ anchors: Anchors, lazy: Bool) throws -> TestWindow {
    try harnessWindow(size: sz(200, 400)) {
        var view = ProposalScrollView {
            if lazy {
                LazyVStack(spacing: Pixels(0)) {
                    ForEach(0..<model.rows, id: \.self) { ProposalText("row \($0)").frame(height: Pixels(20)) }
                }
            } else {
                VStack(spacing: Pixels(0)) {
                    ProposalText("").frame(height: Pixels(model.block))
                    ForEach(0..<model.rows, id: \.self) { ProposalText("row \($0)").frame(height: Pixels(20)) }
                }
            }
        }
        switch anchors {
        case .none: break
        case .bottom: view = view.defaultScrollAnchor(.bottom)
        case .sizeChanges: view = view.defaultScrollAnchor(.bottom, for: .sizeChanges)
        case .initialOnly: view = view.defaultScrollAnchor(.bottom, for: .initialOffset)
        case .topAligned: view = view.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
        case .initialTopAligned:
            view = view.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.top, for: .alignment)
        case .initialAndSizeChanges:
            view = view.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)
        }
        return view.frame(width: Pixels(200), height: Pixels(model.viewport))
    }
}

@MainActor private func offset(_ window: TestWindow) -> Double {
    let region = window.window.lastScrollRegions.first
    return region.flatMap { window.window.stateTable.stored($0.id, as: ScrollState.self)?.offset } ?? -1
}

@MainActor private func settle(_ window: TestWindow, frames: Int = 8) {
    window.window.setNeedsRedraw()
    for _ in 0..<frames { window.tick() }
}

@MainActor private func apply(_ step: Step, _ model: Model, _ window: TestWindow) {
    switch step {
    case .up(let points): window.scroll(at: pt(100, 200), byDeltaX: 0, deltaY: points)
    case .bottom: window.scroll(at: pt(100, 200), byDeltaX: 0, deltaY: -1_000_000)
    case .rows(let count): model.rows = count
    case .add(let count): model.rows += count
    case .block(let height): model.block = height
    case .viewport(let height): model.viewport = height
    }
    settle(window)
}

@MainActor private func check(_ arm: Arm) throws {
    let model = Model(rows: arm.count, block: arm.block)
    let window = try scroller(model, arm.anchors, lazy: arm.lazy)
    settle(window)
    var read = [offset(window)]
    for step in arm.steps {
        apply(step, model, window)
        read.append(offset(window))
    }
    #expect(read == arm.offsets, "\(arm.name): \(read)")
}

/// **DSA-K, edge 1 (probe `E1a`...`E1i`).** A shrink that clamps a scrolled-up offset to the new end follows again, as
/// SwiftUI does: rows removed, a block collapsed, the viewport grown. One that does not reach the offset does not (`E1e`).
@Test(arguments: [
    Arm(name: "E1a", steps: [.up(150), .rows(80), .add(20)], offsets: [1800, 1650, 1400, 1800]),
    Arm(name: "E1b", block: 300, lazy: false, steps: [.up(150), .block(0), .add(20)], offsets: [2100, 1950, 1800, 2200]),
    Arm(name: "E1c", lazy: false, steps: [.up(150), .rows(80), .add(20)], offsets: [1800, 1650, 1400, 1800]),
    Arm(name: "E1d", steps: [.up(100), .viewport(350), .add(20)], offsets: [1800, 1700, 1650, 2050]),
    Arm(name: "E1e", steps: [.up(400), .rows(95), .add(20)], offsets: [1800, 1400, 1400, 1400]),
    Arm(name: "E1f", steps: [.up(150), .rows(80), .rows(75), .add(20)], offsets: [1800, 1650, 1400, 1300, 1700]),
    Arm(name: "E1g", steps: [.up(150), .rows(80), .add(1), .add(20)], offsets: [1800, 1650, 1400, 1420, 1820]),
    // Eager: a lazy stack with no pinned end rests at the wrong offset when rows past its window are removed (record
    // 523, carried), which is not this ruling's.
    Arm(name: "E1i", anchors: .sizeChanges, lazy: false, steps: [.bottom, .up(150), .rows(80), .add(20)],
        offsets: [0, 1800, 1650, 1400, 1800])
]) @MainActor private func aShrinkThatClampsToTheEndFollowsAgain(_ arm: Arm) throws {
    try check(arm)
}

/// **DSA-K, edge 2 (probe `E2a`...`E2l`).** Content shrunk to exactly the viewport is at its end, so what is added after
/// is followed; content shorter than the viewport is followed only where an end alignment places it. Before `DSA-K`
/// `E2a`, `E2b`, `E2e` and `E2g` stayed at 0.
@Test(arguments: [
    Arm(name: "E2a", steps: [.up(400), .rows(10), .add(20)], offsets: [1800, 1400, 0, 400]),
    Arm(name: "E2b", lazy: false, steps: [.up(400), .rows(10), .add(20)], offsets: [1800, 1400, 0, 400]),
    Arm(name: "E2c", steps: [.up(400), .rows(9), .add(20)], offsets: [1800, 1400, -20, 380]),
    Arm(name: "E2d", steps: [.up(400), .rows(11), .add(20)], offsets: [1800, 1400, 20, 420]),
    Arm(name: "E2e", anchors: .topAligned, steps: [.up(400), .rows(10), .add(20)], offsets: [1800, 1400, 0, 400]),
    Arm(name: "E2f", anchors: .topAligned, steps: [.up(400), .rows(9), .add(20)], offsets: [1800, 1400, 0, 0]),
    Arm(name: "E2g", anchors: .sizeChanges, steps: [.bottom, .up(400), .rows(10), .add(20)],
        offsets: [0, 1800, 1400, 0, 400]),
    Arm(name: "E2h", anchors: .sizeChanges, steps: [.bottom, .up(400), .rows(9), .add(20)],
        offsets: [0, 1800, 1400, 0, 0]),
    Arm(name: "E2i", count: 10, steps: [.add(20)], offsets: [0, 400]),
    Arm(name: "E2j", anchors: .sizeChanges, count: 10, steps: [.add(20)], offsets: [0, 0]),
    Arm(name: "E2k", anchors: .topAligned, count: 5, steps: [.add(20)], offsets: [0, 0]),
    Arm(name: "E2l", steps: [.rows(10), .add(20)], offsets: [1800, 0, 400])
]) @MainActor private func contentShrunkToFitFollowsWhereSwiftUIDoes(_ arm: Arm) throws {
    try check(arm)
}

/// **DSA-K (probe `E3a`...`E3q`).** The exact fit is the end wherever the user had scrolled, except under `.sizeChanges`
/// alone for a scroller never at the end (`E3b`, `E3d`); short content is followed only under an end alignment (`E3j`-`l`,
/// `E3f`, `E3q`: before `DSA-K` the initial role pinned it). `E3m`: the end wheeled to is followed again.
@Test(arguments: [
    Arm(name: "E3a", steps: [.up(1_000_000), .rows(10), .add(20)], offsets: [1800, 0, 0, 400]),
    Arm(name: "E3b", anchors: .sizeChanges, steps: [.rows(10), .add(20)], offsets: [0, 0, 0]),
    Arm(name: "E3c", anchors: .sizeChanges, steps: [.bottom, .up(1_000_000), .rows(10), .add(20)],
        offsets: [0, 1800, 0, 0, 400]),
    Arm(name: "E3d", anchors: .sizeChanges, count: 9, steps: [.rows(10), .add(20)], offsets: [0, 0, 0]),
    Arm(name: "E3e", anchors: .topAligned, count: 9, steps: [.rows(10), .add(20)], offsets: [0, 0, 400]),
    Arm(name: "E3f", anchors: .topAligned, steps: [.rows(9), .add(20)], offsets: [1800, 0, 0]),
    Arm(name: "E3g", anchors: .topAligned, steps: [.rows(10), .add(20)], offsets: [1800, 0, 400]),
    Arm(name: "E3h", anchors: .topAligned, count: 10, steps: [.add(20)], offsets: [0, 400]),
    Arm(name: "E3i", anchors: .topAligned, steps: [.up(1_000_000), .rows(10), .add(20)], offsets: [1800, 0, 0, 400]),
    Arm(name: "E3j", anchors: .initialOnly, count: 5, steps: [.add(20)], offsets: [0, 0]),
    Arm(name: "E3k", anchors: .initialTopAligned, count: 5, steps: [.add(20)], offsets: [0, 0]),
    Arm(name: "E3l", anchors: .initialAndSizeChanges, count: 5, steps: [.add(20)], offsets: [0, 0]),
    Arm(name: "E3m", anchors: .topAligned, count: 5, steps: [.add(25), .bottom, .add(20)], offsets: [0, 0, 400, 800]),
    Arm(name: "E3o", steps: [.up(400), .rows(9), .rows(10), .add(20)], offsets: [1800, 1400, -20, 0, 400]),
    Arm(name: "E3p", anchors: .sizeChanges, steps: [.bottom, .rows(9), .rows(10), .add(20)], offsets: [0, 1800, 0, 0, 400]),
    Arm(name: "E3q", anchors: .topAligned, count: 5, steps: [.rows(10), .rows(9), .add(21)], offsets: [0, 0, 0, 0])
]) @MainActor private func theExactFitAndAShortStartFollowAsSwiftUIDoes(_ arm: Arm) throws {
    try check(arm)
}

/// **DSA-K, the one arm not matched (probe `E3n`).** After a `.top` alignment has placed the growth past the viewport,
/// SwiftUI's next growth jumps to the end (800) though the user was never there; MetalUI stays.
@Test @MainActor private func theSecondGrowthAfterATopAlignedOneStays() throws {
    try check(Arm(name: "E3n", anchors: .topAligned, count: 5, steps: [.add(25), .add(20)], offsets: [0, 0, 0]))
}

/// **DSA-K, no idle frames.** After a shrink to the exact fit and to short content the window settles.
@Test(arguments: [10, 9]) @MainActor private func aScrollerShrunkToFitGoesIdle(_ rows: Int) async throws {
    let model = Model(rows: 100, block: 0)
    let window = try scroller(model, .bottom, lazy: true)
    settle(window)
    apply(.up(400), model, window)
    model.rows = rows
    window.window.setNeedsRedraw()
    try await window.runUntilIdle()
    #expect(!window.window.needsRedraw)
}

/// **DSA-K, cost.** An anchored scroller asks the same element requests as one with no anchor (which never reaches the
/// changed function, so its figures are master's) and allocates no more, on an idle frame and a wheel step, overflowing and
/// at the exact fit.
@Test(arguments: [(100, 32), (10, 0)]) @MainActor private func theEdgesCostNothing(_ rows: Int, _ requests: Int) throws {
    #if canImport(Darwin)
    var costs: [[Int]] = []
    for anchors in [Anchors.none, .bottom] {
        var best = [Int.max, Int.max]
        var asked: [Int] = []
        for _ in 0..<6 {
            let model = Model(rows: rows, block: 0)
            let window = try scroller(model, anchors, lazy: true)
            settle(window)
            apply(.up(400), model, window)
            apply(.bottom, model, window)
            apply(.up(60), model, window)
            window.window.setNeedsRedraw()
            let idle = try #require(countAllocations { window.tick() })
            let idleRequests = window.lastFrameWork.elementRequests
            window.scroll(at: pt(100, 200), byDeltaX: 0, deltaY: 20)
            let wheel = try #require(countAllocations { window.tick() })
            best = [min(best[0], idle), min(best[1], wheel)]
            asked = [idleRequests, window.lastFrameWork.elementRequests]
        }
        print("DSA-K cost rows \(rows) \(anchors): requests \(asked) allocations \(best)")
        costs.append(asked + best)
    }
    let slack = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" ? 0 : 4
    #expect(costs[0][0] == costs[1][0] && costs[0][1] == costs[1][1], "\(costs)")
    #expect(costs[1][2] <= costs[0][2] + slack && costs[1][3] <= costs[0][3] + slack, "\(costs)")
    if rows == 100 { #expect(costs[0][0] == requests && costs[0][1] == requests, "\(costs)") }
    #endif
}
