import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// The divider, stepper and colour well on a touch window (rulings `UC-H` and `UC-L`, spec §3.6 and §3.10; probe
// `swiftui-ios-controls.swift` `IOS-S2`, `IOS-W1`). Each test runs on the headless window with `interfaceTraits`.

private func regular() -> PlatformInterfaceTraits { PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false) }
private func compact() -> PlatformInterfaceTraits { PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: true) }

@MainActor private final class Taps {
    var right = 0
}

@MainActor private func splitWindow(_ traits: PlatformInterfaceTraits?, taps: Taps) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    return try harnessWindow(size: sz(400, 300), options: options) {
        HSplitView {
            // Both panes are hit targets of their own: a touch press falls back to the nearest hitbox grown to 44 points
            // only where nothing contains it (`UK-D`), which would hide the divider's own 10 points.
            Color.red.frame(minWidth: 100).onTapGesture {}
            // A button 11 points inside the right pane, so only its first points are under the divider's wide hit area.
            HStack(spacing: 0) {
                Color.clear.frame(width: 11).onTapGesture {}
                Button("Right") { taps.right += 1 }
                Spacer()
            }
        }
    }
}

@MainActor private func dividerX(_ w: TestWindow) throws -> Float {
    let divider = try w.elements(role: .splitter)[0].frame
    return divider.origin.x.value + divider.size.width.value / 2
}

@MainActor private func paneWidth(_ w: TestWindow) throws -> Double {
    Double(try w.accessibilityTree.nodes[try w.elements(role: .splitter)[0].id]?.value ?? "") ?? -1
}

@MainActor private func drag(_ w: TestWindow, from x: Float, by dx: Float) {
    w.touchDown(at: pt(x, 150))
    w.touchMove(to: pt(x + dx / 2, 150))
    w.touchMove(to: pt(x + dx, 150))
    w.touchUp(at: pt(x + dx, 150))
}

/// **On a touch window a press ten points from the divider's line takes the divider, and eleven does not** (`UC-H`: the drag area
/// is 20 wide, centred). Mutation: the area stays 6 (the first arm moves nothing) or becomes 24 (the eleven-point arm moves it).
@Test @MainActor func aDividerIsTakenTenPointsAway() throws {
    let taps = Taps()
    for (offset, moves) in [(Float(9.5), true), (Float(-9.5), true), (Float(11), false), (Float(-11), false)] {
        let w = try splitWindow(regular(), taps: taps)
        let before = try paneWidth(w), x = try dividerX(w)
        drag(w, from: x + offset, by: 30)
        let after = try paneWidth(w)
        #expect(((after - before).magnitude > 10) == moves, "offset \(offset): \(before) to \(after)")
    }
}

/// **A press inside the old 6-point area but beyond the new... nothing: the desktop's area is still 6.** A pointer press 5 points
/// from the line on a window with no touch traits does not take the divider. Mutation: the 20 is written whatever the traits.
@Test @MainActor func aDesktopDividerKeepsItsSixPoints() throws {
    let w = try splitWindow(nil, taps: Taps())
    let before = try paneWidth(w), x = try dividerX(w)
    w.drag(from: pt(x + 5, 150), to: pt(x + 35, 150))
    #expect(try paneWidth(w) == before, "a pointer 5 points off the line moves nothing on a desktop")
    w.drag(from: pt(x + 2, 150), to: pt(x + 32, 150))
    #expect(try paneWidth(w) != before, "2 points off does")
}

/// **A row beside the divider still takes its tap past the 10th point.** The right button begins 11 points in; a tap on it past
/// the divider's area runs it, and a tap inside the area does not. Mutation: the hit area ignores the layer order (the divider
/// takes the press everywhere in 20 points of the right pane).
@Test @MainActor func aRowBesideTheDividerStillTakesItsTap() throws {
    let taps = Taps()
    let w = try splitWindow(regular(), taps: taps)
    let x = try dividerX(w)
    let button = try w.element(label: "Right").frame
    w.tap(at: pt(button.origin.x.value + button.size.width.value / 2, button.origin.y.value + button.size.height.value / 2))
    #expect(taps.right == 1, "a tap on the pane's own row")
    w.tap(at: pt(x + 5, 150))    // inside the divider's area
    #expect(taps.right == 1, "the divider took it")
}

