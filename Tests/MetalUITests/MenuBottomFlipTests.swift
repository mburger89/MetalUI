import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUIAppKit
@testable import MetalUI

// A pull-down that cannot fit below its button opens above it, `MN-AU` (record
// 463). SwiftUI's side is `docs/probes/swiftui-menu-edge.swift` E1..E6: below
// the button while the room lasts (E1, past the window if the screen has room),
// else the menu's bottom edge 3 pt above the button's top (E2; a `.menu`
// Picker 0 pt, E4). 400 x 400 `FakePlatformWindow`s, as `PullDownMenuTests`.

private func px(_ v: Float) -> Pixels { Pixels(v) }
private func pt(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: px(x), y: px(y)) }
private func centre(_ b: Bounds<Pixels>) -> Point<Pixels> {
    pt(b.origin.x.value + b.size.width.value / 2, b.origin.y.value + b.size.height.value / 2)
}

/// A five-item `Menu` whose button sits `above` points over the 400-pt
/// window's bottom (`nil`: at the top), in a window that draws its menus
/// itself or hands them to the platform.
@MainActor private func menuWindow(native: Bool, buttonTop: Float) throws -> (Window, FakePlatformWindow) {
    let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 400) {
        Column {
            Box().frame(width: px(100), height: px(buttonTop))
            Menu("Mode") { for index in 0..<5 { Button("Item \(index)") {} } }
            Box().frame(width: px(100), height: px(376 - buttonTop))
        }.frame(width: px(400), height: px(400))
    }
    platform.presentsMenusNatively = native
    platform.simulateAccessibilityRequest(.activate)
    window.drawFrameIfNeeded()
    window.setNeedsRedraw()
    window.drawFrameIfNeeded()
    return (window, platform)
}

@MainActor private func buttonFrame(_ platform: FakePlatformWindow) throws -> Bounds<Pixels> {
    let tree = try #require(platform.publishedAccessibilityTrees.last)
    let (node, _) = try #require(tree.nodes.first { $0.value.role == .menuButton })
    return try #require(tree.geometry[node]?.frame)
}

@MainActor private func open(_ platform: FakePlatformWindow, _ frame: Bounds<Pixels>) {
    platform.simulateInput(.mouseDown(MouseEvent(position: centre(frame))))
    platform.simulateInput(.mouseUp(MouseEvent(position: centre(frame))))
}

/// The drawn panel's frame after a click on a button `buttonTop` down the window.
@MainActor private func drawnPanel(buttonTop: Float) throws -> (panel: Bounds<Pixels>, button: Bounds<Pixels>) {
    let (window, platform) = try menuWindow(native: false, buttonTop: buttonTop)
    let frame = try buttonFrame(platform)
    open(platform, frame)
    let level = try #require(window.menuSession?.levels.first, "the drawn panel opened")
    withExtendedLifetime(window) {}
    return (level.frame, frame)
}

/// A button near the window's bottom: the drawn panel (118 pt, five rows) does
/// not fit below it, so its bottom edge sits 3 pt above the button's top, not
/// on the press point (the button's bottom). Mutation: `flipTo` dropped from
/// `openContextMenu`'s `place` call (the panel then covers the button).
@MainActor
@Test func aDrawnPullDownNearTheBottomOpensAboveItsButton() throws {
    let (panel, button) = try drawnPanel(buttonTop: 340)
    #expect(panel.origin.y.value + panel.size.height.value == button.origin.y.value - 3,
            "bottom 3 pt above the button: panel \(panel), button \(button)")
    #expect(panel.origin.x == button.origin.x)
}

/// With room below, the panel opens at the button's bottom-leading corner as
/// before, at the window's middle and at its top.
@MainActor
@Test(arguments: [Float(0), 150]) func aDrawnPullDownWithRoomOpensBelowItsButtonAsBefore(buttonTop: Float) throws {
    let (panel, button) = try drawnPanel(buttonTop: buttonTop)
    #expect(panel.origin.y.value == button.origin.y.value + button.size.height.value, "panel \(panel), button \(button)")
    #expect(panel.origin.x == button.origin.x)
}

/// A button too near the top for either side keeps the in-window clamp.
@MainActor
@Test func aFlippedDrawnPanelStaysInsideTheWindow() throws {
    let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 100) {
        Column {
            Box().frame(width: px(100), height: px(60))
            Menu("Mode") { for index in 0..<5 { Button("Item \(index)") {} } }
            Box()
        }.frame(width: px(100), height: px(100))
    }
    platform.presentsMenusNatively = false
    platform.simulateAccessibilityRequest(.activate)
    window.drawFrameIfNeeded()
    window.setNeedsRedraw()
    window.drawFrameIfNeeded()
    open(platform, try buttonFrame(platform))
    let panel = try #require(window.menuSession?.levels.first).frame
    #expect(panel.origin.y.value >= MenuPanel.margin
            && panel.origin.y.value + panel.size.height.value <= 100 - MenuPanel.margin, "\(panel)")
}

