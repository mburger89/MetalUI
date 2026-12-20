@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import Testing

// `UC-D`: on a touch device a menu is native. These are the core's half, on macOS: what the core hands `presentMenu` (the
// anchor's width, a destructive mark) and how the touch session behaves under a menu the platform shows. A headless window
// presents natively by default and records the menu. The UIKit half (`makeUIMenu`, the anchor button) is
// `Examples/iOSDemo`'s `UIKitMenuTests`. Each test names the mutation that reddens it.

@MainActor private final class MenuLog {
    var presses = 0
    var chosen: [String] = []
}

private struct MenuTarget: Component {
    let log: MenuLog
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Button("Target") { log.presses += 1 }
                .contextMenu { Button("Copy") { log.chosen.append("Copy") } }
                .frame(width: Pixels(100), height: Pixels(30))
            Button("Other") { log.presses += 100 }.frame(width: Pixels(100), height: Pixels(30))
        }
    }
}

private struct PullDownTarget: Component {
    let log: MenuLog
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Menu("Actions") {
                Button("Copy") { log.chosen.append("Copy") }
                Button("Delete", role: .destructive) { log.chosen.append("Delete") }
            }
            .frame(width: Pixels(120), height: Pixels(30))
            Spacer()
        }
    }
}

private struct RoleMenu: Component {
    let role: ButtonRole?
    var content: some ElementGroup {
        Menu("Actions") { Button("Copy") {}; Button("Delete", role: role) {} }.frame(width: Pixels(120), height: Pixels(30))
    }
}

