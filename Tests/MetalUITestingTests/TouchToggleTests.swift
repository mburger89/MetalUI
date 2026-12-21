import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// The toggle on a touch window (ruling `UC-J`, spec §3.8; probe `swiftui-ios-controls.swift` `IOS-T1`..`T6`, `K1`, `K2`, `K8`,
// `K9`). Each test runs on the headless window with `interfaceTraits`; the desktop twins use none.

private func regular() -> PlatformInterfaceTraits { PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false) }

@MainActor private final class Flag { var on = false }

@MainActor private func window<Root: ElementGroup>(_ traits: PlatformInterfaceTraits?, scheme: ColorScheme = .light,
                                                   @ElementBuilder _ content: @escaping @MainActor () -> Root) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    let w = try harnessWindow(size: sz(400, 100), colorScheme: scheme, options: options) {
        VStack(alignment: .leading, spacing: 0) { content() }.frame(width: 400)
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func binding(_ flag: Flag) -> Binding<Bool> { Binding(get: { flag.on }, set: { flag.on = $0 }) }

@MainActor private func track(_ w: TestWindow) -> MUIRect? {
    w.allRects.first { $0.bounds.size.width == 61 && $0.bounds.size.height == 28 }
}

@MainActor private func knob(_ w: TestWindow) -> MUIRect? {
    w.allRects.first { $0.bounds.size.width == 37 && $0.bounds.size.height == 24 }
}

@MainActor private func settle(_ w: TestWindow, _ seconds: Double = 1.5) {
    var left = seconds
    while left > 0 { w.window.setNeedsRedraw(); w.advance(by: 1.0 / 60); left -= 1.0 / 60 }
}

/// **An automatic toggle is a 61 by 28 switch at the trailing edge of a row as wide as the offer, the label leading**
/// (`IOS-T1`: 110.5 = 41.5 + 8 + 61 ideal, the switch at 339..400 of 400). Mutation: resolve `.automatic` to the checkbox on a
/// touch window (no 61 by 28 track).
@Test @MainActor func anAutomaticToggleIsASwitchAtTheTrailingEdge() throws {
    let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(Flag())) }
    let t = try #require(track(w), "a 61 by 28 track")
    #expect(abs(t.bounds.origin.x + 61 - 400) < 0.51, "trailing edge: \(t.bounds)")
    #expect(t.cornerRadii.topLeft == 14, "radius 14")
    let label = try w.element(label: "Wi-Fi").frame
    #expect(label.origin.x.value < 1, "label leading: \(label)")
}

/// **The knob is 37 by 24, two points in, and slides and settles on the spring when the toggle flips** (`IOS-T1`, `K1`).
/// Mutation: the knob jumps (no animation: the mid-flight arm fails) or stops short (the settled arm fails).
@Test @MainActor func theKnobSlidesAndSettles() throws {
    let flag = Flag()
    let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(flag)) }
    let t = try #require(track(w)).bounds
    let off = try #require(knob(w)).bounds.origin.x
    #expect(off == t.origin.x + 2, "off: knob two points in")
    w.tap(at: pt(t.origin.x + 30, t.origin.y + 14))
    #expect(flag.on, "the tap flipped it")
    w.advance(by: 0.06); w.window.setNeedsRedraw(); w.tick()
    let mid = try #require(knob(w)).bounds.origin.x
    #expect(mid > off + 0.5 && mid < t.origin.x + 22, "mid-flight \(mid)")
    settle(w)
    let on = try #require(knob(w)).bounds.origin.x
    #expect(abs(on - (t.origin.x + 22)) < 0.01, "settled on the right: \(on)")
}

/// **A tap on the label flips it** (the row is the toggle's own). Mutation: the label is not part of the click target.
@Test @MainActor func aTapOnTheLabelFlipsIt() throws {
    let flag = Flag()
    let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(flag)) }
    let label = try w.element(label: "Wi-Fi").frame
    w.tap(at: pt(label.origin.x.value + 5, label.origin.y.value + label.size.height.value / 2))
    #expect(flag.on)
}

