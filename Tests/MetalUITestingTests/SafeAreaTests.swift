import Foundation
@testable import MetalUI
import MetalUICore
import MetalUILayout
import MetalUIDemoContent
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
/// (`A4a`); a plain desktop window paints it at the frame.** Mutation: drop `growing:` in the legacy layer decoration (`ModifiedContent`) and in `Box`/`Stack`.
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

// MARK: Fix round 1

private func physical(_ top: Float, _ right: Float, _ bottom: Float, _ left: Float) -> Edges<Pixels> {
    Edges(top: Pixels(top), right: Pixels(right), bottom: Pixels(bottom), left: Pixels(left))
}

/// **C1: the safe-area table does not outlive its layout.** A window that had insets 68 / 34 and then none reports the
/// view at y = 68 as touching nothing, and a background whose rect is 68..878 stays there. Mutation: drop the clear in
/// `Frame.computeRootLayout` (the stale lines make the proxy report 68 and the fill grow to the window).
@Test @MainActor func theTableDoesNotOutliveItsInsets() throws {
    let log = InsetsLog()
    let w = try airWindow {
        VStack(spacing: 0) {
            Color.gray.frame(height: Pixels(68))
            Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }.frame(height: Pixels(810)).id("view")
                .background(Color.red)
            Spacer()
        }
    }
    _ = w   // phase one only installs a table whose lines are 68 and 878
    w.setSafeAreaInsets(Edges(all: Pixels(0)))
    #expect(try frame(w, "view") == [0, 68, 420, 810])
    #expect(log.values.last == EdgeInsets(), "\(log.values)")
    #expect(painted(w).contains([0, 68, 420, 810]) && !painted(w).contains { $0[1] == 0 && $0[3] > 810 }, "\(painted(w))")
}

/// **I1/I4: only a `Box` or `Stack` fill that is square, borderless and plain grows.** A rounded root fill, a `Text`'s and a
/// `ProgressView`'s decorations at the top line stay in the safe region. Mutation: drop the `growsUnderBars` test.
@Test @MainActor func onlyASquarePlainBoxFillGrows() throws {
    let rounded = try airWindow {
        Column(gap: Pixels(0)) { Box().frame(height: Pixels(20)) }.alignItems(.stretch).frame(maxWidth: .infinity, maxHeight: .infinity)
            .cornerRadius(Pixels(12)).background(.background)
    }
    #expect(!painted(rounded).contains { $0[1] == 0 && $0[3] >= 900 }, "\(painted(rounded))")
    let others = try airWindow {
        VStack(spacing: 0) {
            ProgressView(value: 0.5)
            Text("top").background(.accent)
            Spacer()
        }
    }
    #expect(painted(others).allSatisfy { $0[1] >= 68 && $0[1] + $0[3] <= 878 }, "\(painted(others))")
}

/// **I2: right-to-left, one arm per modifier (the engine reflects a custom layout's placements, `LD-A`).** `leading` is the
/// right edge. Mutations: the pre-mirror in `put` dropped (each lands on the left).
@Test @MainActor func safeAreaPaddingLeadingIsTheRightUnderRightToLeft() throws {
    let w = try airWindow(insets: Edges(all: Pixels(0))) {
        Color.red.id("c").safeAreaPadding(.leading, Pixels(20)).environment(\.layoutDirection, .rightToLeft)
    }
    #expect(try frame(w, "c") == [0, 0, 400, 912])
}

@Test @MainActor func aLeadingSafeAreaInsetIsOnTheRightUnderRightToLeft() throws {
    let w = try airWindow(insets: Edges(all: Pixels(0))) {
        Color.red.id("c").safeAreaInset(edge: .leading, spacing: Pixels(0)) { Color.blue.frame(width: Pixels(50)).id("bar") }
            .environment(\.layoutDirection, .rightToLeft)
    }
    #expect(try frame(w, "bar") == [370, 0, 50, 912])
    #expect(try frame(w, "c") == [0, 0, 370, 912])
}