@MainActor private func menuWindow<C: Component>(options: HeadlessPlatformWindow.Options = .init(),
                                                 _ content: @escaping @MainActor () -> C) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 300), options: options) { VStack(spacing: 0) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func center(of w: TestWindow, _ label: String) throws -> Point<Pixels> {
    let f = try w.element(label: label).frame
    return Point(x: Pixels(f.origin.x.value + f.size.width.value / 2), y: Pixels(f.origin.y.value + f.size.height.value / 2))
}

/// **A pull-down sends its button's width and top**, so UIKit presents it from the button's rectangle. Mutation: the anchor's
/// `width` left `nil` in `openContextMenu(of:_:)`.
@Test @MainActor func aPullDownSendsItsButtonsWidth() throws {
    let w = try menuWindow { PullDownTarget(log: MenuLog()) }
    let button = try w.element(label: "Actions").frame
    w.tap(at: try center(of: w, "Actions"))
    let menu = try #require(w.platformWindow.presentedMenus.last?.menu, "the menu was presented")
    #expect(menu.anchorWidth == button.size.width.value, "\(String(describing: menu.anchorWidth)) against \(button.size.width.value)")
    #expect(menu.anchorTop == button.origin.y.value)
    #expect(w.platformWindow.presentedMenus.last?.at.x == button.origin.x)
}

/// **A context menu has no anchor width**: it anchors at the finger. Mutation: the width given to every menu.
@Test @MainActor func aContextMenuHasNoAnchorWidth() throws {
    let w = try menuWindow { MenuTarget(log: MenuLog()) }
    w.longPress(at: try center(of: w, "Target"))
    let menu = try #require(w.platformWindow.presentedMenus.last?.menu, "the menu was presented")
    #expect(menu.anchorWidth == nil && menu.anchorTop == nil)
}

/// **A destructive button is marked** in the menu the platform gets, and only it; the drawn panel lays out as it did.
/// Mutation: `isDestructive: false` in `Button._menuNodes`.
@Test @MainActor func aDestructiveButtonIsMarked() throws {
    let w = try menuWindow { PullDownTarget(log: MenuLog()) }
    w.tap(at: try center(of: w, "Actions"))
    let items = try #require(w.platformWindow.presentedMenus.last?.menu.items)
    #expect(items.map(\.isDestructive) == [false, true], "\(items.map { ($0.title, $0.isDestructive) })")

    // The drawn menu (SDL's) shows the same two rows, the same size as a menu with no role: nothing is styled by it.
    func drawnSize(role: ButtonRole?) throws -> Size<Pixels> {
        let w = try menuWindow(options: .init(presentsMenusNatively: false)) { RoleMenu(role: role) }
        w.tap(at: try center(of: w, "Actions"))
        return try #require(w.window.menuSession?.levels.first).frame.size
    }
    #expect(try drawnSize(role: .destructive) == drawnSize(role: nil))
}

/// **A long press opens one native menu, and the lift clicks nothing**: no second menu, the button under the finger does not
/// fire, and the session ends with nothing claimed. Mutation: the lift in `.menu` sent as `mouseUp`.
@Test @MainActor func aLongPressOpensOneNativeMenuAndTheLiftClicksNothing() throws {
    let log = MenuLog()
    let w = try menuWindow { MenuTarget(log: log) }
    let c = try center(of: w, "Target")
    w.touchDown(at: c)
    w.advance(by: TouchConstants.longPressDuration + 0.1)
    #expect(w.platformWindow.presentedMenus.count == 1)
    #expect(w.window.menuSession?.isNative == true)
    w.touchUp(at: c)
    #expect(w.platformWindow.presentedMenus.count == 1, "the lift opened no second menu")
    #expect(log.presses == 0, "the lift clicked nothing")
    #expect(w.window.touchSession == nil && w.window.menuClaimsRelease == nil, "the lift's release was claimed")
}

/// **After a dismissal the next tap works**: the menu is dismissed with the finger still down, the finger lifts, and a tap
/// on a button fires it. Mutation: the touch session left in `.menu` at the lift.
@Test @MainActor func afterADismissalTheNextTapWorks() throws {
    let log = MenuLog()
    let w = try menuWindow { MenuTarget(log: log) }
    let c = try center(of: w, "Target")
    w.touchDown(at: c)
    w.advance(by: TouchConstants.longPressDuration + 0.1)
    try w.dismissMenu()
    w.touchUp(at: c)
    #expect(w.window.menuSession == nil, "the dismissal ended the session")
    // A new finger, as UIKit's ids go: the old session must not still own the touch.
    let other = try center(of: w, "Other")
    w.touchDown(at: other, id: 1)
    w.touchUp(at: other, id: 1)
    #expect(log.presses == 100, "the tap after it fired the button: \(log.presses)")
}

/// **A finger moving under a native menu sends no move**: the menu is UIKit's, so the core's pointer stays where the menu
/// opened. Mutation: the `isNative` return in the `.menu` case of `touchMoved`.
@Test @MainActor func aFingerMovingUnderANativeMenuSendsNoMove() throws {
    let w = try menuWindow { MenuTarget(log: MenuLog()) }
    let c = try center(of: w, "Target")
    w.touchDown(at: c)
    w.advance(by: TouchConstants.longPressDuration + 0.1)
    #expect(w.window.menuSession?.isNative == true)
    let before = w.window.lastMousePosition
    let far = Point(x: Pixels(c.x.value + 5), y: Pixels(c.y.value + 40))   // past the slop
    w.touchMove(to: far)
    #expect(w.window.lastMousePosition == before, "the pointer moved to \(w.window.lastMousePosition)")
    w.touchUp(at: far)
}

/// **A touch `Menu` is as tall as its label, and so is a button whose label is several elements** (the screenshot finding of record
/// 521: a `Menu`'s label is its title and an empty indicator `Text`, and laid straight into the touch button's box it was as tall as
/// the offer, 576 points in a 600-point window). The sibling below it sits one label and one gap further down. Mutation: the label
/// back into the box without its own row (`configuration.label` for `label` in `TouchButtonStyle.makeBody`).
@Test @MainActor func aTouchMenuIsAsTallAsItsLabel() throws {
    let options = HeadlessPlatformWindow.Options(interfaceTraits: PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false))
    @MainActor func belowY(@ElementBuilder _ top: @escaping @MainActor () -> some ElementGroup) throws -> Float {
        let w = try harnessWindow(size: sz(400, 600), options: options) {
            VStack(spacing: Pixels(14)) { top(); Text("below") }.frame(maxHeight: .infinity, alignment: .top)
        }
        for _ in 0..<3 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
        return try w.element(label: "below").frame.origin.y.value
    }
    let menu = try belowY { Menu("Menu") { Button("A") {} } }
    let button = try belowY { Button("Menu") {} }
    let two = try belowY { Button(action: {}) { Text("Menu"); Text("") } }
    #expect(abs(menu - button) < 1 && abs(two - button) < 1, "below a menu \(menu), a button \(button), a two-element label \(two)")
}