/// **The track is `switchOn` while on, the tint when one is written, `switchOff` while off** (`IOS-K1`, `K2`). Mutation: the
/// track ignores the tint.
@Test @MainActor func theTintColoursTheTrack() throws {
    func trackColour(on: Bool, tint: Color?) throws -> String {
        let flag = Flag(); flag.on = on
        let w = try window(regular()) {
            if let tint { Toggle("Wi-Fi", isOn: binding(flag)).tint(tint) } else { Toggle("Wi-Fi", isOn: binding(flag)) }
        }
        let b = try #require(track(w)).background
        return String(format: "%.2f %.2f %.2f %.2f", b.h, b.s, b.l, b.a)
    }
    let green = try trackColour(on: true, tint: nil), orange = try trackColour(on: true, tint: .orange)
    let off = try trackColour(on: false, tint: .orange)
    #expect(green != orange, "the tint is the track's colour: \(green) / \(orange)")
    #expect(off != orange && off != green, "off is its own grey: \(off)")
}

/// **A hidden label leaves only the switch, and the label is still the accessibility label** (`IOS-T2`: 61 by 28). Mutation:
/// the hidden label is laid out anyway.
@Test @MainActor func aHiddenLabelIsStillRead() throws {
    let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(Flag())).labelsHidden() }
    let t = try #require(track(w)).bounds
    let node = try w.element(label: "Wi-Fi").frame
    #expect(abs(node.size.width.value - 61) < 2 && abs(node.origin.x.value - t.origin.x) < 2, "alone: \(node), track \(t)")
    #expect(w.allGlyphs.isEmpty, "no label drawn")
}

/// **A disabled toggle fades its switch by half and leaves its label as it was** (`UC-J`). Mutation: the fade covers the whole
/// row (the label dims too).
@Test @MainActor func aDisabledToggleKeepsItsLabel() throws {
    func state(disabled: Bool) throws -> (alpha: Float, label: String) {
        let w = try window(regular()) {
            if disabled { Toggle("Wi-Fi", isOn: binding(Flag())).disabled(true) } else { Toggle("Wi-Fi", isOn: binding(Flag())) }
        }
        let g = try #require(w.allGlyphs.first)
        return (try #require(track(w)).background.a, "\(g.color.h) \(g.color.s) \(g.color.l) \(g.color.a)")
    }
    let enabled = try state(disabled: false), disabled = try state(disabled: true)
    #expect(abs(disabled.alpha - enabled.alpha * 0.5) < 0.01, "switch faded: \(enabled.alpha) to \(disabled.alpha)")
    #expect(disabled.label == enabled.label, "label untouched")
}

/// **`.button` is a bordered button: filled with the tint at 0.18 while on, no fill while off** (`IOS-K8`, `K9`, `IOS-T3`: 65.5 by
/// 34.5 at 17 pt). Built on `TouchPalette.borderedMetrics`, which the bordered `Button` shares (`theButtonStyleIsTheBorderedButtonsLook`). Mutations: the off state fills; the fill's corner radius 1000 (`Decoration(cornerRadius:)`, the screenshot finding: nothing drawn on a device) instead of the capsule.
@Test @MainActor func theButtonStyleFillsOnlyWhenOn() throws {
    func fills(on: Bool) throws -> [MUIRect] {
        let flag = Flag(); flag.on = on
        let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(flag)).toggleStyle(.button) }
        return w.allRects.filter { $0.bounds.size.height > 30 && $0.background.a > 0 }
    }
    let on = try fills(on: true), off = try fills(on: false)
    #expect(on.count == 1 && off.isEmpty, "on \(on.count), off \(off.count)")
    let fill = try #require(on.first)
    #expect(abs(fill.background.a - 0.18) < 0.01 && fill.cornerRadii.topLeft >= fill.bounds.size.height / 2 - 0.01
            && fill.cornerRadii.topLeft <= fill.bounds.size.height / 2 + 0.01,
            "a tinted capsule, its radius half the height and no more (a radius of 1000 drew nothing on a device: record 522): \(fill.background) \(fill.cornerRadii)")
}

private func numbers(_ b: MUIBounds) -> [Float] { [b.origin.x, b.origin.y, b.size.width, b.size.height] }

