import Foundation
@testable import MetalUI
import MetalUICore
import MetalUILayout
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Observation
import Testing

// Native view hosting, stage 1 (`NV-A`..`NV-C`, `NV-J`, `NV-K`, record 488): the lifecycle, the registry and the placement,
// read through the headless platform's recorder over a fake `AnyObject` view, on every platform. SwiftUI's side is
// `docs/probes/swiftui-nsviewrepresentable-app.swift` (arms R0..R4, R11). No view is drawn here: the AppKit host is stage 2.

// MARK: Fixtures

/// What the fake views and the representables log, in order; `attached` answers how many views the platform holds now.
@MainActor final class NVLog {
    var lines: [String] = []
    var attached: () -> Int = { 0 }
    var lastEnvironmentEnabled: Bool?
    var lastAnimation: Bool?
    func count(_ prefix: String) -> Int { lines.filter { $0.hasPrefix(prefix) }.count }
    func index(of line: String) -> Int? { lines.firstIndex(of: line) }
}

@MainActor final class FakeView {
    let name: String
    let log: NVLog
    init(_ name: String, _ log: NVLog) { self.name = name; self.log = log }
}

/// A hosted view that is not `Equatable`: `update` runs on every build.
struct FakeRep: PlatformViewRepresentable {
    var name: String
    var value = 0
    var log: NVLog
    var fits: SizeD?
    var intrinsics = NativeViewIntrinsics.none
    /// Whether the fake view subtree has a key view (`NV-H`).
    var acceptsKey = false

    func platformAcceptsKeyFocus(_ view: FakeView) -> Bool { acceptsKey }
    func platformMakeCoordinator() -> Int { log.lines.append("\(name) coordinator"); return 7 }
    func platformMake(context: NativeViewContext<Int>) -> FakeView {
        log.lines.append("\(name) make")
        return FakeView(name, log)
    }
    func platformUpdate(_ view: FakeView, context: NativeViewContext<Int>) {
        log.lines.append("\(name) update \(value)")
        log.lastEnvironmentEnabled = context.environment.isEnabled
        log.lastAnimation = context.transaction.animation != nil
    }
    static func platformDismantle(_ view: FakeView, coordinator: Int) {
        view.log.lines.append("\(view.name) dismantle attached=\(view.log.attached())")
    }
    func platformSizeThatFits(_ proposal: ProposedSize, view: FakeView, context: NativeViewContext<Int>) -> SizeD? {
        if fits != nil { log.lines.append("\(name) fits") }
        return fits
    }
    func platformIntrinsics(of view: FakeView) -> NativeViewIntrinsics { intrinsics }
}

/// The same, `Equatable` on `(name, value)`: `update` is skipped while it equals the last one.
struct EqFakeRep: PlatformViewRepresentable, @MainActor Equatable {
    var name: String
    var value = 0
    var log: NVLog
    var fits: SizeD?

    nonisolated static func == (a: EqFakeRep, b: EqFakeRep) -> Bool { a.name == b.name && a.value == b.value }

    func platformMakeCoordinator() -> Int { log.lines.append("\(name) coordinator"); return 7 }
    func platformMake(context: NativeViewContext<Int>) -> FakeView {
        log.lines.append("\(name) make")
        return FakeView(name, log)
    }
    func platformUpdate(_ view: FakeView, context: NativeViewContext<Int>) { log.lines.append("\(name) update \(value)") }
    static func platformDismantle(_ view: FakeView, coordinator: Int) {
        view.log.lines.append("\(view.name) dismantle attached=\(view.log.attached())")
    }
    func platformSizeThatFits(_ proposal: ProposedSize, view: FakeView, context: NativeViewContext<Int>) -> SizeD? { fits }
}

@Observable @MainActor final class NVModel {
    var n = 0
    var show = true
    var gen = 0
    var off = false
    var opacity: Float = 1
}

private let box100x50 = SizeD(width: 100, height: 50)