@Test @MainActor func ignoringLeadingIsTheRightEdgeUnderRightToLeft() throws {
    let w = try airWindow(size: sz(912, 420), insets: physical(0, 59, 21, 0)) {
        HStack(spacing: 0) { Color.gray.frame(width: Pixels(100)).id("a").ignoresSafeArea(edges: .leading); Spacer() }
            .environment(\.layoutDirection, .rightToLeft)
    }
    #expect(try frame(w, "a") == [812, 0, 100, 399])
}

/// **I3: a retained occurrence that a sibling's height change moves onto the top line updates its growth and its proxy.**
/// Mutation: drop the `safeAreaTable` refusals (the replay keeps the fill made at the old position).
private final class HeaderHeight { var value: Float = 100 }

private struct TopLineProbe: Component, @MainActor Equatable {
    let log: InsetsLog
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
    var content: some ElementGroup {
        Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }.frame(height: Pixels(400)).background(Color.red)
    }
}

@Test(.enabled(if: !rsVerifying, "a replayed frame is built twice in verify mode")) @MainActor
func aRetainedOccurrenceMovedOntoTheTopLineGrowsAndReports() async throws {
    let header = HeaderHeight()
    let log = InsetsLog()
    let w = try harnessWindow(size: airSize) {
        VStack(spacing: 0) { Color.gray.frame(height: Pixels(header.value)); TopLineProbe(log: log).equatable(); Spacer() }
    }
    w.setSafeAreaInsets(airInsets)
    for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
    await rsSettle()
    #expect(painted(w).contains([0, 168, 420, 400]), "\(painted(w))")
    #expect(log.values.last == EdgeInsets(), "\(log.values)")
    header.value = 0
    w.resetFrameWork()
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.lastFrameWork.retainedTranslationRefusedReasons["safeAreaTable", default: 0] == 1,
            "the refusal is counted by name, once: \(w.lastFrameWork.retainedTranslationRefusedReasons)")
    #expect(painted(w).contains([0, 0, 420, 468]), "\(painted(w))")
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(0), bottom: Pixels(0), trailing: Pixels(0)), "\(log.values)")
}

/// **I5, probe `IOS-A10`: a scroller turns its scroll-axis safe area into its own inset.** Row 0 of a root scroller has a
/// background that stays at (0, 68, 420, 44) and a proxy that reports 0 on the scroll axis; the cross axis is passed on.
/// Mutation: drop the scroll viewport's line removal.
@Test @MainActor func aScrollerContentTouchesNoSafeLineOnItsScrollAxis() throws {
    let log = InsetsLog()
    let w = try airWindow {
        ProposalScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: Pixels(44)).background(Color.red).id("row0")
                    .onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }
                ForEach(1..<40) { _ in Color.blue.frame(height: Pixels(44)) }
            }
        }
    }
    #expect(try frame(w, "row0") == [0, 68, 420, 44])
    #expect(painted(w).contains([0, 68, 420, 44]) && !painted(w).contains([0, 0, 420, 112]), "\(painted(w))")
    #expect(log.values.last == EdgeInsets(), "\(log.values)")
    log.values = []
    let landscape = try airWindow(size: sz(912, 420), insets: physical(0, 59, 21, 59)) {
        ProposalScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: Pixels(44)).onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }
                ForEach(1..<40) { _ in Color.blue.frame(height: Pixels(44)) }
            }
        }
    }
    _ = landscape
    #expect(log.values.last == EdgeInsets(top: Pixels(0), leading: Pixels(59), bottom: Pixels(0), trailing: Pixels(59)), "\(log.values)")
}

/// **Minor: layout (unrounded rects) and paint (rounded rects) agree where an edge is half a point off the line.** The edges are
/// compared rounded, half away from zero, as `roundedRect` stores them, within half a point inclusive: a bottom edge at 877.5
/// touches the line at 878 in both, a top edge at 68.5 (stored 69) touches the line at 68 in neither (a distance of 1). Mutation: compare the unrounded edge (877.5 stops touching).
@Test func anEdgeIsComparedAsStored() {
    let tree = LayoutTree(generation: 1)
    tree.memo = LayoutMemo()
    let node = tree.newNativeSpacer(minLength: 0)
    tree.safeAreaTable = SafeAreaTable(window: LayoutRect(x: 0, y: 0, width: 420, height: 912))
    tree.safeAreaTable?.lines[node.index] = SafeAreaLines(top: 68, left: 0, bottom: 878, right: 420)
    let d = tree.safeAreaDepths(of: node, bounds: LayoutRect(x: 0, y: 68.5, width: 420, height: 809))   // 68.5 .. 877.5
    #expect(d?.bottom == 34 && d?.top == 0, "\(String(describing: d))")
    let stored = tree.safeAreaDepths(of: node, bounds: LayoutRect(x: 0, y: 69, width: 420, height: 809))   // 69 .. 878
    #expect(stored?.bottom == 34 && stored?.top == 0, "\(String(describing: stored))")
}

