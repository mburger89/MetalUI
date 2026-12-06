import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record (Task 8), `UK-H`: safe areas. The expected frames are the SwiftUI probe's (`docs/probes/swiftui-ios-safe-area.swift`,
// arms `IOS-A1`..`A9`) from its **iPhone Air** run: a 420 x 912 window with insets top 68, bottom 34, leading and trailing 0.
// The probe's text and row contents are fixed-size colours here (the harness's text is not San Francisco), so only the
// layout numbers the arm is about are compared.

private let airSize = sz(420, 912)
private let airInsets = Edges(top: Pixels(68), right: Pixels(0), bottom: Pixels(34), left: Pixels(0))

private struct Arm<Body: ElementGroup>: Component {
    let body: @MainActor () -> Body
    var content: some ElementGroup { body() }
}

@MainActor private func airWindow<Body: ElementGroup>(
    size: Size<Pixels> = airSize, insets: Edges<Pixels> = airInsets,
    @ElementBuilder _ body: @escaping @MainActor () -> Body) throws -> TestWindow {
    let w = try harnessWindow(size: size) { VStack(spacing: 0) { Arm(body: body) } }
    w.setSafeAreaInsets(insets)
    return w
}

private func xywh(_ b: Bounds<Pixels>) -> [Float] {
    [b.origin.x.value, b.origin.y.value, b.size.width.value, b.size.height.value]
}

@MainActor private func frame(_ w: TestWindow, _ id: String) throws -> [Float] { xywh(try w.frame(ofID: id)) }

/// The device bounds of every rect the last frame painted, as (x, y, width, height).
@MainActor private func painted(_ w: TestWindow) -> [[Float]] { w.scene.rects.map(MetalUITestingTests.xywh) }

@MainActor private func rowRects(_ w: TestWindow) -> [MUIRect] { w.scene.rects.filter { $0.bounds.size.height == 44 } }

@MainActor private func rows() -> some ProposalElementGroup {
    VStack(spacing: 0) {
        ForEach(0..<40) { index in Color.blue.frame(height: Pixels(44)).id(index == 0 ? "row0" : "row\(index)") }
    }
}

// MARK: Arms

/// **IOS-A1: a root `Color` is laid out inside the safe area.** Mutation: no `SafeAreaRootLayout` wrap in `computeRootLayout`.
@Test @MainActor func iosA1ARootColorLaysOutInsideTheSafeArea() throws {
    let w = try airWindow { Color.red.id("color") }
    #expect(try frame(w, "color") == [0, 68, 420, 810])
}

/// **IOS-A2: `.ignoresSafeArea()` fills the window.** Mutation: `IgnoringSafeAreaLayout` places the child at its bounds.
@Test @MainActor func iosA2IgnoresSafeAreaFillsTheWindow() throws {
    let w = try airWindow { Color.red.id("color").ignoresSafeArea() }
    #expect(try frame(w, "color") == [0, 0, 420, 912])
}

/// **IOS-A3: a root `VStack { content; Spacer }` starts at the top inset and fills down to the bottom one.**
/// Mutation: the root centred in the whole window.
@Test @MainActor func iosA3ARootStackStartsAtTheTopInset() throws {
    let w = try airWindow {
        VStack(spacing: 0) { Color.clear.frame(width: Pixels(30), height: Pixels(20)).id("text"); Spacer() }.id("vstack")
    }
    #expect(try frame(w, "text") == [195, 68, 30, 20])
    #expect(try frame(w, "vstack") == [195, 68, 30, 810])
}

/// **IOS-A4a: `.background(Color)` and the shape-style overloads extend under both bars while the stack keeps its frame.**
/// Mutations: `ModifiedContent`'s `.background` painting `bounds` (the colour overload goes red); no `extendsUnderBars` (the shape-style one).
@Test @MainActor func iosA4aABackgroundColourGoesUnderTheBars() throws {
    let w = try airWindow {
        VStack(spacing: 0) { Color.clear.frame(width: Pixels(30), height: Pixels(20)); Spacer() }.id("vstack").background(Color.red)
    }
    #expect(try frame(w, "vstack") == [195, 68, 30, 810])
    #expect(painted(w).contains([195, 0, 30, 912]), "\(painted(w))")
    #expect(!painted(w).contains([195, 68, 30, 810]))
}