/// A 400 x 300 window over `content`, the root pinned to the top-left.
@MainActor private func nvWindow(_ log: NVLog, scale: Float = 1,
                                 @ElementBuilder _ content: @escaping @MainActor () -> some ElementGroup) throws -> TestWindow {
    let w = try harnessWindow(size: sz(400, 300), scaleFactor: scale) {
        ZStack(alignment: .topLeading) { content() }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    log.attached = { w.attachedNativeViews.count }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func redraw(_ w: TestWindow, _ times: Int = 1) {
    for _ in 0..<times { w.window.setNeedsRedraw(); w.tick() }
}

private func xywh(_ r: Bounds<Pixels>) -> [Float] { [r.origin.x.value, r.origin.y.value, r.size.width.value, r.size.height.value] }

// MARK: Lifecycle (probe R0, R1)

/// R0: coordinator, make, one update, then measurement — and no second make while the element stays.
/// Mutation: the update moved after the first measure, or made again each build, reddens it.
@Test @MainActor func aHostedViewIsMadeThenUpdatedOnceAndMeasuredAfter() throws {
    let log = NVLog()
    let w = try nvWindow(log) { FakeRep(name: "a", log: log, fits: box100x50) }
    #expect(Array(log.lines.prefix(4)) == ["a coordinator", "a make", "a update 0", "a fits"], "\(log.lines)")
    #expect(log.count("a make") == 1 && log.count("a coordinator") == 1)
    #expect(w.nativeViewCount == 1 && w.nativeViewsMade == 1 && w.nativeViewsDismantled == 0)
    redraw(w, 3)
    #expect(log.count("a make") == 1, "no second make while the element stays: \(log.lines)")
}

/// R1: an `Equatable` representable is updated while its value changes and not otherwise; a non-`Equatable` one every build.
/// Mutation: `isUpToDate` answering `false` reddens the first half, `true` the second.
@Test @MainActor func anEquatableRepresentableIsUpdatedOnlyWhenItsValueChanges() throws {
    let log = NVLog(), plain = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) {
        EqFakeRep(name: "e", value: model.n / 2, log: log, fits: box100x50)
        FakeRep(name: "p", value: model.n / 2, log: plain, fits: box100x50)
    }
    redraw(w, 3)
    #expect(log.count("e update") == 1, "unchanged value: \(log.lines)")
    let plainSoFar = plain.count("p update")
    #expect(plainSoFar >= 4, "a value that is not Equatable counts as changed: \(plain.lines)")
    model.n = 1; redraw(w)   // value 0: still equal
    #expect(log.count("e update") == 1)
    model.n = 2; redraw(w)   // value 1
    #expect(log.count("e update") == 2 && log.lines.last(where: { $0.hasPrefix("e update") }) == "e update 1", "\(log.lines)")
    #expect(log.count("e make") == 1 && plain.count("p make") == 1)
}

/// R1: a changed environment field an update usually reads re-runs it, an unchanged one and a resize do not.
/// Mutation: the environment key dropped (the skip survives a `.disabled`), or including the window size (the resize updates).
@Test @MainActor func anEnvironmentChangeRunsAnUpdateAndAResizeDoesNot() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) {
        FakeRepEq(log: log, model: model)
    }
    redraw(w, 2)
    #expect(log.count("env update") == 1, "\(log.lines)")
    model.off = true; redraw(w)
    #expect(log.count("env update") == 2 && log.lastEnvironmentEnabled == false, "isEnabled false: \(log.lines)")
    w.resize(to: sz(420, 310)); redraw(w)
    #expect(log.count("env update") == 2, "a window resize runs no update (probe R1): \(log.lines)")
}

/// An `Equatable` representable whose value never changes, under a `.disabled` the model flips.
private struct FakeRepEq: Component {
    let log: NVLog
    let model: NVModel
    var content: some ElementGroup {
        EnvEqRep(log: log).disabled(model.off)
    }
}

private struct EnvEqRep: PlatformViewRepresentable, @MainActor Equatable {
    var log: NVLog
    nonisolated static func == (a: EnvEqRep, b: EnvEqRep) -> Bool { true }
    func platformMakeCoordinator() -> Int { 1 }
    func platformMake(context: NativeViewContext<Int>) -> FakeView { FakeView("env", log) }
    func platformUpdate(_ view: FakeView, context: NativeViewContext<Int>) {
        log.lines.append("env update")
        log.lastEnvironmentEnabled = context.environment.isEnabled
    }
    func platformSizeThatFits(_ proposal: ProposedSize, view: FakeView, context: NativeViewContext<Int>) -> SizeD? { box100x50 }
}

/// R11: an update made inside `withAnimation` sees a transaction with an animation, a plain one does not.
/// Mutation: the transaction passed as an empty one reddens it.
@Test @MainActor func anUpdateInsideWithAnimationSeesTheAnimation() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) { FakeRep(name: "a", value: model.n, log: log, fits: box100x50) }
    #expect(log.lastAnimation == false)
    withAnimation(.easeInOut(duration: 0.3)) { model.n = 1 }
    redraw(w)
    #expect(log.lastAnimation == true, "\(log.lines)")
    model.n = 2; redraw(w)
    #expect(log.lastAnimation == false)
}

// MARK: Dismantle (probe R3)

/// R3: an `if` removal dismantles with the view still attached, then detaches it.
/// Mutation: detach before dismantle (attached=0), or no dismantle.
@Test @MainActor func aViewRemovedByAnIfIsDismantledWhileStillAttachedThenDetached() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) { if model.show { FakeRep(name: "a", log: log, fits: box100x50) } }
    #expect(w.attachedNativeViews.count == 1)
    model.show = false; redraw(w)
    #expect(log.lines.last == "a dismantle attached=1", "\(log.lines)")
    #expect(w.attachedNativeViews.isEmpty && w.nativeViewCount == 0 && w.nativeViewsDismantled == 1)
    #expect(w.nativeViewPlacements.isEmpty, "the list sent after the removal holds nothing")
    let events = w.nativeViewEvents
    #expect(events.contains { if case .detached = $0 { return true } else { return false } })
    model.show = true; redraw(w)
    #expect(log.count("a make") == 2, "a view that comes back is a new one: \(log.lines)")
}