/// **A fractional inset (a notch's 59.333) still touches: the rounded edge is within half a point of the line.**
@Test @MainActor func aFractionalInsetStillTouches() throws {
    let w = try airWindow(insets: Edges(top: Pixels(59.333), right: Pixels(0), bottom: Pixels(34.333), left: Pixels(0))) {
        Color.red.id("c").ignoresSafeArea()
    }
    #expect(try frame(w, "c") == [0, 0, 420, 912])
}

/// **Minor: `safeAreaPadding()` with no length is the system default, 16 points, on every edge.** Mutation: default 0.
@Test @MainActor func safeAreaPaddingWithNoLengthIsSixteen() throws {
    let w = try airWindow(insets: Edges(all: Pixels(0))) { Color.red.id("c").safeAreaPadding() }
    #expect(try frame(w, "c") == [16, 16, 388, 880])
    let h = try airWindow(insets: Edges(all: Pixels(0))) { Color.red.id("c").safeAreaPadding(.horizontal) }
    #expect(try frame(h, "c") == [16, 0, 388, 912])
}

/// **Minor: the default demo on a window with zero insets (the desktop path) is what ee4ebbfc drew and costs what it did.**
/// Measured on ee4ebbfc with this exact fixture, alone in its process: 87 requests, 19,968 allocations (at most that anywhere), 28 rects, hash 11994905169009135811 over
/// the rects' origin and size bits. Mutation: stamp the key unconditionally in `Window` (see the fix report for the count).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func theDefaultDemoOnAZeroInsetWindowIsWhatItWas() throws {
    let w = try harnessWindow(size: sz(1100, 700)) { demoContent() }
    w.setSafeAreaInsets(Edges(all: Pixels(0)))
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    #if canImport(Darwin)
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #expect(allocations <= 19_968, "allocations \(allocations)")   // 19,968 alone, 19,966 after the wide run: the cache state of the process
    #endif
    #expect(w.lastFrameWork.elementRequests == 87, "requests \(w.lastFrameWork.elementRequests)")
    var hash: UInt64 = 1_469_598_103_934_665_603
    for r in w.scene.rects {
        for v in [r.bounds.origin.x, r.bounds.origin.y, r.bounds.size.width, r.bounds.size.height] {
            hash = (hash ^ UInt64(v.bitPattern)) &* 1_099_511_628_211
        }
    }
    #expect(w.scene.rects.count == 28 && hash == 11_994_905_169_009_135_811, "rects \(w.scene.rects.count) hash \(hash)")
}

/// **A line at x.5 is touched: a 44.5-point bar (no spacing) leaves its content's bottom at 833.5, and the content reports and
/// grows.** The content's rounded bottom edge is 834, half a point off the line. Mutation: `<` instead of `<=` in `touches`.
@Test @MainActor func aHalfPointLineIsTouchedByItsContent() throws {
    let log = InsetsLog()
    let w = try airWindow {
        Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }.background(Color.red)
            .safeAreaInset(edge: .bottom, spacing: Pixels(0)) { Color.blue.frame(height: Pixels(44.5)).id("bar") }
    }
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(0), bottom: Pixels(78.5), trailing: Pixels(0)), "\(log.values)")
    #expect(painted(w).contains([0, 0, 420, 912]), "\(painted(w))")
}

// MARK: Audit and cost (fix round 2)

