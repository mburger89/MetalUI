import Foundation
import Observation
@testable import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 523 (`SP-S`): a move the default anchor made - appearance, an append at a held end, a removal, a resize -
// writes nothing to a `scrollPosition(id:)` binding, as SwiftUI writes nothing (probe
// `docs/probes/swiftui-scroll-position.swift`, arm `AP`); a scroll still does. The shape is Plexus's report: a 300x200
// scroller of 11 point rows, framed 15 points high (their height on macOS, fixed so every text system agrees), in a 400x300 window. Counts and frames, never time.

@MainActor @Observable private final class Model {
    var rows = Array(0..<200)
    var height: Float = 200
    var id: Int?
    @ObservationIgnored var writes = 0
    @ObservationIgnored var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
    func append(_ count: Int) { rows += Array(rows.count..<(rows.count + count)) }
}

private struct Shape: CustomTestStringConvertible, Sendable {
    var lazy = true
    var proposal = false
    var testDescription: String { "\(lazy ? "Lazy" : "")VStack in \(proposal ? "Proposal" : "")ScrollView" }
    static let all = [Shape(), Shape(lazy: false), Shape(proposal: true), Shape(lazy: false, proposal: true)]
}

private enum Anchor: CaseIterable, Sendable {
    case bottom, top, none
    var point: UnitPoint? { self == .bottom ? .bottom : self == .top ? .top : nil }
}

@MainActor private func position<Content>(_ view: ScrollView<Content>, bound: Bool, _ binding: Binding<Int?>,
                                          _ anchor: UnitPoint?) -> ScrollView<Content> {
    bound ? view.scrollPosition(id: binding, anchor: anchor) : view
}

@MainActor private func position<Content>(_ view: ProposalScrollView<Content>, bound: Bool, _ binding: Binding<Int?>,
                                          _ anchor: UnitPoint?) -> ProposalScrollView<Content> {
    bound ? view.scrollPosition(id: binding, anchor: anchor) : view
}

@MainActor private func scroller(_ model: Model, _ shape: Shape = Shape(), anchor: Anchor = .bottom,
                                 defaultAnchor: UnitPoint? = .bottom, bound: Bool = true) throws -> TestWindow {
    let binding = model.binding
    return try harnessWindow(size: sz(400, 300)) {
        VStack(spacing: Pixels(0)) { ScrollViewReader { reader in
            let _: Bool = model.keep(reader)
            if shape.proposal {
                let view = ProposalScrollView {
                    if shape.lazy {
                        LazyVStack(spacing: Pixels(0)) {
                            ForEach(model.rows, id: \.self) { ProposalText("row \($0)").font(.system(size: 11)).frame(height: Pixels(15)) }
                        }.scrollTargetLayout(isEnabled: bound)
                    } else {
                        VStack(spacing: Pixels(0)) {
                            ForEach(model.rows, id: \.self) { ProposalText("row \($0)").font(.system(size: 11)).frame(height: Pixels(15)) }
                        }.scrollTargetLayout(isEnabled: bound)
                    }
                }.defaultScrollAnchor(defaultAnchor)
                position(view, bound: bound, binding, anchor.point).frame(width: Pixels(300), height: Pixels(model.height))
            } else {
                let view = ScrollView {
                    if shape.lazy {
                        LazyVStack(spacing: Pixels(0)) {
                            ForEach(model.rows, id: \.self) { Text("row \($0)").font(.system(size: 11)).frame(height: Pixels(15)) }
                        }.scrollTargetLayout(isEnabled: bound)
                    } else {
                        VStack(spacing: Pixels(0)) {
                            ForEach(model.rows, id: \.self) { Text("row \($0)").font(.system(size: 11)).frame(height: Pixels(15)) }
                        }.scrollTargetLayout(isEnabled: bound)
                    }
                }.defaultScrollAnchor(defaultAnchor)
                position(view, bound: bound, binding, anchor.point).frame(width: Pixels(300), height: Pixels(model.height))
            }
        } }
    }
}

@MainActor private func offset(_ window: TestWindow) -> Double {
    let region = window.window.lastScrollRegions.first
    return region.flatMap { window.window.stateTable.stored($0.id, as: ScrollState.self)?.offset } ?? -1
}

@MainActor private func wheel(_ window: TestWindow, _ delta: Float) async throws {
    window.scroll(at: pt(200, 150), byDeltaX: 0, deltaY: delta)
    try await window.runUntilIdle()
}

