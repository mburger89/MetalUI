import Testing
import Foundation
import Metal
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What focused values cost (ruling `FCV-H`, record 476): a window that writes none costs master's element requests and
// allocations exactly, a window that writes some costs no request and a few allocations, and a bar that reads none
// costs what it did. The "without" literals were measured on master `b70544ee` and on this branch (equal).

private struct CostKey: FocusedValueKey { typealias Value = String }
extension FocusedValues {
    fileprivate var cost: String? {
        get { self[CostKey.self] }
        set { self[CostKey.self] = newValue }
    }
}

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

@MainActor private func plainTree() -> some Element {
    Box {
        Box().frame(width: px(20), height: px(20)).focusable()
        Box().frame(width: px(20), height: px(20)).focusable()
        Box().frame(width: px(20), height: px(20))
    }
}

/// **C1** A window without the modifiers: the idle frame's requests and allocations, literal (master's). These
/// equal master's, measured by the same bodies at `b70544ee` (6 requests, 504 allocations; the bar 166).
@MainActor @Test func aWindowWithoutFocusedValuesCostsWhatMasterCosts() throws {
    let c = try idleFrame { plainTree() }
    #expect(c == Counts(requests: 6, allocations: 504), "\(c)")
}

/// **C2** The same window with a scene value on the root and a value on each focusable: no more requests, and the
/// allocations it adds are pinned.
@MainActor @Test func aWindowWithFocusedValuesCostsNoRequestAndAFewAllocations() throws {
    let plain = try idleFrame { plainTree() }
    let with = try idleFrame {
        Box {
            Box().frame(width: px(20), height: px(20)).focusable().focusedValue(\.cost, "a")
            Box().frame(width: px(20), height: px(20)).focusable().focusedValue(\.cost, "b")
            Box().frame(width: px(20), height: px(20))
        }.focusedSceneValue(\.cost, "scene")
    }
    #expect(with.requests == plain.requests, "no element request: \(with) against \(plain)")
    #expect(with.allocations == 542, "the three writes cost 38 allocations over master's 504: \(with)")
}

/// **C3** A bar that declares no `@FocusedValue` costs what it did (166 allocations, master's, measured on `b70544ee`; 165 since
/// record 527, a wider menu item growing its array once less), and one
/// that declares one costs a bounded number: the scope resolves when the first wrapper is made. Mutation M9: resolve
/// in `FocusedValuesScope.run` (not when a wrapper is made) -- the no-read arm moves.
@MainActor @Test func aBarThatReadsNoFocusedValueResolvesNone() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let platform = FakePlatform(device: device)
    let app = App(platform: platform)
    _ = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Box().frame(width: px(20), height: px(20)).focusedSceneValue(\.cost, "x")
    }
    app.commands { CommandMenu("T") { Button("plain") {} } }
    _ = app.menuBarContent()
    let without = try #require(countAllocations { _ = app.evaluateMenuBar() })
    app.commands { CommandMenu("T") { @FocusedValue(\.cost) var cost; Button("v=\(cost ?? "nil")") {} } }
    _ = app.menuBarContent()
    let reading = try #require(countAllocations { _ = app.evaluateMenuBar() })
    #expect(without == 165, "master's evaluation, no resolution: \(without)")
    #expect(reading == 185, "a declared read resolves once, 20 over the bar's 165: \(reading)")
}