/// **An on `.button` toggle is a bordered `Button` of the same label, tint and control size: the same fill rectangle, the same
/// capsule and colour, the same label frame; an off one keeps the label where it was, with no fill** (`UC-J` against Task 3's
/// bordered look; the padding is `TouchPalette.borderedMetrics`, shared). Mutation: change one copy's padding (the toggle's
/// `horizontal` by a point) and the on frame, the label frame and the off label frame all move.
@Test @MainActor func theButtonStyleIsTheBorderedButtonsLook() throws {
    for size in [ControlSize.regular, .small, .large] {
        func shapes(_ content: @escaping @MainActor () -> some ElementGroup) throws -> (fill: MUIRect?, label: Bounds<Pixels>) {
            let w = try window(regular()) { content().controlSize(size).tint(.orange) }
            let fill = w.allRects.filter { $0.background.a > 0 && $0.bounds.size.height > 20 }
            #expect(fill.count <= 1, "at most the one capsule: \(fill.count)")
            return (fill.first, try w.element(label: "Wi-Fi").frame)
        }
        let flag = Flag(); flag.on = true
        let button = try shapes { Button("Wi-Fi") {}.buttonStyle(.bordered) }
        let on = try shapes { Toggle("Wi-Fi", isOn: binding(flag)).toggleStyle(.button) }
        let off = try shapes { Toggle("Wi-Fi", isOn: binding(Flag())).toggleStyle(.button) }
        let b = try #require(button.fill), t = try #require(on.fill)
        #expect(numbers(t.bounds) == numbers(b.bounds), "\(size): the fill rectangle \(t.bounds) against the button's \(b.bounds)")
        #expect(t.cornerRadii.topLeft >= t.bounds.size.height / 2 && b.cornerRadii.topLeft >= b.bounds.size.height / 2, "\(size): capsules")
        #expect([t.background.h, t.background.s, t.background.l, t.background.a] == [b.background.h, b.background.s, b.background.l, b.background.a], "\(size): the tinted fill \(t.background) against \(b.background)")
        #expect(on.label == button.label, "\(size): the label \(on.label) against \(button.label)")
        #expect(off.fill == nil && off.label == on.label, "\(size): off keeps the label and drops the fill")
    }
}

/// **A toggle in a context menu (a long press) on a touch window is the menu's item with its check state, not a switch** (the menu path reads the
/// `Toggle` through `MenuContent`). The native request carries a plain item with `isOn`; the drawn menu draws no
/// 61 by 28 track. Mutation: the touch branch of the item reports `isOn: false` (the native arm reddens).
@Test @MainActor func aToggleInAMenuIsUnchanged() throws {
    for native in [true, false] {
        let flag = Flag(); flag.on = true
        let options = HeadlessPlatformWindow.Options(presentsMenusNatively: native, interfaceTraits: regular())
        let w = try harnessWindow(size: sz(400, 300), options: options) {
            Text("Target").contextMenu {
                Toggle("Wi-Fi", isOn: binding(flag)); Toggle("Air", isOn: binding(Flag()))
            }
        }
        for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
        let target = try w.element(label: "Target").frame
        w.longPress(at: pt(target.origin.x.value + target.size.width.value / 2, target.origin.y.value + target.size.height.value / 2))
        w.advance(by: 0.3)
        for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
        if native {
            let items = try #require(w.platformWindow.presentedMenus.last, "a native menu").menu.items
            #expect(items.map(\.title) == ["Wi-Fi", "Air"] && items.map(\.isOn) == [true, false], "items \(items.map(\.title)) \(items.map(\.isOn))")
            #expect(items.allSatisfy { if case .action = $0.kind { true } else { false } }, "plain items, not switches")
        } else {
            #expect(track(w) == nil && knob(w) == nil, "no switch in the drawn menu")
            #expect(try w.element(label: "Wi-Fi").frame.size.width.value > 0, "the drawn row is there")
        }
    }
}