// MARK: - Stepper

@MainActor private final class Count { var value = 5 }

@MainActor private func stepperWindow(_ traits: PlatformInterfaceTraits?, count: Count, hideLabel: Bool = false) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    let binding = Binding(get: { count.value }, set: { count.value = $0 })
    return try harnessWindow(size: sz(400, 100), options: options) {
        VStack(alignment: .leading, spacing: 0) {
            if hideLabel { Stepper("Count", value: binding).labelsHidden() } else { Stepper("Count", value: binding) }
        }
    }
}

@MainActor private func stepperControl(_ w: TestWindow) throws -> (x: Float, y: Float) {
    let rect = try #require(w.allRects.first { $0.bounds.size.width == 94 && $0.bounds.size.height == 32 }, "a 94 by 32 control")
    return (rect.bounds.origin.x, rect.bounds.origin.y)
}

/// **A touch stepper is a 94 by 32 capsule at the trailing edge of a row as wide as the offer, the title leading** (`IOS-S2`: 142.5
/// ideal, the control at 306..400 of 400). Mutation: the touch look is skipped (the control is the desktop's 20 by 24).
@Test @MainActor func aStepperIs94By32AtTheTrailingEdge() throws {
    let w = try stepperWindow(regular(), count: Count())
    let control = try stepperControl(w)
    #expect(abs(control.x + 94 - 400) < 0.51, "trailing edge: \(control)")
    let title = try w.element(label: "Count").frame
    #expect(title.origin.x.value < 1, "title leading: \(title)")
}

/// **Each half steps, the minus on the left and the plus on the right** (`IOS-S2`; `rowReverse` puts the increment first).
/// Mutation: the halves swap (the right one decrements).
@Test @MainActor func tappingEachHalfSteps() throws {
    let count = Count()
    let w = try stepperWindow(regular(), count: count)
    let control = try stepperControl(w)
    let y = control.y + 16
    w.tap(at: pt(control.x + 70, y))
    #expect(count.value == 6, "right half increments: \(count.value)")
    w.tap(at: pt(control.x + 24, y))
    w.tap(at: pt(control.x + 24, y))
    #expect(count.value == 4, "left half decrements: \(count.value)")
}

/// **A hidden title leaves the control alone in its row** (`labelsHidden`, as everywhere). Mutation: the title is kept.
@Test @MainActor func aHiddenTitleLeavesOnlyTheControl() throws {
    let w = try stepperWindow(regular(), count: Count(), hideLabel: true)
    let control = try stepperControl(w)
    let node = try w.element(label: "Count").frame
    #expect(control.x == node.origin.x.value && node.size.width.value == 94, "the row is the control alone: \(control), \(node)")
}

/// **A direction with no action draws its mark in the disabled colour, the other in the label's.** Mutation: both marks take
/// the label colour.
@Test @MainActor func aMissingDirectionIsDrawnDisabled() throws {
    let w = try harnessWindow(size: sz(400, 100), options: .init(interfaceTraits: regular())) {
        Stepper("Count", onIncrement: {}, onDecrement: nil)
    }
    let marks = w.allRects.filter { $0.bounds.size.width == 13 && $0.bounds.size.height == 2
        || $0.bounds.size.width == 2 && $0.bounds.size.height == 13 }
    let colours = Set(marks.map { "\($0.background.h) \($0.background.s) \($0.background.l) \($0.background.a)" })
    #expect(marks.count == 3 && colours.count == 2, "plus (two bars) in the label colour, minus in the disabled one: \(colours)")
}

// MARK: - Colour well

@MainActor private func wellWindow(_ traits: PlatformInterfaceTraits?, color: ColorBox) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    let binding = Binding(get: { color.value }, set: { color.value = $0 })
    return try harnessWindow(size: sz(400, 300), options: options) {
        VStack(alignment: .leading, spacing: 0) { ColorPicker("Fill", selection: binding) }
    }
}