@Test @MainActor func iosA4aAShapeStyleBackgroundGoesUnderTheBars() throws {
    let w = try airWindow {
        VStack(spacing: 0) { Color.clear.frame(width: Pixels(30), height: Pixels(20)); Spacer() }.id("vstack")
            .background(AnyShapeStyle(Color.red))
    }
    #expect(try frame(w, "vstack") == [195, 68, 30, 810])
    #expect(painted(w).contains([195, 0, 30, 912]), "\(painted(w))")
}

/// **IOS-A4b: `.background { view }` stops at the safe area.** Mutation: the view overload set `extendsUnderBars`.
@Test @MainActor func iosA4bAViewBackgroundStopsAtTheSafeArea() throws {
    let w = try airWindow {
        VStack(spacing: 0) { Color.clear.frame(width: Pixels(30), height: Pixels(20)); Spacer() }.id("vstack")
            .background { Color.red.id("fill") }
    }
    #expect(try frame(w, "fill") == [195, 68, 30, 810])
    #expect(painted(w).contains([195, 68, 30, 810]) && !painted(w).contains([195, 0, 30, 912]))
}

/// **IOS-A5: a root scroller keeps its frame on the safe region (row 0 at 68) and clips to the whole window, so its
/// content scrolls under both bars.** Mutation: `Frame.scrollClip` returning the viewport.
@Test @MainActor func iosA5ARootScrollerClipsToTheWholeWindow() throws {
    let w = try airWindow { ProposalScrollView { rows() }.id("scroll") }
    #expect(try frame(w, "scroll") == [0, 68, 420, 810])
    #expect(try frame(w, "row0") == [0, 68, 420, 44])
    for rect in rowRects(w) {
        #expect([rect.contentMask.origin.x, rect.contentMask.origin.y, rect.contentMask.size.width, rect.contentMask.size.height] == [0, 0, 420, 912])
    }
    w.scroll(at: pt(200, 400), byDeltaX: 0, deltaY: -50)
    #expect(rowRects(w).allSatisfy { $0.contentMask.origin.y == 0 && $0.contentMask.size.height == 912 })
}

/// The flex `ScrollView` the apps use takes the same clip. Mutation: `ScrollView`'s two clip sites unchanged.
@Test @MainActor func iosA5TheFlexScrollViewClipsToTheWholeWindowToo() throws {
    let w = try airWindow { ScrollView { rows() }.id("scroll") }
    #expect(!rowRects(w).isEmpty)
    for rect in rowRects(w) {
        #expect([rect.contentMask.origin.y, rect.contentMask.size.height] == [0, 912])
    }
}

/// **IOS-A6: `safeAreaInset(edge: .bottom)` puts the bar on the bottom safe edge, the scroller ends 8 points above it,
/// and the scroller's clip reaches the window's bottom.** Mutations: spacing 0 (the scroll frame is 760); the inset's
/// line not moved (the clip stops at 878).
@Test @MainActor func iosA6ASafeAreaInsetPutsTheBarOnTheEdge() throws {
    let w = try airWindow {
        ProposalScrollView { rows() }.id("scroll").safeAreaInset(edge: .bottom) { Color.blue.frame(height: Pixels(50)).id("bar") }
    }
    #expect(try frame(w, "bar") == [0, 828, 420, 50])
    #expect(try frame(w, "scroll") == [0, 68, 420, 752])
    #expect(try frame(w, "row0") == [0, 68, 420, 44])
    #expect(rowRects(w).allSatisfy { $0.contentMask.origin.y == 0 && $0.contentMask.size.height == 912 })
}

/// **IOS-A7a: `safeAreaPadding(20)` insets the child by 20 inside the safe area.** Mutation: the padding as zero.
@Test @MainActor func iosA7aSafeAreaPaddingInsetsTheChild() throws {
    let w = try airWindow { Color.red.id("color").safeAreaPadding(Pixels(20)) }
    #expect(try frame(w, "color") == [20, 88, 380, 770])
}

