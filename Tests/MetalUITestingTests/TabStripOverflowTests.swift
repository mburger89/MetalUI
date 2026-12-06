@testable import MetalUI
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// `TabStrip.tabOverflowIndicator(_:)` (`TBS-S`, record 467): an opt-in edge fade on each clipped end of the strip and a
// "More tabs" menu of every tab while the tabs do not fit. No platform tab view does either (probe `appkit-tab-overflow.swift`).

@MainActor private final class OverflowModel {
    var selected = "t0"
    var binding: Binding<String> { Binding(get: { self.selected }, set: { self.selected = $0 }) }
    let tabs: [TabStripItem<String>]
    init(count: Int) { tabs = (0..<count).map { TabStripItem(id: "t\($0)", title: "file\($0).swift") } }
}

/// A 400-wide window over one strip: `count` tabs (fits at 3, overflows at 14), with or without the modifier.
@MainActor private func stripWindow(_ model: OverflowModel, overflow: Bool, width: Float = 400) throws -> TestWindow {
    let w = try harnessWindow(size: sz(width, 120), options: .init(presentsMenusNatively: true)) {
        VStack(spacing: Pixels(0)) {
            if overflow {
                TabStrip(selection: model.binding, tabs: model.tabs).onCloseTab { _ in }.tabOverflowIndicator(.visible)
            } else {
                TabStrip(selection: model.binding, tabs: model.tabs).onCloseTab { _ in }
            }
            Color.clear
        }
    }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    return w
}

/// The fade's strips: rects 32 - 1 = 31 tall and 2 wide, each with the bar colour's hue and some alpha below 1.
@MainActor private func fadeStrips(_ w: TestWindow) -> [MUIRect] {
    w.scene.rects.filter { $0.bounds.size.width == 2 && $0.bounds.size.height == 31 && $0.background.a > 0 && $0.background.a < 1 }
}

@MainActor private func stripWindow(_ model: OverflowModel, visibility: Visibility) throws -> TestWindow {
    let w = try harnessWindow(size: sz(400, 120)) {
        VStack(spacing: Pixels(0)) {
            TabStrip(selection: model.binding, tabs: model.tabs).tabOverflowIndicator(visibility)
            Color.clear
        }
    }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    return w
}

@MainActor private func moreTabs(_ w: TestWindow) -> TestElement? { try? w.element(label: "More tabs") }
@MainActor private func settle(_ w: TestWindow) { for _ in 0..<12 { w.window.setNeedsRedraw(); w.advance(by: 0.05) } }
/// Whether strips lie in the leading 24 points and in the 24 before `edge`.
@MainActor private func sides(_ w: TestWindow, edge: Float) -> (leading: Int, trailing: Int) {
    let strips = fadeStrips(w)
    return (strips.filter { $0.bounds.origin.x < 24 }.count,
            strips.filter { $0.bounds.origin.x >= edge - 24 && $0.bounds.origin.x < edge }.count)
}

#if canImport(Darwin)  // `countAllocatedBytes` exists only on Darwin (`PA-J`)
/// A frame's (element requests, allocations) after `body`.
@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    w.resetFrameWork()
    let seen = try #require(countAllocatedBytes { body() })
    return (w.lastFrameWork.elementRequests, seen.allocations)
}
#endif

#if canImport(Darwin)  // `countAllocatedBytes` exists only on Darwin (`PA-J`)
/// **C** Cost without the modifier, on a strip that fits (3 tabs) and one that overflows (14), idle, after a selection write
/// and after a sideways scroll step: master's `b8fc6144` numbers (measured there with this file's shapes under
/// `SWIFT_DETERMINISTIC_HASHING=1` and without it, identical): fits 70 / 4649, 140 / 9422, 72 / 7274; overflows 279 / 16673,
/// 558 / 32415, 281 / 23994 (requests / allocations; the selection write redraws twice). Any field on `TabStrip` or a branch
/// in its body moves them (a `Bool` field added to `TabStrip` moved the first by one allocation, an `if` over its scroller by
/// four and 174 on a scroll step). Mutation: pass a fade colour from `TabStrip.content`, or add a stored property to it.
@MainActor @Test func aStripWithoutTheModifierCostsWhatItDid() throws {
    let expected: [(count: Int, idle: (Int, Int), select: (Int, Int), scroll: (Int, Int))] = [
        (3, (70, 4649), (140, 9422), (72, 7274)),
        (14, (279, 16673), (558, 32415), (281, 23994))
    ]
    for row in expected {
        let m = OverflowModel(count: row.count)
        let w = try stripWindow(m, overflow: false)
        let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
        let select = try measure(w) { m.selected = "t2"; w.window.setNeedsRedraw(); w.tick() }
        let scroll = try measure(w) { w.scroll(at: pt(100, 15), byDeltaX: -30, deltaY: 0) }
        // Requests exactly; allocations at most master's: a full run's process leaves the dictionaries' growth one allocation
        // lower (9421 against 9422 measured), never higher, while a field or a branch on `TabStrip` raised them by 1 to 4, 8 and 174.
        #expect(idle.requests == row.idle.0 && idle.allocations <= row.idle.1, "\(row.count) idle \(idle)")
        #expect(select.requests == row.select.0 && select.allocations <= row.select.1, "\(row.count) select \(select)")
        #expect(scroll.requests == row.scroll.0 && scroll.allocations <= row.scroll.1, "\(row.count) scroll \(scroll)")
    }
}
#endif