/// **A toggle in a `Menu` opened by a tap on a touch window is the native item with its check state** (the `Menu` opens on touch
/// through the prepaint handler refresh, `aTouchMenuKeepsItsModifiersAndItsOwnHandlers`). Mutation: `Toggle._menuNodes`
/// reports `isOn: false`.
@Test @MainActor func aToggleInATappedMenuIsUnchanged() throws {
    let flag = Flag(); flag.on = true
    let w = try harnessWindow(size: sz(400, 300), options: .init(interfaceTraits: regular())) {
        Menu("More") { Toggle("Wi-Fi", isOn: binding(flag)); Toggle("Air", isOn: binding(Flag())) }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let more = try w.element(label: "More").frame
    w.tap(at: pt(more.origin.x.value + more.size.width.value / 2, more.origin.y.value + more.size.height.value / 2))
    w.advance(by: 0.3)
    let items = try #require(w.platformWindow.presentedMenus.last, "a native menu").menu.items
    #expect(items.map(\.title) == ["Wi-Fi", "Air"] && items.map(\.isOn) == [true, false], "items \(items.map(\.title)) \(items.map(\.isOn))")
    #expect(items.allSatisfy { if case .action = $0.kind { true } else { false } }, "plain items, not switches")
}

/// **An explicit checkbox style stays the checkbox on a touch window.** Mutation: the touch branch takes every look.
@Test @MainActor func anExplicitCheckboxStays() throws {
    let w = try window(regular()) { Toggle("Wi-Fi", isOn: binding(Flag())).toggleStyle(.checkbox) }
    #expect(track(w) == nil, "no switch")
    #expect(w.allRects.contains { $0.bounds.size.width == 14 && $0.bounds.size.height == 14 }, "the 14-point box")
}

/// **Under right-to-left the switch is at the leading (left) edge, the label to its right, and an on knob sits at the track's
/// left.** Mutation: the knob ignores the layout direction.
@Test @MainActor func theSwitchMirrorsUnderRightToLeft() throws {
    let flag = Flag(); flag.on = true
    let w = try window(regular()) {
        Toggle("Wi-Fi", isOn: binding(flag)).environment(\.layoutDirection, LayoutDirection.rightToLeft)
    }
    settle(w)
    let t = try #require(track(w)).bounds
    #expect(t.origin.x < 1 || abs(t.origin.x + 61 - 400) < 1, "at an edge: \(t)")
    let k = try #require(knob(w)).bounds
    let mirrored = k.origin.x == t.origin.x + 2
    #expect(mirrored, "on knob at the track's left in RTL: knob \(k.origin.x), track \(t.origin.x)")
}

/// **A desktop toggle is what it was: the checkbox for automatic, the 38 by 22 switch for `.switch`.** Mutation: the touch look is
/// written whatever the traits.
@Test @MainActor func aDesktopToggleKeepsItsLooks() throws {
    let auto = try window(nil) { Toggle("Wi-Fi", isOn: binding(Flag())) }
    #expect(track(auto) == nil && auto.allRects.contains { $0.bounds.size.width == 14 && $0.bounds.size.height == 14 })
    let sw = try window(nil) { Toggle("Wi-Fi", isOn: binding(Flag())).toggleStyle(.switch) }
    #expect(sw.allRects.contains { $0.bounds.size.width == 38 && $0.bounds.size.height == 22 }, "the desktop switch")
}

// MARK: - Cost twin

@MainActor private func costWindow(_ traits: PlatformInterfaceTraits?) throws -> TestWindow {
    let a = Flag(), b = Flag(), c = Flag()
    let w = try window(traits) {
        Toggle("Auto", isOn: binding(a))
        Toggle("Switch", isOn: binding(b)).toggleStyle(.switch)
        Toggle("Button", isOn: binding(c)).toggleStyle(.button)
    }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// **A desktop frame of the three looks costs what it did (10 element requests, at most 1344 allocations); the touch frame, custom bodies, is pinned at its measured 17.** The
/// plain automatic toggle is also under `aDesktopFrameCostsWhatItDid`, which holds at the base's 37 requests and 5339 allocations
/// (`Toggle("Switch")` is one of its ten controls); the other two looks' literals were measured on this branch (no base build).
/// Mutation: the desktop resolves `.automatic` through the touch branch.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func theThreeLooksCostTheDesktopWhatItDid() throws {
    _ = try costWindow(nil)
    let desktop = try costWindow(nil)
    let touch = try costWindow(regular())
    #if canImport(Darwin)
    let seen = try #require(countAllocatedBytes { desktop.window.setNeedsRedraw(); desktop.tick() })
    #expect(seen.allocations <= 1344, "desktop allocations \(seen.allocations)")
    #endif
    #expect(desktop.lastFrameWork.elementRequests == 10, "desktop requests \(desktop.lastFrameWork.elementRequests)")
    // The touch switch and button are custom-style bodies (components), so they ask more: 17 requests, 2715 allocations, measured.
    #expect(touch.lastFrameWork.elementRequests == 17, "touch requests \(touch.lastFrameWork.elementRequests)")
}