/// **IOS-A7b: a scroller under `safeAreaPadding(20)` is inside the padding and clips to the window.** Mutation: the
/// padding's lines not moved (the clip's top is 68).
@Test @MainActor func iosA7bAScrollerUnderSafeAreaPaddingClipsToTheWindow() throws {
    let w = try airWindow { ProposalScrollView { rows() }.id("scroll").safeAreaPadding(Pixels(20)) }
    #expect(try frame(w, "scroll") == [20, 88, 380, 770])
    #expect(try frame(w, "row0") == [20, 88, 380, 44])
    #expect(rowRects(w).allSatisfy { [$0.contentMask.origin.x, $0.contentMask.origin.y, $0.contentMask.size.width, $0.contentMask.size.height] == [0, 0, 420, 912] })
}

@MainActor private func stack(ignoring: Edge.Set?, atTop: Bool, first: Bool) -> some ProposalElementGroup {
    VStack(spacing: 0) {
        if atTop {
            if first {
                if let ignoring { Color.gray.frame(height: Pixels(100)).id("first").ignoresSafeArea(edges: ignoring) }
                else { Color.gray.frame(height: Pixels(100)).id("first") }
                Color.orange.frame(height: Pixels(100)).id("second")
            } else {
                Color.gray.frame(height: Pixels(100)).id("first")
                if let ignoring { Color.orange.frame(height: Pixels(100)).id("second").ignoresSafeArea(edges: ignoring) }
                else { Color.orange.frame(height: Pixels(100)).id("second") }
            }
            Spacer()
        } else {
            Spacer()
            if let ignoring { Color.gray.frame(height: Pixels(100)).id("last").ignoresSafeArea(edges: ignoring) }
            else { Color.gray.frame(height: Pixels(100)).id("last") }
        }
    }
}

/// **IOS-A8a/b: `.ignoresSafeArea(edges: .top)` on a child that is not at the edge changes nothing.** Mutation: growth
/// by the full inset whatever the position.
@Test @MainActor func iosA8aAnIgnoringChildNotAtTheEdgeChangesNothing() throws {
    let a = try airWindow { stack(ignoring: .top, atTop: true, first: false) }
    let b = try airWindow { stack(ignoring: nil, atTop: true, first: false) }
    #expect(try frame(a, "first") == [0, 68, 420, 100] && frame(a, "second") == [0, 168, 420, 100])
    #expect(try frame(b, "first") == [0, 68, 420, 100] && frame(b, "second") == [0, 168, 420, 100])
}

/// **IOS-A8c: the first child ignoring the top moves up to y = 0 at its own height, its sibling stays.** Mutation:
/// the child centred in the grown rect (y = 34).
@Test @MainActor func iosA8cTheFirstChildMovesUpAndItsSiblingStays() throws {
    let w = try airWindow { stack(ignoring: .top, atTop: true, first: true) }
    #expect(try frame(w, "first") == [0, 0, 420, 100])
    #expect(try frame(w, "second") == [0, 168, 420, 100])
}

/// **IOS-A8d (iPhone Air arm): the last child, at the bottom edge, ignoring the bottom is placed against the window's
/// bottom (y = 812), 100 tall: a fixed child is anchored to the side it grew toward.** Mutation: anchoring centred.
@Test @MainActor func iosA8dTheLastChildIsAnchoredToTheBottomEdge() throws {
    let w = try airWindow { stack(ignoring: .bottom, atTop: false, first: false) }
    #expect(try frame(w, "last") == [0, 812, 420, 100])
}

/// **IOS-A8e: a child that is not at the bottom edge ignoring the bottom changes nothing.** Mutation: as `A8a`.
@Test @MainActor func iosA8eAFirstChildIgnoringTheBottomChangesNothing() throws {
    let w = try airWindow {
        VStack(spacing: 0) { Color.gray.frame(height: Pixels(100)).id("first").ignoresSafeArea(edges: .bottom); Spacer() }
    }
    #expect(try frame(w, "first") == [0, 68, 420, 100])
}