/// R3: a changed `.id` makes the new view before it dismantles the old one, which is still attached.
/// Mutation: dismantle at build time (before the new make).
@Test @MainActor func aChangedIdMakesTheNewViewBeforeDismantlingTheOld() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) { FakeRep(name: "b\(model.gen)", log: log, fits: box100x50).id("g\(model.gen)") }
    model.gen = 1; redraw(w)
    let made = try #require(log.index(of: "b1 make")), dismantled = try #require(log.index(of: "b0 dismantle attached=2"))
    #expect(made < dismantled, "\(log.lines)")
    #expect(w.nativeViewCount == 1 && w.attachedNativeViews.count == 1)
}

/// R0: closing the window dismantles every view (SwiftUI does when its hosting view is released).
/// Mutation: `noteClosed` not calling the dismantle.
@Test @MainActor func closingTheWindowDismantlesEveryHostedView() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        FakeRep(name: "a", log: log, fits: box100x50)
        FakeRep(name: "b", log: log, fits: box100x50)
    }
    #expect(w.nativeViewCount == 2)
    w.close()
    #expect(log.count("a dismantle") == 1 && log.count("b dismantle") == 1, "\(log.lines)")
    #expect(w.nativeViewCount == 0 && w.attachedNativeViews.isEmpty)
}

/// RK-M: a redo abandons the first attempt and builds again; the view the attempt made is the one the redo uses — one make, no
/// dismantle, one update (`Equatable`). Mutation: `rollbackBuild` dropping the entries (a second make and a dismantle).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a prepaint-replayed frame twice and presents the second")) @MainActor
func anAbandonedRedoFrameMakesAndDismantlesNothing() async throws {
    var logs: [ObjectIdentifier: NVLog] = [:]
    let pair = try RPPair(size: sz(200, 260), warm: 4) { side in
        let log = logs[ObjectIdentifier(side)] ?? { let l = NVLog(); logs[ObjectIdentifier(side)] = l; return l }()
        return VStack(spacing: 4) {
            ZStack { RPCard(title: "A", shade: 1, log: side.log).equatable() }.opacity(side.model.n % 2 == 1 ? 0.5 : 1)
            EqFakeRep(name: "r", log: log, fits: box100x50)
        }
    }
    pair.on.window.testingRedoFault = .unrestorableChannel
    pair.redraw()
    let log = try #require(logs[ObjectIdentifier(pair.onSide)])
    let before = (log.count("r make"), log.count("r update"))
    pair.onSide.model.n += 1; pair.offSide.model.n += 1
    await rsSettle()
    pair.redraw()
    let redo = try #require(pair.frames.last)
    try #require(redo.retainedRedos == 1, "the ambient change redoes the frame once: \(redo.retainedRedos)")
    #expect(redo.builds == 1 || redo.builds >= 1)
    #expect(log.count("r make") == before.0 && log.count("r update") == before.1, "\(log.lines)")
    #expect(log.count("r dismantle") == 0 && pair.on.nativeViewCount == 1 && pair.on.nativeViewsMade == 1, "\(log.lines)")
}

// MARK: Identity

/// Two hosted siblings sharing one `.id` (divergence 72) are two views: occurrences count per build.
/// Mutation: the key without the occurrence (one view, the second shares the first's).
@Test @MainActor func twoHostedViewsSharingAnIdAreTwoViews() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        VStack(spacing: 0) {
            FakeRep(name: "x", log: log, fits: box100x50).id("same")
            FakeRep(name: "y", log: log, fits: box100x50).id("same")
        }
    }
    #expect(w.nativeViewCount == 2 && log.count("x make") == 1 && log.count("y make") == 1)
    #expect(Set(w.nativeViewPlacements.map(\.token)).count == 2)
    redraw(w, 3)
    #expect(w.nativeViewsMade == 2 && w.nativeViewsDismantled == 0, "stable across frames")
}

// MARK: Hidden, culled, removed (probe R4)

/// R4: `.hidden()` keeps the view made and updated and not shown; `.opacity(0)` and a clipped-out rect are painted and culled;
/// removal dismantles. Mutation: hidden treated as removed (a dismantle), or culled as visible.
@Test @MainActor func hiddenAndCulledViewsAreKeptAndNotShownWhileARemovedOneIsDismantled() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) {
        VStack(alignment: .leading, spacing: 0) {
            FakeRep(name: "shown", log: log, fits: box100x50)
            Box { FakeRep(name: "hid", log: log, fits: box100x50) }.hidden()
            FakeRep(name: "faded", log: log, fits: box100x50).opacity(model.opacity)
            FakeRep(name: "clipped", log: log, fits: box100x50).frame(width: Pixels(0), height: Pixels(50)).clipped()
        }
    }
    var byName: [String: NativeViewPlacement] = [:]
    for p in w.nativeViewPlacements { byName[(w.attachedNativeViews[p.token] as? FakeView)?.name ?? "?"] = p }
    #expect(byName["shown"]?.isVisible == true)
    #expect(byName["hid"]?.isVisible == false, "built, not painted: kept, not shown")
    #expect(byName["faded"]?.isVisible == true && byName["faded"]?.opacity == 1)
    model.opacity = 0; redraw(w)
    let faded = try #require(w.nativeViewPlacements.first { (w.attachedNativeViews[$0.token] as? FakeView)?.name == "faded" })
    #expect(faded.isVisible == false && faded.opacity == 0, "opacity 0 is painted and culled")
    #expect(w.nativeViewsDismantled == 0 && log.count("hid dismantle") == 0 && log.count("faded dismantle") == 0)
    #expect(w.nativeViewCount == 4)
}

