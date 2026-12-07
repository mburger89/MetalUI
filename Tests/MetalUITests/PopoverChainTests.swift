import Testing
import MetalUITesting
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// `.popover` chained on one element, legacy vocabulary (ruling `MN-AX`, record 485; probe
// `docs/probes/swiftui-popover-chain.swift`). Every test runs a real `Window` on a 400 x 400 `FakePlatformWindow`.

@MainActor
private final class ChainLog {
    var a = false
    var b = false
    var item: ChainItem?
    var entries: [String] = []
}

private struct ChainItem: Identifiable { let id: Int }

private func px(_ v: Float) -> Pixels { Pixels(v) }

@MainActor private func aBinding(_ log: ChainLog) -> Binding<Bool> {
    Binding(get: { log.a }, set: { log.a = $0; log.entries.append("a=\($0)") })
}

@MainActor private func bBinding(_ log: ChainLog) -> Binding<Bool> {
    Binding(get: { log.b }, set: { log.b = $0; log.entries.append("b=\($0)") })
}

@MainActor private func itemBinding(_ log: ChainLog) -> Binding<ChainItem?> {
    Binding(get: { log.item }, set: { log.item = $0; log.entries.append("item=\($0.map { "\($0.id)" } ?? "nil")") })
}

/// A 100 x 50 button counting its presses in `@State`, logging each count.
private struct ChainCounter: Component {
    @State var n = 0
    let log: ChainLog

    var content: some ElementGroup {
        Button("Count") { n += 1; log.entries.append("n=\(n)") }.frame(width: Pixels(100), height: Pixels(50))
    }
}

@MainActor private func placed<A: Element>(_ anchor: A) -> some Element {
    Column {
        Box().frame(width: px(1), height: px(190))
        Row {
            Box().frame(width: px(150), height: px(1))
            anchor
            Box().frame(width: px(150), height: px(1))
        }
    }
}

@MainActor private func chainWindow(_ log: ChainLog) throws -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let (window, platform) = try makeFakeWindow(device: device, size: 400, startsDisplayLink: false) {
        placed(Row { ChainCounter(log: log) }
            .popover(isPresented: aBinding(log)) { Box().frame(width: px(60), height: px(30)) }
            .popover(isPresented: bBinding(log)) { Box().frame(width: px(90), height: px(30)) })
    }
    window.recordsElementBounds = true
    settle(window)
    return (window, platform)
}

@MainActor private func settle(_ window: Window) {
    // Twice: a dismissal written after a frame (`supersedeChainedPopovers`) shows in the next one, and the test
    // log's bindings do not request it as `@State`'s do.
    for _ in 0..<2 {
        window.setNeedsRedraw()
        for _ in 0..<8 where window.needsRedraw { window.drawFrameIfNeeded() }
    }
}

/// The widths of the open popovers' chrome (60 + 24 padding, 90 + 24), topmost last.
@MainActor private func openWidths(_ window: Window) -> [Float] {
    window.lastOpenPopovers.map { $0.bounds.size.width.value }
}

/// **Each popover opens by itself** (probe `P0`, `P1`). Mutation **MC1**: drop the second overload's `presented:`
/// closure (`isPresented` ignored), so `b` never opens.
@MainActor
@Test func eachChainedPopoverOpensOnItsOwn() throws {
    let log = ChainLog()
    let (window, _) = try chainWindow(log)
    #expect(openWidths(window).isEmpty)
    log.a = true
    settle(window)
    #expect(openWidths(window) == [84])
    log.a = false
    settle(window)
    log.b = true
    settle(window)
    #expect(openWidths(window) == [114])
    withExtendedLifetime(window) {}
}

/// **An outer popover opened while an inner one is open dismisses it through its binding** (probe `S1`): `a` open,
/// then `b` writes `a = false` once and leaves `b` shown. Mutation **MC2**: delete the `supersedeChainedPopovers`
/// call in `Window.swift`.
@MainActor
@Test func anOuterPopoverOpenedLaterDismissesTheInnerOne() throws {
    let log = ChainLog()
    let (window, _) = try chainWindow(log)
    log.a = true
    settle(window)
    log.entries.removeAll()
    log.b = true
    settle(window)
    #expect(!log.a && log.b)
    #expect(log.entries == ["a=false"], "written once, through its binding")
    #expect(openWidths(window) == [114])
    withExtendedLifetime(window) {}
}