/// A native request carries the button's top edge and gap for the platform to
/// flip against; the position is the corner as before. A `.menu` Picker asks
/// for no gap (E4). Mutation: `anchor:` dropped from `openContextMenu(of:)`.
@MainActor
@Test func aNativePullDownCarriesItsButtonsTopAndTheCornerAsBefore() throws {
    let (window, platform) = try menuWindow(native: true, buttonTop: 340)
    let frame = try buttonFrame(platform)
    open(platform, frame)
    let presented = try #require(platform.presentedMenus.last)
    #expect(presented.at == pt(frame.origin.x.value, frame.origin.y.value + frame.size.height.value))
    #expect(presented.menu.anchorTop == frame.origin.y.value && presented.menu.anchorGap == 3)
    withExtendedLifetime(window) {}
}

/// `Window.place` with a `flipTo` flips onto it; without, onto the point.
@MainActor
@Test func aPanelFlipsOntoTheTargetItIsGivenAndOntoThePointOtherwise() {
    let size = Size(width: px(100), height: px(118))
    let window = Size(width: px(400), height: px(400))
    #expect(MenuPanel.place(size: size, at: pt(10, 360), in: window, flipTo: 337).y.value == 337 - 118)
    #expect(MenuPanel.place(size: size, at: pt(10, 360), in: window).y.value == 360 - 118)
    #expect(MenuPanel.place(size: size, at: pt(10, 100), in: window, flipTo: 77).y.value == 100)
}

/// AppKit's placement: the corner while the screen has room, else the point
/// that puts the menu's bottom `gap` above the button's top (AppKit starts the
/// window `topInset` above its point). Probe E2 (785..915 for a button at 918),
/// E4 (788..918, gap 0). Mutation: the `+ topInset` dropped.
@MainActor
@Test func anAppKitPullDownFlipsOnlyWhereTheScreenCannotFitItBelow() {
    let top = AppKitMenuPlacement.popUpY(corner: 612, anchorTop: 588, gap: 3, menuHeight: 130, roomBelow: 378)
    #expect(top == 612, "room below: the corner, E5")
    let exact = AppKitMenuPlacement.popUpY(corner: 612, anchorTop: 588, gap: 3, menuHeight: 130, roomBelow: 130)
    #expect(exact == 612, "exactly fitting stays below")
    let flipped = AppKitMenuPlacement.popUpY(corner: 942, anchorTop: 918, gap: 3, menuHeight: 130, roomBelow: 48)
    #expect(flipped + 130 - AppKitMenuPlacement.topInset == 918 - 3, "bottom edge 3 pt above the button: \(flipped)")
    let picker = AppKitMenuPlacement.popUpY(corner: 942, anchorTop: 918, gap: 0, menuHeight: 130, roomBelow: 48)
    #expect(picker + 130 - AppKitMenuPlacement.topInset == 918)
}

/// Steady-frame cost: opening a menu with room or flipped adds no element
/// request to the frame that follows, and an idle frame with a closed menu
/// costs the same wherever the button is (no per-frame code is touched).
@MainActor
@Test func openingAMenuCostsNoMoreRequestsWhereverItOpens() throws {
    var results: [Int] = []
    for top: Float in [0, 150, 340] {
        let (window, platform) = try menuWindow(native: false, buttonTop: top)
        var requests = -1
        window.testingOnFrameAdopted { requests = $0.elementRequests }
        window.setNeedsRedraw()
        window.drawFrameIfNeeded()
        let idle = requests
        open(platform, try buttonFrame(platform))
        window.drawFrameIfNeeded()
        window.setNeedsRedraw()
        window.drawFrameIfNeeded()
        results.append(idle)
        #expect(requests == idle, "open at \(top): \(requests) vs idle \(idle)")
    }
    #expect(Set(results).count == 1, "the idle frame costs the same wherever the button is: \(results)")
}

@MainActor private final class FlipChoice {
    var value = 0
    var binding: Binding<Int> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

/// A `.menu` Picker near the bottom asks the platform for gap 0 (probe E4:
/// menu 788..918 for a button at 918) and its drawn panel's bottom sits ON the
/// button's top, unlike a `Menu`'s 3 pt. Mutation: the Picker passes gap 3
/// (`PickerMenu.swift`'s `flipGap: 0` removed) reddens both arms.
@MainActor
@Test(arguments: [true, false]) func aMenuPickerNearTheBottomFlipsWithNoGap(native: Bool) throws {
    let model = FlipChoice()
    let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 400) {
        Column {
            Box().frame(width: px(100), height: px(340))
            Picker("Mode", selection: model.binding) {
                for index in 0..<5 { Text("Item \(index)").tag(index) }
            }.pickerStyle(.menu)
            Box().frame(width: px(100), height: px(36))
        }.frame(width: px(400), height: px(400))
    }
    platform.presentsMenusNatively = native
    platform.simulateAccessibilityRequest(.activate)
    window.drawFrameIfNeeded()
    window.setNeedsRedraw()
    window.drawFrameIfNeeded()
    let tree = try #require(platform.publishedAccessibilityTrees.last)
    let (node, _) = try #require(tree.nodes.first { $0.value.role == .popUpButton })
    let frame = try #require(tree.geometry[node]?.frame)
    open(platform, frame)
    if native {
        let menu = try #require(platform.presentedMenus.last).menu
        #expect(menu.anchorTop == frame.origin.y.value && menu.anchorGap == 0)
    } else {
        let panel = try #require(window.menuSession?.levels.first).frame
        #expect(panel.origin.y.value + panel.size.height.value == frame.origin.y.value,
                "bottom on the button's top: panel \(panel), button \(frame)")
    }
}