/// **SP-S (probe `AP`, "start" and "append").** Plexus's shape: nothing is written at appearance or by appends of 20 and of 1
/// held at the end, under each stack, scroller and anchor, and the view stays at its end. Before the fix the binding
/// read 199, then 202, 222 ... with the last row drawn 219, 239 (17 behind: the report was made from the lazy window
/// built around the offset the anchor then moved).
@Test(arguments: Shape.all) @MainActor private func appendsAtAHeldEndWriteNothing(_ shape: Shape) async throws {
    for anchor in Anchor.allCases {
        let model = Model()
        let window = try scroller(model, shape, anchor: anchor)
        try await window.runUntilIdle()
        #expect(offset(window) == 2800 && model.writes == 0, "\(anchor) start: \(offset(window)), \(model.writes)")
        for count in [20, 20, 1] {
            model.append(count)
            try await window.runUntilIdle()
            let end = Double(model.rows.count * 15 - 200)
            #expect(offset(window) == end, "\(anchor) after \(count): \(offset(window)) of \(end)")
            #expect(model.writes == 0 && model.id == nil, "\(anchor) after \(count): \(String(describing: model.id))")
        }
    }
}

/// **SP-S (probe `AP`, "pageUp" and "held at the end").** A scroll reports as before, appends away from the end write nothing,
/// scrolling back reports, and the appends held there keep that id, stale as SwiftUI's is.
@Test(arguments: Shape.all) @MainActor private func aScrollReportsAndTheAppendsAfterItKeepTheId(_ shape: Shape) async throws {
    for (anchor, away, atEnd) in [(Anchor.bottom, 192, 219), (.top, 180, 207), (.none, 180, 207)] {
        let model = Model()
        let window = try scroller(model, shape, anchor: anchor)
        try await window.runUntilIdle()
        try await wheel(window, 100)
        #expect(model.id == away && model.writes == 1, "\(anchor) away: \(String(describing: model.id)), \(model.writes)")
        for count in [1, 19] {
            model.append(count)
            try await window.runUntilIdle()
            #expect(offset(window) == 2700 && model.id == away && model.writes == 1,
                    "\(anchor) append away: \(offset(window)) \(String(describing: model.id)), \(model.writes)")
        }
        try await wheel(window, -10_000)
        #expect(offset(window) == 3100 && model.id == atEnd && model.writes == 2,
                "\(anchor) back: \(offset(window)) \(String(describing: model.id)), \(model.writes)")
        for count in [20, 1] {
            model.append(count)
            try await window.runUntilIdle()
            #expect(offset(window) == Double(model.rows.count * 15 - 200), "\(anchor) not held: \(offset(window))")
            #expect(model.id == atEnd && model.writes == 2, "\(anchor) held: \(String(describing: model.id)), \(model.writes)")
        }
    }
}

/// **SP-S (probe `AP`, "viewport height 150" and "remove the last 10").** A resize and a removal at a held end write nothing.
@Test @MainActor func aResizeAndARemovalAtAHeldEndWriteNothing() async throws {
    let model = Model()
    let window = try scroller(model)
    try await window.runUntilIdle()
    model.height = 150
    try await window.runUntilIdle()
    #expect(offset(window) == 2850, "\(offset(window))")
    model.rows.removeLast(30)
    try await window.runUntilIdle()
    #expect(offset(window) == Double(170 * 15 - 150), "\(offset(window))")
    #expect(model.writes == 0, "\(model.writes): \(String(describing: model.id))")
}

/// **SP-S.** A `.center` default anchor writes nothing at appearance either.
@Test @MainActor func aCentreAnchorWritesNothingAtAppearance() async throws {
    let model = Model()
    let window = try scroller(model, anchor: .none, defaultAnchor: .center)
    try await window.runUntilIdle()
    #expect(offset(window) > 1000 && model.writes == 0, "\(offset(window)), \(model.writes)")
}

/// **SP-S.** Only the anchor's own moves are silent: on the same anchored scroller a `scrollTo`, an animated one and a write
/// to the scroller's offset (what a thumb drag or a page key does) still report, once each.
@Test @MainActor func everyOtherMoveOfAnAnchoredScrollerStillReports() async throws {
    let model = Model()
    let window = try scroller(model, anchor: .top)
    try await window.runUntilIdle()
    model.proxy?.scrollTo(50, anchor: .top)
    try await window.runUntilIdle()
    #expect(model.id == 50 && model.writes == 1, "scrollTo: \(String(describing: model.id)), \(model.writes)")
    withAnimation(.linear(duration: 1)) { model.proxy?.scrollTo(100, anchor: .top) }
    window.tick()
    window.advance(by: 0.5)
    window.advance(by: 0.75)
    try await window.runUntilIdle()
    #expect(model.id == 100 && model.writes == 2, "animated: \(String(describing: model.id)), \(model.writes)")
    let region = try #require(window.window.lastScrollRegions.first)
    window.window.stateTable.withState(region.id, initial: ScrollState()) { $0.offset = 300 }
    window.window.setNeedsRedraw()
    try await window.runUntilIdle()
    #expect(model.id == 20 && model.writes == 3, "state write: \(String(describing: model.id)), \(model.writes)")
}