/// **An inner popover opened while the outer one is open is refused and the outer one dismissed with it** (probe
/// `S2`: `b` open, then `a`: both written false). Mutation **MC5**: drop the `dismiss(new)` after `dismiss(other)`.
@MainActor
@Test func anInnerPopoverOpenedAfterTheOuterClosesBoth() throws {
    let log = ChainLog()
    let (window, _) = try chainWindow(log)
    log.b = true
    settle(window)
    log.entries.removeAll()
    log.a = true
    settle(window)
    #expect(!log.a && !log.b)
    #expect(Set(log.entries) == ["a=false", "b=false"])
    #expect(openWidths(window).isEmpty)
    withExtendedLifetime(window) {}
}

/// **Both written in one turn show the outer popover only** (probe `B1`, `B2`: SwiftUI keeps both bindings true and
/// shows the outer; MetalUI writes the inner one false, divergence 259). Mutation **MC6**: make the
/// `descends(other.id, from: new.id)` arm a no-op (two chromes at once).
@MainActor
@Test func bothOpenedInOneTurnShowOnlyTheOuterPopover() throws {
    let log = ChainLog()
    let (window, _) = try chainWindow(log)
    log.a = true
    log.b = true
    settle(window)
    #expect(openWidths(window) == [114])
    #expect(log.b && !log.a)
    withExtendedLifetime(window) {}
}

/// **`item:` mixes with `isPresented:`** (probe `S3`, `S4`): opening the item while `a` is open writes `a = false`, and `a` opened under the item closes both.
/// Mutation **MC3**: `consumesAnchorPress` false on an item popover (it is not superseded).
@MainActor
@Test func anItemPopoverAndABooleanOneSupersedeEachOther() throws {
    let log = ChainLog()
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let (window, _) = try makeFakeWindow(device: device, size: 400, startsDisplayLink: false) {
        placed(Box().frame(width: px(100), height: px(50))
            .popover(isPresented: aBinding(log)) { Box().frame(width: px(60), height: px(30)) }
            .popover(item: itemBinding(log)) { _ in Box().frame(width: px(90), height: px(30)) })
    }
    settle(window)
    log.a = true
    settle(window)
    log.item = ChainItem(id: 3)
    settle(window)
    #expect(log.a == false && log.item?.id == 3)
    #expect(openWidths(window) == [114])
    log.a = true
    settle(window)
    #expect(log.item == nil && !log.a, "an inner one opened under the open item closes both (`S4`)")
    #expect(openWidths(window).isEmpty)
    withExtendedLifetime(window) {}
}

/// **The anchor keeps its `@State` through either popover opening and closing** (`MN-AX` item 2): the counter
/// reads 3 after three presses with the popovers toggled between them. Mutation **MC4**: give the second wrapper
/// its content at a different cursor (the counter's identity moves and restarts at 1).
@MainActor
@Test func theAnchorsStateSurvivesEitherPopoverToggling() throws {
    let log = ChainLog()
    let (window, platform) = try chainWindow(log)
    func press() {
        platform.simulateInput(.mouseDown(MouseEvent(position: Point(x: px(200), y: px(295)))))
        platform.simulateInput(.mouseUp(MouseEvent(position: Point(x: px(200), y: px(295)))))
        settle(window)
    }
    func anchorIDs() -> Set<GlobalElementID> {
        Set(window.lastElementBounds.filter { $0.value.size.width.value == 100 && $0.value.size.height.value == 50 }.keys)
    }
    let closedIDs = anchorIDs()
    try #require(!closedIDs.isEmpty)
    press()
    log.a = true; settle(window)
    #expect(closedIDs.isSubset(of: anchorIDs()), "the anchor's ids are the same with `a` open")
    log.a = false; settle(window)
    press()
    log.b = true; settle(window)
    #expect(closedIDs.isSubset(of: anchorIDs()), "and with `b` open")
    log.b = false; settle(window)
    press()
    #expect(log.entries.filter { $0.hasPrefix("n=") } == ["n=1", "n=2", "n=3"])
    withExtendedLifetime(window) {}
}

/// **A single popover is the same wrapper and costs what it did** (`MN-AX` item 3): a closed and an open
/// one-popover window request the same elements as a chained one with its second popover closed, less the second
/// wrapper's own level, and the supersede pass reads nothing while one popover is open.
@MainActor
@Test func aSingleOpenPopoverRunsNoSupersedePass() throws {
    let log = ChainLog()
    let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400))) {
        placed(Box().frame(width: px(100), height: px(50))
            .popover(isPresented: aBinding(log)) { Box().frame(width: px(60), height: px(30)) })
    }
    defer { withExtendedLifetime(w) {} }
    func steady() -> Int {
        for _ in 0..<3 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
        return w.lastFrameWork.elementRequests
    }
    let closed = steady()
    log.a = true
    _ = steady()
    let open = steady()
    print("MN-AX single popover: closed \(closed) open \(open) entries \(log.entries)")
    #expect(log.entries.isEmpty, "nothing is written while one popover is open")
    #expect(closed == 9 && open == 14)
}