/// A landscape-shaped arm by symmetry (not probed): a first child of a row, ignoring `.leading`, grows to the window's
/// left edge and is anchored there. Mutation: leading read as trailing.
@Test @MainActor func aLeadingInsetIsIgnoredTowardTheLeadingEdge() throws {
    let landscape = Edges(top: Pixels(0), right: Pixels(59), bottom: Pixels(21), left: Pixels(59))
    let w = try airWindow(size: sz(912, 420), insets: landscape) {
        HStack(spacing: 0) { Color.gray.frame(width: Pixels(100)).id("a").ignoresSafeArea(edges: .leading); Spacer() }
    }
    #expect(try frame(w, "a") == [0, 0, 100, 399])
}

// MARK: GeometryProxy.safeAreaInsets (probe `A9`)

private final class InsetsLog { var values: [EdgeInsets] = [] }

private func report(_ log: InsetsLog) -> (GeometryProxy) -> EdgeInsets { { $0.safeAreaInsets } }

/// **IOS-A9a: a root geometry scope reports the window's insets 68 / 34.** Mutation: the proxy reports zero.
@Test @MainActor func iosA9aTheRootReportsTheWindowInsets() throws {
    let log = InsetsLog()
    let w = try airWindow { Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) } }
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(0), bottom: Pixels(34), trailing: Pixels(0)), "\(log.values)")
    _ = w
}

/// **IOS-A9b: a scope inside a full-screen `.ignoresSafeArea()` container reports 0 on every edge** (the content of an
/// ignoring node sees depth 0 on the edges it ignored). Mutation: the lines of the ignoring node's child recorded as the window's.
@Test @MainActor func iosA9bAScopeInsideAnIgnoringContainerReportsZero() throws {
    let log = InsetsLog()
    let w = try airWindow {
        ZStack { Color.clear.id("inner").onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) } }.ignoresSafeArea()
    }
    #expect(log.values.last == EdgeInsets(), "\(log.values)")
    #expect(try frame(w, "inner") == [0, 0, 420, 912])
}

/// **IOS-A9c: the second child of a stack reports top 0 and bottom 34.** Mutation: every node reports the window's insets.
@Test @MainActor func iosA9cASecondChildReportsOnlyTheEdgeItTouches() throws {
    let log = InsetsLog()
    _ = try airWindow {
        VStack(spacing: 0) {
            Color.gray.frame(height: Pixels(100))
            Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }
        }
    }
    #expect(log.values.last == EdgeInsets(top: Pixels(0), leading: Pixels(0), bottom: Pixels(34), trailing: Pixels(0)), "\(log.values)")
}

// MARK: Desktop and rotation

private struct ZeroFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Text("Safe area")
            Button("One") {}
            Menu("Mode") { Button("One") {}; Button("Two") {} }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

/// **A window with zero insets lays out as before, and an idle frame costs what it cost before** (the scene-phase fixture:
/// 10 element requests, 1415 allocations, measured at the parent commit); the modifiers are transparent without insets, and
/// explicit zero insets equal none. Mutation: stamping the key unconditionally (the root gains a layout node).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func zeroInsetsLayOutAsBefore() throws {
    func make(zero: Bool) throws -> TestWindow {
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { ZeroFixture() } }
        if zero { w.setSafeAreaInsets(Edges(all: Pixels(0))) }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try make(zero: false)
    let w = try make(zero: false)
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == 10, "requests \(w.lastFrameWork.elementRequests)")
    #if canImport(Darwin)
    #expect(allocations <= 1415, "allocations \(allocations)")
    #endif
    let explicit = try make(zero: true)
    #expect(explicit.scene.rects.map(MetalUITestingTests.xywh) == w.scene.rects.map(MetalUITestingTests.xywh))
    // The modifiers are no-ops (or plain layouts) on a window with no insets.
    let plain = try harnessWindow { VStack(spacing: 0) { Arm { Color.red.id("color") } } }
    let ignoring = try harnessWindow { VStack(spacing: 0) { Arm { Color.red.id("color").ignoresSafeArea() } } }
    #expect(try frame(plain, "color") == frame(ignoring, "color"))
}

