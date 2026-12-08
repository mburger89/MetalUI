import Testing
import Foundation
import Metal
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What sheets cost (ruling `SV-BB`, record 484): a window with no sheet costs master's element requests and allocations
// exactly (the closed-popover tree below stands for every shared path a sheet touched: the presentation modifier, the
// popover stage, the frame adoption, the post-frame reconcile), and a closed `.sheet` costs what a closed `.popover` costs.
// The literals were measured on master `4694a3f5` and on this branch (equal).

private func px(_ v: Float) -> Pixels { Pixels(v) }

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

/// An idle frame of a window over `content`: five redraws, then one redraw's element requests and allocations.
@MainActor private func idleFrame<R: Element>(_ content: @escaping @MainActor () -> R) throws -> Counts {
    let w = try TestWindow(size: Size(width: px(200), height: px(200))) { content() }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

/// An idle frame after a key press and a click that reach nothing: the input stages a sheet changed (`dispatchPopovers`'s
/// pointer and Escape arms, the key stages behind it).
@MainActor private func inputFrame<R: Element>(_ content: @escaping @MainActor () -> R) throws -> Counts {
    let w = try TestWindow(size: Size(width: px(200), height: px(200))) { content() }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations {
        w.typeKey(.escape)
        w.click(at: Point(x: px(150), y: px(150)))
        w.window.setNeedsRedraw(); w.advance(by: 0.05)
    })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

@MainActor private func closed() -> Binding<Bool> { Binding(get: { false }, set: { _ in }) }

@MainActor private func tree() -> some Element {
    Box {
        Box().frame(width: px(20), height: px(20)).focusable()
        Box().frame(width: px(20), height: px(20)).popover(isPresented: closed()) { Box().frame(width: px(10), height: px(10)) }
        Box().frame(width: px(20), height: px(20))
    }
}

/// **C1** No sheet: the idle frame and an unclaimed Escape frame, literal (master's, measured by the same bodies at
/// `4694a3f5`).
@MainActor @Test func aWindowWithNoSheetCostsWhatMasterCosts() throws {
    let idle = try idleFrame { tree() }
    let input = try inputFrame { tree() }
    #expect(idle.requests == 6, "\(idle)")
    #expect(idle.allocations <= 476, "master's 476: \(idle)")
    #expect(input.requests == 6, "\(input)")
    #expect(input.allocations <= 1741, "master's 1741: \(input)")
}
