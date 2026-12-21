import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 9 (`UT-H`, record 521): the keyboard as a safe area. The expected frames are probe `IOS-P6`'s and `IOS-P9`'s
// (`docs/probes/swiftui-ios-text-probes.swift`): a 402 x 874 window with insets top 62 and bottom 34, the keyboard's top at 546 (328
// high). A headless window that hosts text input stands for iOS; each test names the mutation that reddens it.

private let winSize = sz(402, 874)
private let insets = Edges(top: Pixels(62), right: Pixels(0), bottom: Pixels(34), left: Pixels(0))

private struct Arm<Body: ElementGroup>: Component {
    let body: @MainActor () -> Body
    var content: some ElementGroup { body() }
}

@MainActor private func keyboardWindow<Body: ElementGroup>(hosted: Bool = true, natively: Bool = true, accessibility: Bool = false,
                                                           @ElementBuilder _ body: @escaping @MainActor () -> Body) throws -> TestWindow {
    let w = try harnessWindow(size: winSize, options: .init(presentsAlertsNatively: natively, accessibilityClientActive: accessibility,
                                                            hostsTextInput: hosted)) { VStack(spacing: 0) { Arm(body: body) } }
    w.setSafeAreaInsets(insets)
    return w
}

@MainActor private func raise(_ w: TestWindow, _ height: Float) {
    w.platformWindow.setKeyboardOverlap(KeyboardOverlap(height: Pixels(height), isMoving: false))
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
}

private func xywh(_ b: Bounds<Pixels>) -> [Float] { [b.origin.x.value, b.origin.y.value, b.size.width.value, b.size.height.value] }
@MainActor private func frame(_ w: TestWindow, _ id: String) throws -> [Float] { xywh(try w.frame(ofID: id)) }

private final class InsetsLog { var values: [EdgeInsets] = [] }

/// **P6, plain root: the root ends at the keyboard's top.** Mutation: `SafeAreaRootLayout` takes the bottom inset alone.
@Test @MainActor func aRootViewEndsAtTheKeyboardsTop() throws {
    let w = try keyboardWindow { Color.red.id("c") }
    #expect(try frame(w, "c") == [0, 62, 402, 778])
    raise(w, 328)
    #expect(try frame(w, "c") == [0, 62, 402, 484])
    raise(w, 0)
    #expect(try frame(w, "c") == [0, 62, 402, 778], "hiding the keyboard restores the frame")
}

/// **P6: the keyboard and the bottom inset are not added** (the larger of the two): a keyboard shorter than the 34-point inset
/// changes nothing, and 100 leaves 712 high. Mutation: `max(insets.bottom, keyboard)` becomes their sum.
@Test @MainActor func theKeyboardAndTheBottomInsetAreNotAdded() throws {
    let w = try keyboardWindow { Color.red.id("c") }
    raise(w, 20)
    #expect(try frame(w, "c") == [0, 62, 402, 778])
    raise(w, 100)
    #expect(try frame(w, "c") == [0, 62, 402, 712])
}

/// **P6: `.ignoresSafeArea(.container)` ends at the keyboard's top, `.keyboard` stays at the container's line, `.all` fills the window,
/// and `.container` on the bottom edge alone ends at the keyboard.** Mutation: `.container` grows to the window's bottom under the keyboard.
@Test @MainActor func theRegionsAreIgnoredApart() throws {
    func run(_ regions: SafeAreaRegions, edges: Edge.Set = .all) throws -> [Float] {
        let w = try keyboardWindow { Color.red.id("c").ignoresSafeArea(regions, edges: edges) }
        raise(w, 328)
        return try frame(w, "c")
    }
    #expect(try run(.container) == [0, 0, 402, 546])
    #expect(try run(.keyboard) == [0, 62, 402, 778])
    #expect(try run(.all) == [0, 0, 402, 874])
    #expect(try run(.container, edges: .bottom) == [0, 62, 402, 484])
    #expect(try run([.keyboard], edges: .bottom) == [0, 62, 402, 778])
}

/// **Without a keyboard `.container` and `.all` are as before and `.keyboard` does nothing.** Mutation: `.keyboard` grows with no keyboard up.
@Test @MainActor func withoutAKeyboardTheRegionsAreAsBefore() throws {
    func run(_ regions: SafeAreaRegions) throws -> [Float] {
        let w = try keyboardWindow { Color.red.id("c").ignoresSafeArea(regions) }
        return try frame(w, "c")
    }
    #expect(try run(.container) == [0, 0, 402, 874])
    #expect(try run(.all) == [0, 0, 402, 874])
    #expect(try run(.keyboard) == [0, 62, 402, 778])
}

/// **P6: a scope in a `.keyboard`-ignoring root still sees the container's bottom inset (34), one in a plain root sees the keyboard's 328.**
/// Mutation: the ignoring node does not record the container's line for its child.
@Test @MainActor func theInsetsAScopeSeesFollowTheRegions() throws {
    func inset(_ regions: SafeAreaRegions?) throws -> EdgeInsets? {
        let log = InsetsLog()
        let w = try keyboardWindow {
            Color.clear.onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { log.values.append($0) }
                .ignoresSafeArea(regions ?? [], edges: regions == nil ? [] : .bottom)
        }
        raise(w, 328)
        return log.values.last
    }
    #expect(try inset(nil)?.bottom == Pixels(328))
    #expect(try inset(.keyboard)?.bottom == Pixels(34))
    #expect(try inset(.container)?.bottom == Pixels(328))
}