/// R3 (divergence 1136): SwiftUI's `LazyVStack` kept the view of a row scrolled out (and fired `onDisappear`); MetalUI's lazy
/// container stops building the row, so the view is dismantled, and a row that comes back is a new view. Mutation: removal
/// decided from the painted set instead of the built one reddens `aViewRemovedByAnIf...`; not dismantling reddens this.
@Test @MainActor func aLazyRowScrolledOutIsDismantledAndRemadeOnReturn() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(0..<200), id: \.self) { i in
                    if i == 0 { FakeRep(name: "row0", log: log, fits: SizeD(width: 100, height: 40)) }
                    else { Box().frame(width: Pixels(100), height: Pixels(40)) }
                }
            }
        }.frame(width: Pixels(200), height: Pixels(120))
    }
    #expect(log.count("row0 make") == 1 && w.nativeViewCount == 1)
    w.scroll(at: pt(50, 50), byDeltaX: 0, deltaY: -4000)
    redraw(w, 2)
    #expect(log.count("row0 dismantle") == 1 && w.nativeViewCount == 0, "\(log.lines)")
    w.scroll(at: pt(50, 50), byDeltaX: 0, deltaY: 4000)
    redraw(w, 2)
    #expect(log.count("row0 make") == 2 && w.nativeViewCount == 1, "the row that comes back is a new view: \(log.lines)")
}

// MARK: Placement (`NV-F`)

/// The placement is the laid-out rect in window points with the clip in force: a padded view, a rounded clip, an `.offset`.
/// Mutation: the offset not applied (the effect map skipped), or the padding dropped.
@Test @MainActor func aPlacementIsTheLaidOutRectWithItsClipAndRadii() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        FakeRep(name: "p", log: log, fits: box100x50).padding(Edges(all: Pixels(10)))
        FakeRep(name: "o", log: log, fits: box100x50).offset(x: Pixels(120), y: Pixels(80))
        FakeRep(name: "r", log: log, fits: box100x50).clipShape(RoundedRectangle(cornerRadius: Pixels(12)))
            .padding(Edges(top: Pixels(200), right: Pixels(0), bottom: Pixels(0), left: Pixels(200)))
    }
    func placement(_ name: String) throws -> NativeViewPlacement {
        try #require(w.nativeViewPlacements.first { (w.attachedNativeViews[$0.token] as? FakeView)?.name == name })
    }
    let p = try placement("p")
    #expect(xywh(p.frame) == [10, 10, 100, 50], "padding: \(xywh(p.frame))")
    #expect(xywh(p.clip) == [0, 0, 400, 300] && p.clipRadii == Corners(all: Pixels(0)), "the window is the clip: \(xywh(p.clip))")
    let o = try placement("o")
    #expect(xywh(o.frame) == [120, 80, 100, 50], "offset: \(xywh(o.frame))")
    let r = try placement("r")
    #expect(xywh(r.frame) == [200, 200, 100, 50], "\(xywh(r.frame))")
    #expect(xywh(r.clip) == [200, 200, 100, 50], "the rounded clip is the view's own rect: \(xywh(r.clip))")
    #expect(r.clipRadii == Corners(all: Pixels(12)), "\(r.clipRadii)")
    #expect(p.isVisible && o.isVisible && r.isVisible)
}

/// A scroller's translation moves the placement and its viewport is the clip; a view scrolled out is culled, not removed.
/// Mutation: `activeOffset` left out of the placement.
@Test @MainActor func aScrollerMovesThePlacementAndClipsIt() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        ScrollView {
            VStack(spacing: 0) {
                Box().frame(width: Pixels(200), height: Pixels(150))
                FakeRep(name: "s", log: log, fits: box100x50)
                Box().frame(width: Pixels(200), height: Pixels(400))
            }
        }.frame(width: Pixels(200), height: Pixels(100))
    }
    let before = try #require(w.nativeViewPlacements.first)
    #expect(xywh(before.frame) == [50, 150, 100, 50] && xywh(before.clip) == [0, 0, 200, 100], "\(xywh(before.frame)) \(xywh(before.clip))")
    #expect(!before.isVisible, "below the viewport: culled")
    w.scroll(at: pt(50, 50), byDeltaX: 0, deltaY: -80)
    redraw(w)
    let after = try #require(w.nativeViewPlacements.first)
    #expect(after.frame.origin.y.value < before.frame.origin.y.value, "scrolled up: \(xywh(after.frame))")
    #expect(xywh(after.clip) == [0, 0, 200, 100] && after.isVisible, "now partly in the viewport: \(xywh(after.clip))")
    #expect(w.nativeViewsMade == 1 && w.nativeViewsDismantled == 0, "scrolling out and in remakes nothing")
}