@MainActor private final class ColorBox { var value = Color.red }

/// **The touch well is 36 points and round, 28 in compact width, with a swatch five points in** (`IOS-W1`; spec §3.10: 26 and
/// 18). Mutation: the size ignores the width class, or the swatch is the desktop's inset rectangle.
@Test @MainActor func theColourWellIs36RoundAnd28InCompactWidth() throws {
    for (traits, side, swatch) in [(regular(), Float(36), Float(26)), (compact(), Float(28), Float(18))] {
        let w = try wellWindow(traits, color: ColorBox())
        let ring = try #require(w.allImages.first, "the hue ring")
        #expect(ring.bounds.size.width == side && ring.bounds.size.height == side, "\(side): \(ring.bounds)")
        let dot = try #require(w.allRects.first { $0.bounds.size.width == swatch && $0.bounds.size.height == swatch },
                               "a \(swatch)-point swatch")
        #expect(dot.cornerRadii.topLeft == swatch / 2, "round: \(dot.cornerRadii)")
        #expect(dot.bounds.origin.x - ring.bounds.origin.x == 5, "inset five: \(dot.bounds) in \(ring.bounds)")
        #expect(w.allImages.count == 1, "the hue ring is one image quad")
    }
}

/// **It still opens the colour panel** (divergence 1183: MetalUI's own, not iOS's). Mutation: the touch well has no click.
@Test @MainActor func itStillOpensThePanel() throws {
    let w = try wellWindow(regular(), color: ColorBox())
    let ring = try #require(w.allImages.first, "the hue ring").bounds
    w.tap(at: pt(ring.origin.x + 18, ring.origin.y + 18))
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    #expect(w.window.lastOpenPopovers.count == 1, "the panel is open")
}

/// **A desktop well is the 48 by 24 rectangle it was.** Mutation: the touch look is written whatever the traits.
@Test @MainActor func aDesktopWellKeepsItsSize() throws {
    let w = try wellWindow(nil, color: ColorBox())
    #expect(w.allRects.contains { $0.bounds.size.width == 48 && $0.bounds.size.height == 24 }, "a 48 by 24 well")
    #expect(w.allImages.isEmpty, "no hue ring")
}

// MARK: - Cost twins

@MainActor private func costWindow(_ traits: PlatformInterfaceTraits?) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    let color = ColorBox(), count = Count()
    let colorBinding = Binding(get: { color.value }, set: { color.value = $0 })
    let countBinding = Binding(get: { count.value }, set: { count.value = $0 })
    let w = try harnessWindow(size: sz(400, 300), options: options) {
        VStack(alignment: .leading, spacing: 0) {
            HSplitView { Color.red; Color.green }.frame(height: 100)
            Stepper("Count", value: countBinding)
            ColorPicker("Fill", selection: colorBinding)
        }
    }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// **A desktop frame of a split view, a stepper and a colour well is what it was; the same frame on a touch window asks the same
/// element requests.** The desktop literals are the base's (2d9ab9c9), measured on a detached checkout of it with this frame: 23 element
/// requests and 2435 allocations (a capture of the touch test in the well's measure closure had made it 2436; the closure is
/// split so the desktop one captures nothing).
/// Mutation: read the traits without the touch test (the desktop allocates differently).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func theSmallControlsCostTheDesktopWhatItDid() throws {
    _ = try costWindow(nil)
    let desktop = try costWindow(nil)
    let touch = try costWindow(regular())
    #if canImport(Darwin)
    let seen = try #require(countAllocatedBytes { desktop.window.setNeedsRedraw(); desktop.tick() })
    #expect(seen.allocations <= 2435, "desktop allocations \(seen.allocations)")
    #endif
    #expect(desktop.lastFrameWork.elementRequests == 23, "desktop requests \(desktop.lastFrameWork.elementRequests)")
    #expect(touch.lastFrameWork.elementRequests == 23, "touch requests \(touch.lastFrameWork.elementRequests)")
}