/// **SP-S.** Without a default anchor nothing changes: a removal that clamps the offset still reports (`SP-P`).
@Test @MainActor func anUnanchoredScrollersClampStillReports() async throws {
    let model = Model()
    let window = try scroller(model, Shape(lazy: false), anchor: .none, defaultAnchor: nil)
    try await window.runUntilIdle()
    try await wheel(window, -10_000)
    #expect(model.id == 187 && model.writes == 1, "\(String(describing: model.id)), \(model.writes)")
    model.rows.removeLast(100)
    try await window.runUntilIdle()
    #expect(offset(window) == 1300 && model.id == 87 && model.writes == 2,
            "\(offset(window)) \(String(describing: model.id)), \(model.writes)")
}

/// **SP-S.** No echo: after a scroll's one write nothing scrolls or writes again, and the window is idle.
@Test @MainActor func theWriteCausesNoScrollAndNoFurtherWrite() async throws {
    let model = Model()
    let window = try scroller(model)
    try await window.runUntilIdle()
    try await wheel(window, 100)
    let resting = offset(window)
    for _ in 0..<20 { window.tick() }
    #expect(offset(window) == resting && model.writes == 1, "\(offset(window)), \(model.writes)")
    #expect(!window.window.needsRedraw)
}

private struct Cost: CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var description: String { "\(requests)/\(allocations)" }
}

#if canImport(Darwin)
/// The least of six fresh windows: an idle redraw, then the frame 20 appended rows arrive in.
@MainActor private func measure(bound: Bool, defaultAnchor: UnitPoint?) async throws -> [Cost] {
    var best = [Cost(requests: -1, allocations: .max), Cost(requests: -1, allocations: .max)]
    for _ in 0..<6 {
        let model = Model()
        let window = try scroller(model, defaultAnchor: defaultAnchor, bound: bound)
        try await window.runUntilIdle()
        for frame in 0..<2 {
            if frame == 0 { window.window.setNeedsRedraw() } else { model.append(20) }
            let allocations = try #require(countAllocations { window.tick() })
            best[frame] = Cost(requests: window.lastFrameWork.elementRequests,
                               allocations: min(best[frame].allocations, allocations))
        }
    }
    return best
}

/// **SP-S, cost.** The control is the same process with `anchorMovesAreSilentEnabled` off, the path before the ruling. A
/// scroller without `scrollPosition` asks what it did (the requests are master's) and allocates no more; a bound, anchored
/// one likewise on its idle and append frames.
@Test @MainActor func theAnchorReadCostsNoRequestAndNoAllocation() async throws {
    defer { anchorMovesAreSilentEnabled = true }
    let slack = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" ? 0 : 4
    for (bound, anchor, requests) in [(false, UnitPoint?.none, [35, 35]), (false, .bottom, [35, 41]),
                                      (true, .bottom, [35, 41])] {
        anchorMovesAreSilentEnabled = false
        var control = try await measure(bound: bound, defaultAnchor: anchor)
        anchorMovesAreSilentEnabled = true
        var branch = try await measure(bound: bound, defaultAnchor: anchor)
        // Two rounds alternating, the least of each, so neither side owns the cold first round.
        anchorMovesAreSilentEnabled = false
        let second = try await measure(bound: bound, defaultAnchor: anchor)
        anchorMovesAreSilentEnabled = true
        let third = try await measure(bound: bound, defaultAnchor: anchor)
        for frame in 0..<2 {
            control[frame].allocations = min(control[frame].allocations, second[frame].allocations)
            branch[frame].allocations = min(branch[frame].allocations, third[frame].allocations)
            let name = "bound \(bound) anchor \(anchor != nil) \(frame == 0 ? "idle" : "append")"
            print("SP-S cost \(name): control \(control[frame]) branch \(branch[frame])")
            #expect(branch[frame].requests == control[frame].requests && branch[frame].requests == requests[frame], "\(name)")
            #expect(branch[frame].allocations <= control[frame].allocations + slack, "\(name)")
        }
    }
}
#endif