/// Paint order is z order: a `.background` paints before the view it backs and is laid out after it.
/// Mutation: placements listed in layout order.
@Test @MainActor func placementsAreInPaintOrder() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        ZStack {
            FakeRep(name: "first", log: log, fits: box100x50)
            FakeRep(name: "second", log: log, fits: box100x50)
        }
        FakeRep(name: "front", log: log, fits: box100x50).background { FakeRep(name: "back", log: log, fits: box100x50) }
    }
    let names = w.nativeViewPlacements.map { (w.attachedNativeViews[$0.token] as? FakeView)?.name ?? "?" }
    #expect(names == ["first", "second", "back", "front"], "\(names)")
}

/// An unchanged frame sends no placement list; a moved view sends one. Mutation: the list sent every frame.
@Test @MainActor func anUnchangedFrameSendsNoPlacementAndAMovedViewSendsOne() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) { FakeRep(name: "m", log: log, fits: box100x50).offset(x: Pixels(Float(model.n * 10)), y: Pixels(0)) }
    let sends = w.nativeViewPlacementSends
    redraw(w, 3)
    #expect(w.nativeViewPlacementSends == sends, "nothing changed: \(sends) then \(w.nativeViewPlacementSends)")
    model.n = 1; redraw(w)
    #expect(w.nativeViewPlacementSends == sends + 1 && xywh(w.nativeViewPlacements[0].frame) == [10, 0, 100, 50])
}

// MARK: Retained ancestors

/// A hosted view under `.equatable()` is rebuilt, never replayed away: it is not dismantled, and its placement stays.
/// Mutation: the taint removed (the ancestor replays, the view looks removed and is dismantled).
@Test @MainActor func aRetainedAncestorDoesNotReplayAHostedViewAway() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try nvWindow(log) {
        VStack(spacing: 0) {
            NVRetained(log: log).equatable()
            Text("n \(model.n)").frame(width: Pixels(40), height: Pixels(14))
        }
    }
    for step in 1...5 { model.n = step; redraw(w) }
    #expect(log.count("held make") == 1 && log.count("held dismantle") == 0, "\(log.lines)")
    #expect(w.nativeViewCount == 1 && w.nativeViewPlacements.count == 1 && w.nativeViewPlacements[0].isVisible)
}

private struct NVRetained: Component, @MainActor Equatable {
    let log: NVLog
    nonisolated static func == (a: NVRetained, b: NVRetained) -> Bool { a.log === b.log }
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Text("held").frame(width: Pixels(40), height: Pixels(14))
            FakeRep(name: "held", log: log, fits: box100x50)
        }
    }
}

// MARK: A platform that cannot host (`NV-J`)

/// SDL's shape: a hosted element lays out by its sizing rules, attaches nothing, paints nothing and is dismantled normally.
/// Mutation: the placement sent to a window that cannot host, or the element not laying out.
@Test @MainActor func aWindowThatCannotHostLaysTheElementOutAndShowsNothing() throws {
    let log = NVLog()
    let model = NVModel()
    model.show = false
    let w = try harnessWindow(size: sz(400, 300)) {
        HStack(spacing: 0) {
            if model.show { FakeRep(name: "n", log: log, fits: box100x50) }
            Box().frame(width: Pixels(30), height: Pixels(30)).accessibilityIdentifier("after")
        }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    redraw(w, 2)
    w.platformWindow.hostsNativeViews = false
    model.show = true; redraw(w, 2)
    #expect(try w.element(identifier: "after").frame.origin.x.value == 100, "the element still takes its 100 points")
    #expect(log.count("n make") == 1 && w.nativeViewsMade == 1 && w.nativeViewNonHostingFrames >= 1)
    #expect(w.attachedNativeViews.isEmpty, "nothing attached")
    #expect(w.platformWindow.nativeViewPlacementLists.isEmpty || w.nativeViewPlacements.isEmpty)
    let events = w.nativeViewEvents.count
    model.show = false; redraw(w, 2)
    #expect(log.count("n dismantle") == 1 && w.nativeViewEvents.count == events, "dismantled and never detached: \(log.lines)")
}

// MARK: Sizing (`NV-C`, probe R2)

/// R2's table, per axis. Mutation: any threshold or the no-intrinsic rule changed.
@Test func theSizingRuleIsSwiftUIs() {
    func w(_ proposal: Double?, intrinsic: Double?, hugging: Float = 250, compression: Float = 750) -> Double {
        NativeViewSizing.axis(proposal: proposal, intrinsic: intrinsic, hugging: hugging, compression: compression)
    }
    #expect(w(300, intrinsic: nil) == 300, "no intrinsic size takes the proposal")
    #expect(w(nil, intrinsic: nil) == 0, "and 0 on a nil proposal (a `.fixedSize()` WKWebView is 0x0)")
    #expect(w(300, intrinsic: 120) == 300, "default hugging 250 stretches")
    #expect(w(300, intrinsic: 120, hugging: 260) == 300 && w(300, intrinsic: 120, hugging: 265) == 120)
    #expect(w(300, intrinsic: 120, hugging: 500) == 120 && w(300, intrinsic: 120, hugging: 1000) == 120)
    #expect(w(50, intrinsic: 120) == 120, "default compression 750 keeps the intrinsic size")
    #expect(w(50, intrinsic: 120, compression: 740) == 50 && w(50, intrinsic: 120, compression: 1) == 50)
    #expect(w(50, intrinsic: 120, compression: 745) == 120 && w(50, intrinsic: 120, compression: 749) == 120)
    #expect(w(nil, intrinsic: 120) == 120, "a nil proposal is the ideal size")
}

/// R2 in layout: a view with no `sizeThatFits` answer and no intrinsic size fills the frame it is given; an intrinsic one that
/// hugs keeps its size; a `sizeThatFits` answer is the size whatever the frame. Mutation: the rule taken from the proposal alone.
@Test @MainActor func aHostedViewIsSizedByItsAnswerThenItsIntrinsicSize() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        VStack(alignment: .leading, spacing: 0) {
            FakeRep(name: "a", log: log).frame(width: Pixels(300), height: Pixels(60))
            FakeRep(name: "b", log: log, intrinsics: NativeViewIntrinsics(width: 120, height: 40, huggingHorizontal: 1000,
                                                                          huggingVertical: 1000))
                .frame(width: Pixels(300), height: Pixels(60))
            FakeRep(name: "c", log: log, fits: box100x50).frame(width: Pixels(300), height: Pixels(60))
            FakeRep(name: "d", log: log, intrinsics: NativeViewIntrinsics(width: 120, height: 40)).frame(width: Pixels(300), height: Pixels(60))
            FakeRep(name: "e", log: log).fixedSize()
        }
    }
    func size(_ name: String) throws -> [Float] {
        let p = try #require(w.nativeViewPlacements.first { (w.attachedNativeViews[$0.token] as? FakeView)?.name == name })
        return [p.frame.size.width.value, p.frame.size.height.value]
    }
    #expect(try size("a") == [300, 60], "no answer, no intrinsic size: the proposal")
    #expect(try size("b") == [120, 40], "hugging keeps the intrinsic size")
    #expect(try size("c") == [100, 50], "sizeThatFits is the size")
    #expect(try size("d") == [300, 60], "default hugging stretches")
    #expect(try size("e") == [0, 0], "`.fixedSize()` of a view with no intrinsic size is 0x0")
}