/// **P6: a `safeAreaInset` bar sits on the keyboard's line.** Mutation: the root layout's line stays at the container's.
@Test @MainActor func aBottomBarSitsOnTheKeyboard() throws {
    let w = try keyboardWindow {
        Color.red.id("c").safeAreaInset(edge: .bottom, spacing: Pixels(0)) { Color.blue.frame(height: Pixels(50)).id("bar") }
    }
    #expect(try frame(w, "bar") == [0, 790, 402, 50])
    raise(w, 328)
    #expect(try frame(w, "bar") == [0, 496, 402, 50])
    #expect(try frame(w, "c") == [0, 62, 402, 434])
}

/// **P6: a height change re-lays out at each step and settles.** Mutation: the overlap is read once, at the first stamp.
@Test @MainActor func theLayoutFollowsEveryStepOfTheKeyboard() throws {
    let w = try keyboardWindow { Color.red.id("c") }
    for height: Float in [60, 120, 200, 280, 328] {
        w.platformWindow.setKeyboardOverlap(KeyboardOverlap(height: Pixels(height), isMoving: height < 328))
        w.advance(by: 0.05)
        #expect(try frame(w, "c") == [0, 62, 402, 874 - height - 62], "at \(height)")
    }
}

/// **P6: while the keyboard moves, each display tick re-reads its height** (a platform animates it between two notices, so no callback
/// announces each step), and the last tick after it stops reads the resting height once more. Mutation: `advanceTextInput` does not
/// read the overlap while `isMoving` (the frame stays at the notice's 100).
@Test @MainActor func aMovingKeyboardIsFollowedByTheTickAlone() throws {
    let w = try keyboardWindow { Color.red.id("c") }
    w.platformWindow.setKeyboardOverlap(KeyboardOverlap(height: Pixels(100), isMoving: true))
    w.advance(by: 0.05)
    #expect(try frame(w, "c") == [0, 62, 402, 874 - 100 - 62])
    w.platformWindow.moveKeyboardOverlapWithoutNotice(KeyboardOverlap(height: Pixels(220), isMoving: true))
    w.advance(by: 0.05)
    #expect(try frame(w, "c") == [0, 62, 402, 874 - 220 - 62], "the tick followed the animation")
    w.platformWindow.moveKeyboardOverlapWithoutNotice(KeyboardOverlap(height: Pixels(328), isMoving: false))
    w.advance(by: 0.05)
    w.advance(by: 0.05)
    #expect(try frame(w, "c") == [0, 62, 402, 874 - 328 - 62], "the tick after the last notice read the resting height")
}

/// **A window with no text host takes no keyboard: the platform's overlap is never stamped.** Mutation: the stamp ignores `textInput == nil`.
@Test @MainActor func aWindowWithoutAHostIgnoresTheKeyboard() throws {
    let w = try keyboardWindow(hosted: false) { Color.red.id("c") }
    raise(w, 328)
    #expect(try frame(w, "c") == [0, 62, 402, 778])
}

/// **P9: a sheet is placed above the keyboard** (a tall one shrinks to the room). Mutation: `SheetPlacement` ignores the keyboard.
@Test @MainActor func aSheetIsCentredAboveTheKeyboard() throws {
    let shown = Binding<Bool>.constant(true)
    let w = try keyboardWindow {
        Color.green.sheet(isPresented: shown) { ScrollView { Color.blue.frame(height: Pixels(2000)) } }
    }
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let before = try #require(w.window.lastOpenPopovers.last(where: { $0.isModal })).bounds
    raise(w, 328)
    let after = try #require(w.window.lastOpenPopovers.last(where: { $0.isModal })).bounds
    #expect(after.origin.y.value + after.size.height.value <= 546, "the sheet ends above the keyboard: \(xywh(after)) from \(xywh(before))")
}

/// **P9: a drawn alert does not move** (it is placed from the window's top, so a keyboard below it changes nothing; SwiftUI's alert,
/// 190 high at y 209, did not move either). Mutation: the alert's window is narrowed by the keyboard and its panel moves.
@Test @MainActor func aDrawnAlertStaysWhereItWas() throws {
    let shown = Binding<Bool>.constant(true)
    let w = try keyboardWindow(natively: false, accessibility: true) { Color.green.alert("Delete?", isPresented: shown) { Button("OK") {} } }
    let before = try #require(try w.elements(role: .alert).first).frame
    raise(w, 328)
    let after = try #require(try w.elements(role: .alert).first).frame
    #expect(xywh(after) == xywh(before), "the alert stayed above the keyboard: \(xywh(after)) from \(xywh(before))")
}

/// **A page scroller scrolls its last row above the keyboard** (the iOS demo's native views page, whose 320-point spacer stood in for
/// this). Mutation: the scroller's viewport ignores the keyboard (the root stays at the container's line).
@Test @MainActor func aScrollersLastRowCanScrollAboveTheKeyboard() throws {
    let w = try keyboardWindow(accessibility: true) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Color.red.frame(height: Pixels(900)).id("top")
                Color.blue.frame(height: Pixels(40)).accessibilityIdentifier("last")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    raise(w, 328)
    for _ in 0..<10 { w.scroll(at: Point(x: Pixels(200), y: Pixels(300)), byDeltaX: 0, deltaY: -400); w.advance(by: 0.5) }
    let last = try w.element(identifier: "last").frame
    #expect(last.origin.y.value + last.size.height.value <= 874 - 328 + 0.5, "the last row ends above the keyboard's top: \(last)")
}