/// **Framework controls built on a square plain `Box`/`Stack` fill do not go under the bars, as SwiftUI's own do not:** a
/// bordered and a prominent `Button`, a `List` and a `Table` flush with the top line stay inside 68..878. (A control that did
/// grow would be excluded in `Decoration.growsUnderBars`.) Mutation: `growsUnderBars` always true (the rounded ones go).
@Test @MainActor func frameworkControlsAtTheTopLineStayInsideTheSafeArea() throws {
    func inside(_ w: TestWindow, _ what: String) {
        #expect(painted(w).allSatisfy { $0[1] >= 68 && $0[1] + $0[3] <= 878 }, "\(what): \(painted(w).filter { $0[1] < 68 || $0[1] + $0[3] > 878 })")
    }
    let bordered = try airWindow { VStack(spacing: 0) { Button("Go") {}.buttonStyle(.bordered); Spacer() } }
    inside(bordered, "bordered")
    let prominent = try airWindow { VStack(spacing: 0) { Button("Go") {}.buttonStyle(.borderedProminent); Spacer() } }
    inside(prominent, "prominent")
    let plain = try airWindow { VStack(spacing: 0) { Button("Go") {}; Spacer() } }
    inside(plain, "plain button")
    let list = try airWindow {
        ScrollView { List((0..<6).map { AuditItem(id: $0) }, rowHeight: Pixels(30)) { item in Text("row \(item.id)") } }
    }
    inside(list, "list")
    let table = try airWindow {
        Table(CountingRows(30)) {
            TableColumn("A") { r in Text("a\(r.id)") }.width(Pixels(100))
        }
        .tableRowHeight(Pixels(24))
    }
    inside(table, "table")
}

private struct AuditItem: Identifiable { let id: Int }

private struct TranscriptRow: Component, @MainActor Equatable {
    let index: Int
    var content: some ElementGroup {
        HStack(spacing: 8) {
            Color.blue.frame(width: Pixels(24), height: Pixels(24))
            Text("message \(index)")
            Spacer()
        }.frame(height: Pixels(44))
    }
}

#if canImport(Darwin)   // the allocation counter is libmalloc's (`MetalUITestSupport`)
/// **What the safe-area table costs a retained transcript (measuring, not a fix).** The same fixture, a scroller of 60 retained
/// `.equatable()` rows, in a window with insets 68 / 34 and in one with none: an idle frame and one wheel step, element requests
/// and allocations, each pinned as measured (`SA-COST` lines in the fix report and `UK-H`'s "Carried" note the ratio).
/// While a table exists no placement is restored from the memo (the idle ratio); a retained record refuses to translate only where its
/// layout origin moves along a safe line, so a wheel step costs what it does without insets.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func anInsetWindowCostsWhatItCosts() async throws {
    func measure(inset: Bool) async throws -> (idle: (Int, Int), step: (Int, Int)) {
        let w = try harnessWindow(size: airSize) {
            ProposalScrollView { VStack(spacing: 0) { ForEach(0..<60) { index in TranscriptRow(index: index).equatable() } } }
        }
        if inset { w.setSafeAreaInsets(airInsets) }
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        try await w.runUntilIdle()
        w.resetFrameWork()
        let idleAllocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        let idleRequests = w.lastFrameWork.elementRequests
        w.resetFrameWork()
        let stepAllocations = try #require(countAllocations { w.scroll(at: pt(200, 400), byDeltaX: 0, deltaY: -44) })
        return ((idleRequests, idleAllocations), (w.lastFrameWork.elementRequests, stepAllocations))
    }
    let desktop = try await measure(inset: false)
    let inset = try await measure(inset: true)
    // Measured, alone in the process: desktop idle 1 request / 17,499 allocations, step 1 / 22,302; inset idle 1 / 21,548, step 1 / 26,274
    // (1.23x and 1.18x in allocations). Before the narrowing of the translation refusal the inset step cost 361 requests and 80,795
    // allocations; a scroll step moves the offset, never the layout origin, so no record refuses (`safeAreaRefusesMove`).
    #expect(desktop.idle.0 == 1 && desktop.idle.1 <= 17_499, "desktop idle \(desktop.idle)")
    #expect(desktop.step.0 == 1 && desktop.step.1 <= 22_302, "desktop step \(desktop.step)")
    #expect(inset.idle.0 == 1 && inset.idle.1 <= 21_548, "inset idle \(inset.idle)")
    #expect(inset.step.0 == 1 && inset.step.1 <= 26_274, "inset step \(inset.step)")
}
#endif