/// **Rotating the window (new size, new insets) on a retained tree updates the scroller's clip and the background's growth
/// on the next frame.** Mutation: the clip or the fill cached from the first frame.
@Test @MainActor func aRotationUpdatesTheClipAndTheBackgroundGrowth() throws {
    let w = try airWindow {
        VStack(spacing: 0) {
            ProposalScrollView { rows() }.id("scroll")
        }.id("stack").background(Color.red)
    }
    #expect(painted(w).contains([0, 0, 420, 912]))
    #expect(rowRects(w).allSatisfy { $0.contentMask.size.height == 912 })
    let landscape = Edges(top: Pixels(0), right: Pixels(59), bottom: Pixels(21), left: Pixels(59))
    w.resize(to: sz(912, 420))
    w.setSafeAreaInsets(landscape)
    #expect(try frame(w, "stack") == [59, 0, 794, 399])
    #expect(painted(w).contains([0, 0, 912, 420]), "\(painted(w))")
    let landscapeRows = rowRects(w)
    #expect(!landscapeRows.isEmpty)
    for rect in landscapeRows {
        #expect([rect.contentMask.origin.x, rect.contentMask.origin.y, rect.contentMask.size.width, rect.contentMask.size.height] == [0, 0, 912, 420])
    }
    w.setSafeAreaInsets(Edges(all: Pixels(0)))
    #expect(try frame(w, "stack") == [0, 0, 912, 420])
}

private struct RetainedScroller: Component, @MainActor Equatable {
    var content: some ElementGroup { ProposalScrollView { rows() }.id("scroll") }
}

private struct RetainedBackdrop: Component, @MainActor Equatable {
    var content: some ElementGroup { VStack(spacing: 0) { Color.clear.frame(height: Pixels(10)); Spacer() }.background(Color.red) }
}

/// **An `Equatable` occurrence (retained across frames) holding a scroller and a background still follows a rotation:** its
/// replayed prepaint and paint must not carry the previous insets' clip or fill. Mutation: none needed beyond `M3`/`M4`
/// (the tests above); this pins the retained path itself (the verify-mode run traps on a stale replay).
@Test @MainActor func aRetainedOccurrenceFollowsARotation() throws {
    let w = try airWindow { ZStack { RetainedBackdrop(); RetainedScroller() } }
    #expect(rowRects(w).allSatisfy { $0.contentMask.size.height == 912 })
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.resize(to: sz(912, 420))
    w.setSafeAreaInsets(Edges(top: Pixels(0), right: Pixels(59), bottom: Pixels(21), left: Pixels(59)))
    #expect(!rowRects(w).isEmpty)
    #expect(rowRects(w).allSatisfy { [$0.contentMask.origin.x, $0.contentMask.size.width, $0.contentMask.size.height] == [0, 912, 420] })
    #expect(painted(w).contains([0, 0, 912, 420]), "\(painted(w))")
    w.setSafeAreaInsets(Edges(all: Pixels(0)))
    #expect(rowRects(w).allSatisfy { $0.contentMask.size.height == 420 && $0.contentMask.size.width == 912 })
}

/// **The legacy `Column`/`Box` background (the default demo's root) goes under the bars too, as a shape-style one does
/// (`A4a`); a plain desktop window paints it at the frame.** Mutation: drop the `paintNode` line in `Stack.paint`.
@Test @MainActor func aLegacyColumnBackgroundGoesUnderTheBars() throws {
    func root() -> some Element {
        Column(gap: Pixels(12)) { Box().frame(height: Pixels(20)) }.alignItems(.stretch).padding(Pixels(16)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
    }
    let w = try harnessWindow(size: airSize) { root() }
    w.setSafeAreaInsets(airInsets)
    #expect(painted(w).contains([0, 0, 420, 912]), "\(painted(w))")
    let plain = try harnessWindow(size: airSize) { root() }
    #expect(painted(plain).contains([0, 0, 420, 912]), "plain \(painted(plain))")
    #expect(!painted(plain).contains([0, 68, 420, 810]))
}