// MARK: The cost of a window that hosts nothing (`NV-K`)

private let nvVerifyingNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

private struct NVCostFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Text("title").frame(width: Pixels(120), height: Pixels(16))
            Button("go") {}.frame(width: Pixels(60), height: Pixels(20))
            ScrollView { VStack(spacing: 2) { ForEach(Array(0..<12), id: \.self) { i in Text("row \(i)").frame(height: Pixels(14)) } } }
                .frame(width: Pixels(160), height: Pixels(80))
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

/// A window that hosts no native view costs a frame what it cost before: the element requests exactly and the allocations at
/// most master's (`SurfaceRegistry.native` is one optional; the window's attach and finish are one check each). Measured on
/// master `3b718d02` with this fixture before the change. Mutation: a registry made eagerly per window, or per frame.
@Test(.enabled(if: !rsVerifying, nvVerifyingNote)) @MainActor func aWindowWithoutNativeViewsCostsWhatItDid() throws {
    func window() throws -> TestWindow {
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { NVCostFixture() } }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try window()   // warms the process-wide caches
    let w = try window()
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == NVMaster.requests, "requests \(w.lastFrameWork.elementRequests)")
    #if canImport(Darwin)
    #expect(allocations <= NVMaster.allocations, "allocations \(allocations)")
    #endif
    #expect(w.window.surfaceRegistry.native == nil, "no registry was made")
}

/// Master's numbers for `aWindowWithoutNativeViewsCostsWhatItDid`, measured on a detached worktree of `3b718d02` (record 488).
enum NVMaster {
    static let requests = 35
    static let allocations = 3549
}

// MARK: The cost of a window that hosts a view

/// A static hosted view idles: after its frame is drawn nothing is dirty, no frame is drawn, no placement is sent and the
/// platform is not called. Mutation: the placements re-sent each tick, or a hosted element asking for another frame.
@Test @MainActor func aStaticNativeViewIdlesWithNoFrame() throws {
    let log = NVLog()
    let w = try nvWindow(log) { EqFakeRep(name: "s", log: log, fits: box100x50) }
    redraw(w, 2)
    let drawn = w.framesDrawn, sends = w.nativeViewPlacementSends, events = w.nativeViewEvents.count
    #expect(!w.window.needsRedraw, "a hosted view asks for no frame")
    for _ in 0..<30 { w.advanceFrames(1) }
    #expect(w.framesDrawn == drawn && w.nativeViewPlacementSends == sends && w.nativeViewEvents.count == events,
            "frames \(drawn) -> \(w.framesDrawn), sends \(sends) -> \(w.nativeViewPlacementSends)")
}