/// **A row can grow under a scroller (across the scroll axis) and a scroll step keeps it grown without redoing it.** In
/// landscape a row's left and right edges touch the 59-point side lines, so its background goes to the window's sides; a wheel
/// step moves the offset and not the layout origin, so the retained rows replay (no `safeAreaTable` refusal, one element
/// request) and every red fill is still the full window width. Mutation: the fill not grown across the scroll axis (the scroll
/// viewport writing -infinity on all four lines); the refusal arithmetic is pinned by `anInsetWindowCostsWhatItCosts`, `aToggledLeadingBarMovesARetainedOccurrenceAndItIsRedone` and
/// `aRowHoldingANestedScrollerMovedBySiblingAboveIsNotRedone` (this fixture's wheel step is an exact hit, so its refusal counter
/// never moves; the counter is read here for the other fixtures' sake).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aRowThatGrewUnderAScrollerRegrowsAfterAWheelStep() async throws {
    func step(inset: Bool) async throws -> (grown: Bool, requests: Int, refused: Int) {
        let w = try airWindow(insets: inset ? physical(68, 30, 34, 30) : Edges(all: Pixels(0))) {
            ProposalScrollView { VStack(spacing: 0) { ForEach(0..<60) { index in VStack(spacing: 0) { TranscriptRow(index: index).equatable() }.background(Color.red) } } }
        }
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        try await w.runUntilIdle()
        func everyRowIsFullWidth() -> Bool {
            let all = Set(painted(w).filter { $0[3] == 44 }.map { $0[1] })
            let wide = Set(painted(w).filter { $0[3] == 44 && $0[0] == 0 && $0[2] == 420 }.map { $0[1] })
            return !all.isEmpty && all == wide
        }
        let before = everyRowIsFullWidth()
        w.resetFrameWork()
        w.scroll(at: pt(400, 200), byDeltaX: 0, deltaY: -44)
        return (before && everyRowIsFullWidth(), w.lastFrameWork.elementRequests,
                w.lastFrameWork.retainedTranslationRefusedReasons["safeAreaTable", default: 0])
    }
    let inset = try await step(inset: true)
    let control = try await step(inset: false)
    #expect(inset.grown, "every row's fill is the window's width, before and after the step")
    #expect(inset.refused == 0, "no safeAreaTable refusal: \(inset)")
    #expect(inset.requests == control.requests, "a step costs the control's requests: \(inset) against \(control)")
}

private struct ReadingRow: Component, @MainActor Equatable {
    let index: Int
    let log: InsetsLog
    nonisolated static func == (a: Self, b: Self) -> Bool { a.index == b.index }
    var content: some ElementGroup {
        Color.clear.frame(height: Pixels(44)).onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }
    }
}

/// **A retained row's geometry note keeps its insets through a scroll step** (a replayed note is remade from its operands): in
/// landscape every row reports 59 on each side, and a wheel step delivers no different value. Mutation: `remade` rebuilding the
/// proxy without the recorded insets.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aRemadeGeometryNoteKeepsItsInsets() async throws {
    let log = InsetsLog()
    let w = try airWindow(size: sz(912, 420), insets: physical(0, 59, 21, 59)) {
        ProposalScrollView { VStack(spacing: 0) { ForEach(0..<60) { index in ReadingRow(index: index, log: log).equatable() } } }
    }
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    try await w.runUntilIdle()
    #expect(log.values.last == EdgeInsets(top: Pixels(0), leading: Pixels(59), bottom: Pixels(0), trailing: Pixels(59)), "\(log.values)")
    log.values = []
    for _ in 0..<3 { w.scroll(at: pt(400, 200), byDeltaX: 0, deltaY: -30) }
    let side = EdgeInsets(top: Pixels(0), leading: Pixels(59), bottom: Pixels(0), trailing: Pixels(59))
    #expect(log.values.allSatisfy { $0 == side }, "a remade note changed: \(Set(log.values.map { "\($0)" }))")
}