/// **1** Strips that fit show nothing, with the modifier on (3 tabs of 96 in 400 points): no fade strip, no "More tabs".
/// Mutation: paint the ramps without the clipped test, or show the button unconditionally.
@MainActor @Test func aStripThatFitsShowsNeitherFadeNorButton() throws {
    let w = try stripWindow(OverflowModel(count: 3), overflow: true)
    #expect(fadeStrips(w).isEmpty)
    #expect(moreTabs(w) == nil)
}

/// **2** At the start only the trailing end is clipped: 12 strips there, none at the leading end; the button shows and the
/// fade ends where the button begins. Mutation: fade both ends always.
@MainActor @Test func atTheStartOnlyTheTrailingEndFades() throws {
    let w = try stripWindow(OverflowModel(count: 14), overflow: true)
    let button = try #require(moreTabs(w))
    let edge = button.frame.origin.x.value
    let s = sides(w, edge: edge)
    #expect(s.leading == 0, "leading \(s.leading)")
    #expect(s.trailing == ScrollEdgeFade.steps, "trailing \(s.trailing)")
    #expect(edge > 300 && edge < 400, "the button sits at the strip's right end: \(edge)")
}

/// **3** Scrolled to the middle both ends fade; at the end (the last tab selected) only the leading end does. Mutation: the
/// clipped test compares against the content's size instead of the remainder.
@MainActor @Test func aScrolledStripFadesEachClippedEndOnly() throws {
    let m = OverflowModel(count: 14)
    let w = try stripWindow(m, overflow: true)
    let edge = try #require(moreTabs(w)).frame.origin.x.value
    m.selected = "t7"; settle(w)
    var s = sides(w, edge: edge)
    #expect(s.leading == ScrollEdgeFade.steps && s.trailing == ScrollEdgeFade.steps, "middle \(s)")
    m.selected = "t13"; settle(w)
    s = sides(w, edge: edge)
    #expect(s.leading == ScrollEdgeFade.steps && s.trailing == 0, "end \(s)")
}