/// One frame with a hosted view costs (`NV-K`), **with no accessibility client** (stage 5 gave a collecting frame its own record, pinned below): the pins are this branch's, measured under `SWIFT_DETERMINISTIC_HASHING=1`
/// (a hosted element has no master to compare to). The unchanged frame sends no placement, so the platform sees no call.
/// Mutation: a per-frame list allocation compared and rebuilt, or the measure closure capturing per proposal.
@Test(.enabled(if: !rsVerifying, nvVerifyingNote)) @MainActor func aFrameWithAHostedViewCostsItsPinnedAllocations() throws {
    func window() throws -> (TestWindow, NVLog) {
        let log = NVLog()
        let w = try harnessWindow(size: sz(200, 200), options: .init(accessibilityClientActive: false)) {
            VStack(spacing: 0) { NVCostFixture(); EqFakeRep(name: "c", log: log, fits: box100x50) }
        }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return (w, log)
    }
    _ = try window()
    let (w, log) = try window()
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == NVHosted.requests, "requests \(w.lastFrameWork.elementRequests)")
    #expect(log.count("c update") == 1 && w.nativeViewPlacementSends == 1)
    #if canImport(Darwin)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(allocations <= NVHosted.allocations, "allocations \(allocations)")
    }
    #endif
}

/// Stage 5 (`NV-I`): the same frame **with** an accessibility client collecting (the harness default). The hosted element then
/// records and publishes a group node and the window maps it to its view: measured 3915 against stages 1 to 4's 3878 for the same
/// frame (+37 allocations, the node, its geometry, the map), nothing for a window with no client or no hosted view. Pinned `<=`.
/// Mutation: the map built (or the record made) per frame while no client is active reddens the no-client pins above; a second
/// record per element reddens this one.
@Test(.enabled(if: !rsVerifying, nvVerifyingNote)) @MainActor func aCollectingFrameWithAHostedViewCostsItsPublishedNode() throws {
    func window() throws -> TestWindow {
        let log = NVLog()
        let w = try harnessWindow(size: sz(200, 200)) {
            VStack(spacing: 0) { NVCostFixture(); EqFakeRep(name: "c", log: log, fits: box100x50) }
        }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try window()
    let w = try window()
    #expect(w.window.accessibility.isActive && w.window.accessibility.lastPublished.nativeViews.count == 1)
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == NVHosted.requests, "requests \(w.lastFrameWork.elementRequests)")
    #if canImport(Darwin)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(allocations <= 3915, "allocations \(allocations)")
    }
    #endif
}

/// This branch's numbers for `aFrameWithAHostedViewCostsItsPinnedAllocations`.
enum NVHosted {
    static let requests = 36
    static let allocations = 3188   // no accessibility client; stages 1 to 4 measured 3878 with the harness's default client
}

// MARK: Stage 2 — frame sync, hit testing and the intrinsic-size callback (`NV-E`, `NV-G`, `NV-C`; record 490)

/// The platform is told whether each frame presents with the transaction (`NV-E`): the first frame (the view is attached), a
/// moved view and a dropped view say yes, an unchanged frame says no, and a frame drawn from a resize says yes even when no
/// placement moved — **once per size** (the several `setFrameSize` calls of one step draw one frame). A window that hosts no
/// view, or cannot, is never told anything. Mutations: the compare against the sent list removed (the unchanged arm reads
/// true), the list compare dropped from the decision (the first arm reads false), the resize flag dropped, the size not remembered
/// (the repeat draws twice), the call made for a registry-less window.
@Test @MainActor func theSyncedFlagFollowsTheFrameThatMovedAHostedView() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try harnessWindow(size: sz(400, 300)) {
        ZStack(alignment: .topLeading) {
            if model.show { EqFakeRep(name: "s", log: log, fits: box100x50).offset(x: Pixels(Float(model.n * 10)), y: Pixels(0)) }
        }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    redraw(w, 2)
    #expect(w.nativeFrameSyncFlags.first == true && w.nativeFrameSyncFlags.dropFirst().allSatisfy { !$0 },
            "the first frame attaches, the later ones change nothing: \(w.nativeFrameSyncFlags)")
    let drawnFlags = w.nativeFrameSyncFlags.count
    model.n = 1; redraw(w)
    #expect(w.nativeFrameSyncFlags.last == true && w.nativeFrameSyncFlags.count == drawnFlags + 1, "a moved view")
    redraw(w, 2)
    #expect(Array(w.nativeFrameSyncFlags.suffix(2)) == [false, false])
    let before = w.nativeFrameSyncFlags.count, frames = w.framesDrawn
    w.window.setNeedsRedraw()
    let bypasses = w.platformWindow.backpressureBypassCalls
    w.platformWindow.simulateResize(to: sz(420, 300))
    #expect(Array(w.platformWindow.backpressureBypassCalls.dropFirst(bypasses.count)) == [true, false],
            "the resize draw bypasses the GPU backpressure gate for that draw only (FP-X): \(w.platformWindow.backpressureBypassCalls)")
    #expect(w.framesDrawn == frames + 1 && w.nativeFrameSyncFlags.count == before + 1 && w.nativeFrameSyncFlags.last == true,
            "the resize drew its frame inside the callback, synced although no placement moved")
    w.platformWindow.simulateResize(to: sz(420, 300))
    #expect(w.framesDrawn == frames + 1, "the same size again draws nothing more")
    w.platformWindow.simulateResize(to: sz(430, 300))
    #expect(w.framesDrawn == frames + 2)
    redraw(w)
    #expect(w.nativeFrameSyncFlags.last == false, "the frame after a resize, with nothing moved, is async again")
    model.show = false; redraw(w)
    #expect(w.nativeFrameSyncFlags.last == true && w.attachedNativeViews.isEmpty, "a dropped view")

    let plain = try harnessWindow(size: sz(200, 100)) { Box().frame(width: Pixels(50), height: Pixels(50)) }
    redraw(plain, 3)
    plain.platformWindow.simulateResize(to: sz(210, 100))
    #expect(plain.nativeFrameSyncFlags.isEmpty && plain.window.surfaceRegistry.native == nil,
            "a window that hosts nothing is told nothing, and a resize draws on the tick as before")
}