private struct InsetOccurrence: Component, @MainActor Equatable {
    let log: InsetsLog
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
    var content: some ElementGroup {
        Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }
            .background(Color.red).frame(height: Pixels(400))
            .safeAreaInset(edge: .bottom, spacing: Pixels(0)) { Color.blue.frame(height: Pixels(30)) }
    }
}

/// **A retained occurrence that holds a `safeAreaInset` is redone when a sibling's height change moves it onto the top line:** its
/// content then reports 68 on top and its fill grows to the window's top, from the new position. (The line arm of
/// `safeAreaRefusesMove` refuses it.) Mutation: never refuse (Q2).
@Test(.enabled(if: !rsVerifying, "a replayed frame is built twice in verify mode")) @MainActor
func aMovedOccurrenceHoldingASafeAreaInsetIsRedone() async throws {
    let header = HeaderHeight()
    let log = InsetsLog()
    let w = try harnessWindow(size: airSize) {
        VStack(spacing: 0) { Color.gray.frame(height: Pixels(header.value)); InsetOccurrence(log: log).equatable(); Spacer() }
    }
    w.setSafeAreaInsets(airInsets)
    for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
    await rsSettle()
    #expect(painted(w).contains([0, 168, 420, 400]), "\(painted(w))")
    #expect(log.values.last == EdgeInsets(), "\(log.values)")
    header.value = 0
    w.window.setNeedsRedraw(); w.tick()
    #expect(painted(w).contains([0, 0, 420, 468]), "\(painted(w))")
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(0), bottom: Pixels(0), trailing: Pixels(0)), "\(log.values)")
}

private struct NestedScrollerRow: Component, @MainActor Equatable {
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
    var content: some ElementGroup {
        ProposalScrollView(.horizontal) { HStack(spacing: 8) { ForEach(0..<10) { _ in Color.blue.frame(width: Pixels(60), height: Pixels(30)) } } }
            .frame(height: Pixels(44))
    }
}

/// **The cost pin the "layout inside the occurrence" arm used to break:** a row under a vertical scroller that holds a nested
/// horizontal `ScrollView`, moved by a sibling above, translates with no `safeAreaTable` refusal and costs what the same row
/// costs without insets (no redo). Mutation: the refusal answering `true` for any finite line (the window's own side lines
/// counted, or a line below the top nodes) reddens it.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aRowHoldingANestedScrollerMovedBySiblingAboveIsNotRedone() async throws {
    func run(inset: Bool) async throws -> (requests: Int, refused: Int) {
        let header = HeaderHeight()
        header.value = 40
        let w = try harnessWindow(size: airSize) {
            ProposalScrollView {
                VStack(spacing: 0) {
                    Color.gray.frame(height: Pixels(header.value))
                    NestedScrollerRow().equatable()
                    ForEach(0..<30) { index in TranscriptRow(index: index).equatable() }
                }
            }
        }
        if inset { w.setSafeAreaInsets(airInsets) }
        for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
        await rsSettle()
        header.value = 0
        w.resetFrameWork()
        w.window.setNeedsRedraw(); w.tick()
        return (w.lastFrameWork.elementRequests, w.lastFrameWork.retainedTranslationRefusedReasons["safeAreaTable", default: 0])
    }
    let inset = try await run(inset: true)
    let control = try await run(inset: false)
    #expect(inset.refused == 0, "no safeAreaTable refusal: \(inset)")
    #expect(inset.requests == control.requests, "no redo: \(inset) against \(control)")
}

private final class BarState { var on = true }

private struct BarOccurrence: Component, @MainActor Equatable {
    let log: InsetsLog
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
    var content: some ElementGroup {
        Color.clear.onGeometryChange(for: EdgeInsets.self, of: report(log)) { log.values.append($0) }

            .background(Color.red).frame(width: Pixels(300), height: Pixels(400))
    }
}