/// **4** The menu lists every tab, the selected one checked; choosing one selects it and scrolls it into the strip.
/// Mutation: list only the hidden tabs, or write the selection without the check.
@MainActor @Test func theMenuListsAllTabsAndChoosingOneSelectsAndShowsIt() throws {
    let m = OverflowModel(count: 14)
    let w = try stripWindow(m, overflow: true)
    try w.click(try #require(moreTabs(w)))
    let menu = try #require(w.presentedMenu)
    #expect(menu.items.map(\.title) == m.tabs.map(\.title))
    #expect(menu.items.filter(\.isOn).map(\.title) == ["file0.swift"])
    try w.chooseMenuItem("file11.swift")
    settle(w)
    #expect(m.selected == "t11")
    let tab = try w.element(label: "file11.swift")
    #expect(tab.frame == tab.visibleFrame && tab.frame.origin.x.value >= 0, "scrolled into view: \(tab.visibleFrame) frame \(tab.frame) selected \(m.selected)")
}

/// **5** The button is a labelled button. Mutation: drop the accessibility label.
@MainActor @Test func theButtonIsLabelledMoreTabs() throws {
    let w = try stripWindow(OverflowModel(count: 14), overflow: true)
    let button = try #require(moreTabs(w))
    #expect(button.role == .button || button.label == "More tabs")
    #expect(button.isEnabled)
}

/// **6** Without the modifier, or with `.automatic` or `.hidden`, an overflowing strip has no fade and no button.
/// Mutation: default `showsOverflow` to true.
@MainActor @Test func withoutTheModifierNothingIsAdded() throws {
    for visibility in [Visibility.automatic, .hidden] {
        let m = OverflowModel(count: 14)
        let w = try stripWindow(m, visibility: visibility)
        m.selected = "t7"; settle(w)
        #expect(fadeStrips(w).isEmpty, "\(visibility)")
        #expect(moreTabs(w) == nil, "\(visibility)")
    }
    let w = try stripWindow(OverflowModel(count: 14), overflow: false)
    #expect(fadeStrips(w).isEmpty && moreTabs(w) == nil)
}

#if canImport(Darwin)  // `countAllocatedBytes` exists only on Darwin (`PA-J`)
/// **7** An opted-in overflowing strip is idle at rest: no pending redraw and no active animation after it settles, and
/// an idle frame's requests do not move. Mutation: note an active animation in `ScrollEdgeFade.paint`.
@MainActor @Test func anOverflowingStripIsIdleAtRest() throws {
    let m = OverflowModel(count: 14)
    let w = try stripWindow(m, overflow: true)
    m.selected = "t7"; settle(w)
    #expect(!w.window.needsRedraw)
    #expect(!w.window.hasActiveAnimations)
    let first = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    let second = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    #expect(first.requests == second.requests)
    print("TBS-S cost with the modifier, overflowing, idle: \(first)")
    #expect(first.requests == 291 && first.allocations <= 17_394, "overflowing \(first)")
    let fits = try stripWindow(OverflowModel(count: 3), overflow: true)
    let fitting = try measure(fits) { fits.window.setNeedsRedraw(); fits.tick() }
    print("TBS-S cost with the modifier, fitting, idle: \(fitting)")
    #expect(fitting.requests == 71 && fitting.allocations <= 4_806, "fitting \(fitting)")
}
#endif

/// **8** Stored colour: a flat bar colour is the fade's colour, and a clear bar or a material fades the tabs by alpha instead
/// (`TBS-T`: no colour to ramp from). Mutation: fade a `.clear` bar with the surface colour.
@MainActor @Test func theFadeUsesTheBarsColourAndNoneOnAClearBar() throws {
    #expect(TabStrip<String>.edgeFade(for: .clear).color == nil)
    #expect(TabStrip<String>.edgeFade(for: .material(.regularMaterial)).color == nil)
    #expect(TabStrip<String>.edgeFade(for: .automatic).color != nil)
    let red = Color(red: 1, green: 0, blue: 0)
    #expect(TabStrip<String>.edgeFade(for: .color(red)).color == red)
}

/// **9** Right to left: the strip mirrors, so the content starts at the physical right and the tabs past the viewport lie to
/// the left. At the start only the physical LEFT end of the scroller fades (beside the button, nothing is hidden at the
/// right), after a step to the middle both, and the button sits at the strip's physical left (its trailing side as the strip
/// mirrors). Mutation: `startIsLeft` ignores `mirrored` in `ProposalScrollView.paint`.
@MainActor @Test func underRightToLeftTheFadeSitsOnThePhysicallyClippedEnd() throws {
    let m = OverflowModel(count: 14)
    let w = try harnessWindow(size: sz(400, 120), options: .init(presentsMenusNatively: true)) {
        VStack(spacing: Pixels(0)) {
            TabStrip(selection: m.binding, tabs: m.tabs).tabOverflowIndicator(.visible)
            Color.clear
        }
        .environment(\.layoutDirection, LayoutDirection.rightToLeft)
    }
    settle(w)
    let button = try #require(moreTabs(w))
    let strips = fadeStrips(w)
    let left = button.frame.origin.x.value + button.frame.size.width.value
    print("TBS-S RTL: button \(button.frame), strips x \(strips.map { $0.bounds.origin.x }.sorted())")
    #expect(button.frame.origin.x.value < 40, "the button is at the physical left: \(button.frame)")
    #expect(!strips.isEmpty)
    #expect(strips.count == ScrollEdgeFade.steps && strips.allSatisfy { $0.bounds.origin.x >= left && $0.bounds.origin.x < left + 24 },
            "at the start only the physical left, beside the button, fades")
    m.selected = "t7"; settle(w)
    let both = fadeStrips(w)
    #expect(both.contains { $0.bounds.origin.x >= 400 - 24 } && both.contains { $0.bounds.origin.x >= left && $0.bounds.origin.x < left + 24 },
            "scrolled: both ends, the left one beside the button")
}