/// `nativeViewToken(at:)` answers by MetalUI's hitbox order (`NV-G`): the token over the view, `nil` beside it, `nil` under an
/// opaque hitbox painted above it, the token again under an overlay with `allowsHitTesting(false)`; a window that cannot host
/// registers no hitbox for the element. Mutations: the hitbox not registered or not opaque (the first and second arms), the
/// element's hitbox registered on a window that cannot host (the last arm).
@Test @MainActor func theHitTestIsAnsweredFromMetalUIsHitboxOrder() throws {
    let log = NVLog()
    let model = NVModel()
    let w = try harnessWindow(size: sz(400, 300)) {
        ZStack(alignment: .topLeading) {
            EqFakeRep(name: "h", log: log, fits: SizeD(width: 200, height: 100))
            Box().frame(width: Pixels(40), height: Pixels(40)).onTapGesture {}.offset(x: Pixels(10), y: Pixels(10))
            if model.show {
                Box().frame(width: Pixels(40), height: Pixels(40)).onTapGesture {}.allowsHitTesting(false)
                    .offset(x: Pixels(100), y: Pixels(10))
            }
        }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    redraw(w, 2)
    let token = try #require(w.nativeViewPlacements.first?.token)
    func at(_ x: Float, _ y: Float) -> NativeViewToken? { w.nativeViewToken(at: Point(x: Pixels(x), y: Pixels(y))) }
    #expect(at(150, 80) == token, "over the view")
    #expect(at(300, 200) == nil, "beside it")
    #expect(at(20, 20) == nil, "an opaque hitbox above it outranks it")
    #expect(at(110, 20) == token, "an overlay that does not take hits leaves the view its clicks")

    let fallback = try harnessWindow(size: sz(400, 300)) {
        ZStack(alignment: .topLeading) { EqFakeRep(name: "f", log: NVLog(), fits: box100x50) }
            .frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    fallback.platformWindow.hostsNativeViews = false
    redraw(fallback, 2)
    #expect(fallback.window.lastHitboxes.isEmpty, "a window that cannot host registers no hitbox for the view")
}

/// A hosted view's `invalidateIntrinsicContentSize` reaches the window through the platform's callback (`NV-C`): it dirties an
/// idle window, which then measures the element again. Mutation: the callback not installed.
@Test @MainActor func aPlatformsIntrinsicSizeNotificationDirtiesTheWindow() throws {
    let log = NVLog()
    let w = try harnessWindow(size: sz(400, 300)) {
        ZStack(alignment: .topLeading) { EqFakeRep(name: "i", log: log, fits: box100x50) }
            .frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    redraw(w, 2)
    #expect(!w.window.needsRedraw)
    w.simulateNativeIntrinsicSizeChange()
    #expect(w.window.needsRedraw)
}

/// Divergence 1137 (`NV-F`): only translation and opacity reach a hosted view's placement. A rotation, a blur and a shadow around
/// it leave the laid-out rect where it was (the control's), and a uniform scale resizes the rect. Mutation: the walk of
/// `Frame.windowRect(of:)` mapping a rotation (the rotated arm moves) or skipping the scale (the scaled arm keeps 100 x 50).
@Test @MainActor func onlyTranslationAndOpacityReachAHostedViewsPlacement() throws {
    let log = NVLog()
    let w = try nvWindow(log) {
        FakeRep(name: "plain", log: log, fits: box100x50)
        FakeRep(name: "rot", log: log, fits: box100x50).rotationEffect(.degrees(30))
        FakeRep(name: "blur", log: log, fits: box100x50).blur(radius: Pixels(4))
        FakeRep(name: "shadow", log: log, fits: box100x50).shadow(radius: Pixels(6))
        FakeRep(name: "scaled", log: log, fits: box100x50).scaleEffect(0.5)
    }
    func frame(_ name: String) throws -> [Float] {
        xywh(try #require(w.nativeViewPlacements.first { (w.attachedNativeViews[$0.token] as? FakeView)?.name == name }).frame)
    }
    let plain = try frame("plain")
    #expect(plain == [0, 0, 100, 50])
    for name in ["rot", "blur", "shadow"] {
        let got = try frame(name)
        #expect(got == plain, "\(name): \(got)")
    }
    let scaled = try frame("scaled")
    #expect(Array(scaled[2...]) == [50, 25], "a uniform scale resizes the rect: \(scaled)")
}