/// **A leading `safeAreaInset` bar that toggles off, on an edge with no system inset, moves a retained occurrence and its line from
/// the bar's edge to the window's own edge:** the occurrence must be redone, so it reports leading 0 and paints (0, 0, 300, 468)
/// from where it stands now, not the fill and the proxy made with the bar (leading 50, translated). The refusal is counted once.
/// Mutation: lines on the window's own edge not counted (the narrowing round 4 made) reddens it.
@Test(.enabled(if: !rsVerifying, "a replayed frame is built twice in verify mode")) @MainActor
func aToggledLeadingBarMovesARetainedOccurrenceAndItIsRedone() async throws {
    let bar = BarState()
    let log = InsetsLog()
    let w = try harnessWindow(size: airSize) {
        VStack(spacing: 0) {
            VStack(spacing: 0) { HStack(spacing: 0) { BarOccurrence(log: log).equatable(); Spacer() }; Spacer() }.safeAreaInset(edge: .leading, spacing: Pixels(0)) {
                if bar.on { Color.blue.frame(width: Pixels(50)) }
            }
            Spacer()
        }
    }
    w.setSafeAreaInsets(airInsets)
    for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
    await rsSettle()
    #expect(painted(w).contains([0, 0, 350, 468]), "with the bar: \(painted(w))")
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(50), bottom: Pixels(0), trailing: Pixels(0)), "\(log.values)")
    bar.on = false
    w.resetFrameWork()
    w.window.setNeedsRedraw(); w.tick()
    #expect(painted(w).contains([0, 0, 300, 468]), "without the bar: \(painted(w))")
    #expect(!painted(w).contains(where: { $0[0] < 0 }), "no fill stranded left of the window: \(painted(w))")
    #expect(log.values.last == EdgeInsets(top: Pixels(68), leading: Pixels(0), bottom: Pixels(0), trailing: Pixels(0)), "\(log.values)")
    #expect(w.lastFrameWork.retainedTranslationRefusedReasons["safeAreaTable", default: 0] == 1,
            "counted once: \(w.lastFrameWork.retainedTranslationRefusedReasons)")
}

// MARK: Pinned divergences (`UK-H`: divergence 1161 and 1163)

/// **Divergence 1161, `SafeAreaRegions.keyboard`.** Ignoring only the keyboard region is accepted and has no effect on a
/// window with insets: the child lays out exactly as without the modifier (inside the container safe area), and the
/// keyboard-only form differs from `.container`, which fills the window. Mutation: make `ignoresSafeArea` treat any
/// non-empty region set as `.container` (the keyboard then grows the child to `[0, 0, 420, 912]`).
@Test @MainActor func ignoringTheKeyboardRegionLaysOutAsIfNothingWereIgnored() throws {
    let plain = try airWindow { Color.red.id("color") }
    let keyboard = try airWindow { Color.red.id("color").ignoresSafeArea(.keyboard) }
    let container = try airWindow { Color.red.id("color").ignoresSafeArea(.container) }
    #expect(try frame(plain, "color") == [0, 68, 420, 810])
    #expect(try frame(keyboard, "color") == (try frame(plain, "color")))
    #expect(try frame(container, "color") == [0, 0, 420, 912])
    #expect(painted(keyboard) == painted(plain), "the keyboard form paints what the plain one paints")
}

/// **Divergence 1163, a presentation on a window with insets.** A drawn alert (the one presentation the harness draws)
/// is laid out against the whole window: its panel is the same rect with the iPhone Air insets as with none. Mutation:
/// give `Window.drawnAlertPanel` a window narrowed by the leading inset (the centred panel then moves 15 points).
@Test @MainActor func aDrawnPresentationIsNotInsetBySafeArea() throws {
    func panel(_ insets: Edges<Pixels>) throws -> Bounds<Pixels> {
        let shown = Binding<Bool>.constant(true)
        let w = try harnessWindow(size: airSize, options: .init(presentsAlertsNatively: false)) {
            VStack(spacing: 0) { Color.blue }
                .alert("Delete?", isPresented: shown) { Button("OK") {} }
        }
        w.setSafeAreaInsets(insets)
        return try #require(try w.elements(role: .alert).first).frame
    }
    let none = try panel(Edges(top: Pixels(0), right: Pixels(0), bottom: Pixels(0), left: Pixels(0)))
    // Asymmetric, so an inset window would move the centred panel sideways.
    let inset = try panel(Edges(top: Pixels(68), right: Pixels(0), bottom: Pixels(34), left: Pixels(30)))
    #expect(xywh(inset) == xywh(none), "the alert panel is the same with insets: \(xywh(inset)) against \(xywh(none))")
}
