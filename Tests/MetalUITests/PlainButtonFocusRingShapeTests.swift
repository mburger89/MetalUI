import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIShaderTypes
import MetalUITestSupport
@testable import MetalUI

// A focused button's ring follows its label root's content shape (ruling `IX-AK`, record 531; probe
// `docs/probes/swiftui-focus-ring-shape.swift`). The ring is read from the drawn scene: the 2-point bordered quad.

private func px(_ v: Float) -> Pixels { Pixels(v) }
private func tab() -> InputEvent {
    .keyDown(KeyEvent(charactersIgnoringModifiers: "\t", characters: "\t", modifiers: [], timestamp: 0))
}

@MainActor
private func focusedWindow<Root: Element>(tabs: Int = 1, _ content: @escaping @MainActor () -> Root) throws
    -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (window, platform) = try makeFakeWindow(device: device, size: 300, content: content)
    window.drawFrameIfNeeded()
    for _ in 0..<tabs {
        platform.simulateInput(tab())
        window.drawFrameIfNeeded()
    }
    return (window, platform)
}

/// The focus ring: the one bordered quad two points wide.
@MainActor
private func rings(_ window: Window) -> [MUIRect] {
    window.lastScene.rects.filter { $0.borderWidths.top == 2 && $0.borderColor.a > 0 }
}

/// The single ring's top-left radius and size.
@MainActor
private func ring<Root: Element>(sourceLocation: SourceLocation = #_sourceLocation,
                                 _ content: @escaping @MainActor () -> Root) throws -> MUIRect {
    let (window, _) = try focusedWindow(content)
    let found = rings(window)
    try #require(found.count == 1, "rings: \(found.map { $0.bounds })", sourceLocation: sourceLocation)
    withExtendedLifetime(window) {}
    return found[0]
}

@MainActor private func rounded(_ r: Float) -> RoundedRectangle { RoundedRectangle(cornerRadius: px(r)) }

@MainActor
private func chain() -> ModifiedElement<Text> {
    Text("A").padding(px(6)).background(Color.accentColor).cornerRadius(px(7))
}

@MainActor
private func plain<Label: ElementGroup>(@ElementBuilder _ label: @escaping () -> Label) -> some Element {
    Button(action: {}, label: label).buttonStyle(.plain)
}

/// Bismuth's repro: a rounded background alone leaves the ring square, as SwiftUI's does; the content shape rounds it.
@Test @MainActor func thePlainButtonRingFollowsTheLabelsContentShape() throws {
    let square = try ring { plain { chain() } }
    #expect(square.cornerRadii.topLeft == 0, "a background's radius is not the ring's")
    let shaped = try ring { plain { chain().contentShape(rounded(7)) } }
    #expect(shaped.cornerRadii.topLeft == 7 && shaped.cornerRadii.bottomRight == 7)
    #expect(shaped.bounds.size.width == square.bounds.size.width && shaped.bounds.size.height == square.bounds.size.height)
}

/// The kinds: `.focusEffect` (probe arm `A5`) shapes the ring and beats an interaction shape; `.interaction` shapes it
/// too, as the unnamed form does (arm `A6b`); no kind shapes nothing.
@Test @MainActor func theFocusEffectAndTheInteractionKindsShapeTheRing() throws {
    #expect(try ring { plain { chain().contentShape(.focusEffect, rounded(4)) } }.cornerRadii.topLeft == 4)
    #expect(try ring { plain { chain().contentShape(rounded(7)).contentShape(.focusEffect, rounded(4)) } }.cornerRadii.topLeft == 4)
    #expect(try ring { plain { chain().contentShape(.focusEffect, rounded(4)).contentShape(rounded(7)) } }.cornerRadii.topLeft == 4)
    #expect(try ring { plain { chain().contentShape(.interaction, rounded(7)) } }.cornerRadii.topLeft == 7)
    #expect(try ring { plain { chain().contentShape([], rounded(7)) } }.cornerRadii.topLeft == 0)
    #expect(try ring { plain { chain().contentShape([.interaction, .focusEffect], rounded(5)) } }.cornerRadii.topLeft == 5)
    #expect(try ring { plain { chain().contentShape(.focusEffect, rounded(4)).contentShape(.interaction, rounded(7)) } }
        .cornerRadii.topLeft == 4)
}

@Test @MainActor func aCapsuleAndACircleShapeTheRing() throws {
    let box = try ring { plain { Box().frame(width: px(80), height: px(30)) } }
    let capsule = try ring { plain { Box().frame(width: px(80), height: px(30)).contentShape(Capsule()) } }
    #expect(capsule.cornerRadii.topLeft == box.bounds.size.height / 2)
    #expect(capsule.bounds.size.width == box.bounds.size.width)
    let circle = try ring { plain { Box().frame(width: px(80), height: px(30)).contentShape(Circle()) } }
    #expect(circle.bounds.size.width == box.bounds.size.height && circle.bounds.size.height == box.bounds.size.height)
    #expect(circle.bounds.origin.x == box.bounds.origin.x + (box.bounds.size.width - box.bounds.size.height) / 2)
    #expect(circle.cornerRadii.topLeft == box.bounds.size.height / 2)
}

private struct Pill: ButtonStyle {
    var inset: Float
    func makeBody(configuration: Configuration) -> some ElementGroup {
        configuration.label.padding(px(6)).background(Color.red).contentShape(rounded(9)).padding(px(inset))
    }
}

/// A custom style's body root shapes the ring; padding outside the shape leaves it square (divergence 271).
@Test @MainActor func aCustomStylesRootShapeIsTheRings() throws {
    #expect(try ring { Button("A") {}.buttonStyle(Pill(inset: 0)) }.cornerRadii.topLeft == 9)
    #expect(try ring { Button("A") {}.buttonStyle(Pill(inset: 12)) }.cornerRadii.topLeft == 0)
}

/// Divergence 271: only a shape on the element that fills the button counts.
@Test @MainActor func aShapeThatDoesNotFillTheLabelLeavesTheRingSquare() throws {
    #expect(try ring { plain { chain().contentShape(rounded(7)).padding(px(12)) } }.cornerRadii.topLeft == 0)
    #expect(try ring { plain { Text("A").contentShape(rounded(7)); Text("Bbbbbb") } }.cornerRadii.topLeft == 0)
    // A shape written on the button itself is the button's hit shape, not its label's (probe).
    #expect(try ring {
        Button(action: {}, label: { chain() }).contentShape(.focusEffect, rounded(7)).buttonStyle(.plain)
    }.cornerRadii.topLeft == 0)
}

/// Of two shaped elements that both fill the button, the outer one is the label's root.
@Test @MainActor func theOutermostShapeThatFillsTheLabelWins() throws {
    #expect(try ring {
        plain { Box { Box().frame(width: px(80), height: px(30)).contentShape(rounded(3)) }.contentShape(rounded(9)) }
    }.cornerRadii.topLeft == 9)
}

/// The shape is the focus ring's alone: an unfocused button's own border keeps its corners.
@Test @MainActor func anUnfocusedButtonsBorderDoesNotTakeTheShape() throws {
    let (window, _) = try focusedWindow(tabs: 0) {
        Button(action: {}, label: { chain().contentShape(rounded(7)) }).buttonStyle(.plain)
            .border(Color.red, width: px(2))
    }
    #expect(rings(window).map { $0.cornerRadii.topLeft } == [0])
}

/// A proposal tap or gesture wrapper that fills the button names the shape too, by either spelling.
@Test @MainActor func aProposalTapOrGestureWrapperShapesTheRing() throws {
    #expect(try ring { plain { ProposalText("A").padding(px(6)).onTap {}.contentShape(rounded(5)) } }.cornerRadii.topLeft == 5)
    #expect(try ring {
        plain { ProposalText("A").padding(px(6)).onTap {}.contentShape(.focusEffect, rounded(3)) }
    }.cornerRadii.topLeft == 3)
    #expect(try ring {
        plain { ProposalText("A").padding(px(6)).onTapGesture {}.contentShape(.focusEffect, rounded(4)) }
    }.cornerRadii.topLeft == 4)
}

private struct ShapedLabel: Component {
    var content: some ElementGroup { chain().contentShape(rounded(7)) }
}

private struct EqualLabel: Component, Equatable {
    var content: some ElementGroup { chain().contentShape(rounded(7)) }
}

@Test @MainActor func aComponentLabelsRootShapeIsTheRings() throws {
    #expect(try ring { plain { ShapedLabel() } }.cornerRadii.topLeft == 7)
}

/// The label's subtree is replayed under the focused button: the replay offers the shape again.
@Test @MainActor func aReplayedEquatableLabelKeepsTheRingsShape() throws {
    let (window, _) = try focusedWindow { plain { EqualLabel().equatable() } }
    var work = BuildWork(measureCalls: 0, cacheHits: 0, cacheMisses: 0, rasterizedPixels: 0, blurredPixels: 0)
    window.testingOnFrameAdopted { work = $0 }
    for _ in 0..<3 {
        window.setNeedsRedraw()
        window.drawFrameIfNeeded()
    }
    try #require(work.retained.prepaintHits > 0, "the label must be replayed: \(work.retained)")
    #expect(rings(window).map { $0.cornerRadii.topLeft } == [7])
}

/// Focus moving on takes the shape with it: the next button's ring is its own, and the first has none.
@Test @MainActor func theShapeGoesWithTheFocus() throws {
    let (window, platform) = try focusedWindow {
        VStack(spacing: 10) {
            Button(action: {}, label: { chain().contentShape(rounded(7)) }).buttonStyle(.plain)
            Button(action: {}, label: { chain() }).buttonStyle(.plain)
        }
    }
    let first = rings(window)
    #expect(first.map { $0.cornerRadii.topLeft } == [7])
    platform.simulateInput(tab())
    window.drawFrameIfNeeded()
    let second = rings(window)
    #expect(second.map { $0.cornerRadii.topLeft } == [0])
    #expect(second.first?.bounds.origin.y != first.first?.bounds.origin.y)
}

@Test @MainActor func aRightToLeftRingSitsOnItsMirroredButton() throws {
    func row(_ direction: LayoutDirection) throws -> MUIRect {
        try ring {
            HStack(spacing: 40) {
                Button(action: {}, label: { chain().contentShape(rounded(7)) }).buttonStyle(.plain)
                Box().frame(width: px(100), height: px(10))
            }.environment(\.layoutDirection, direction)
        }
    }
    let leading = try row(.leftToRight), trailing = try row(.rightToLeft)
    #expect(trailing.cornerRadii.topLeft == 7)
    #expect(trailing.bounds.origin.x > leading.bounds.origin.x)
    #expect(trailing.bounds.size.width == leading.bounds.size.width)
}

/// The proposal vocabulary's chain spells the same shape.
@Test @MainActor func aProposalChainSpellsTheRingsShape() throws {
    #expect(try ring { plain { ProposalText("A").padding(px(6)).background(Color.red).cornerRadius(px(7)) } }
        .cornerRadii.topLeft == 0)
    #expect(try ring {
        plain { ProposalText("A").padding(px(6)).background(Color.red).cornerRadius(px(7)).contentShape(rounded(7)) }
    }.cornerRadii.topLeft == 7)
    #expect(try ring {
        plain { ProposalText("A").padding(px(6)).contentShape(.focusEffect, rounded(3)).contentShape(.interaction, rounded(7)) }
    }.cornerRadii.topLeft == 3)
}

/// A path shape is stroked as a path, not as a rectangle's border.
private struct Diamond: Shape, Hashable {
    func geometry(in rect: Bounds<Pixels>) -> ShapeGeometry {
        var path = Path()
        let x = rect.origin.x.value, y = rect.origin.y.value
        let w = rect.size.width.value, h = rect.size.height.value
        path.move(to: Point(x: px(x + w / 2), y: px(y)))
        path.addLine(to: Point(x: px(x + w), y: px(y + h / 2)))
        path.addLine(to: Point(x: px(x + w / 2), y: px(y + h)))
        path.addLine(to: Point(x: px(x), y: px(y + h / 2)))
        path.closeSubpath()
        return .path(path)
    }
}

@Test @MainActor func aPathShapeStrokesTheRing() throws {
    let (plainWindow, _) = try focusedWindow { plain { Box().frame(width: px(80), height: px(30)) } }
    #expect(rings(plainWindow).count == 1)
    let before = plainWindow.lastScene.images.count
    let (window, _) = try focusedWindow { plain { Box().frame(width: px(80), height: px(30)).contentShape(Diamond()) } }
    #expect(rings(window).isEmpty)
    #expect(window.lastScene.images.count == before + 1)
}

/// `.focusEffect` leaves the hit region the rectangle; the unnamed and `.interaction` kinds shape it.
@Test @MainActor func aFocusEffectShapeLeavesTheHitRegionAlone() throws {
    final class Log { var count = 0 }
    let device = try #require(MTLCreateSystemDefaultDevice())
    func cornerClicks(_ kinds: ContentShapeKinds) throws -> Int {
        let log = Log()
        let (window, platform) = try makeFakeWindow(device: device, size: 300) {
            Box().frame(width: px(200), height: px(200)).contentShape(kinds, Circle()).onClick { log.count += 1 }
        }
        window.drawFrameIfNeeded()
        let corner = Point(x: px(62), y: px(62))
        platform.simulateInput(.mouseDown(MouseEvent(position: corner)))
        platform.simulateInput(.mouseUp(MouseEvent(position: corner)))
        withExtendedLifetime(window) {}
        return log.count
    }
    #expect(try cornerClicks(.focusEffect) == 1)
    #expect(try cornerClicks(.interaction) == 0)
}

// MARK: - Cost

private struct Cost: Equatable { var requests = -1; var allocations = Int.max }

/// One idle redraw of a window holding eight buttons, the least of three fresh windows.
@MainActor
private func idleCost<Label: ElementGroup>(focused: Bool, _ label: @escaping @MainActor () -> Label) throws -> Cost {
    var cost = Cost()
    for _ in 0..<3 {
        let (window, _) = try focusedWindow(tabs: focused ? 1 : 0) {
            VStack(spacing: 4) {
                ForEach(0..<8, id: \.self) { _ in Button(action: {}, label: label).buttonStyle(.plain) }
            }
        }
        var requests = -1
        window.testingOnFrameAdopted { requests = $0.elementRequests }
        func idle() {
            window.setNeedsRedraw()
            window.drawFrameIfNeeded()
        }
        for _ in 0..<4 { idle() }
        cost.allocations = min(cost.allocations, countAllocations(idle) ?? 0)
        cost.requests = requests
        withExtendedLifetime(window) {}
    }
    return cost
}

/// A label with no shape asks what it asked on master (32 requests). A shape that rounds the ring costs, unfocused,
/// exactly what the same shape declared for no kind costs (that control shapes no ring); the one focused ring
/// drawn in a shape costs 8 allocations over the control's square one.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1")) @MainActor
func aButtonWithNoContentShapeCostsWhatItDid() throws {
    let unfocused = try idleCost(focused: false) { chain() }
    let focused = try idleCost(focused: true) { chain() }
    let control = try idleCost(focused: false) { chain().contentShape([], rounded(7)) }
    let focusedControl = try idleCost(focused: true) { chain().contentShape([], rounded(7)) }
    let shaped = try idleCost(focused: false) { chain().contentShape(rounded(7)) }
    let shapedFocused = try idleCost(focused: true) { chain().contentShape(rounded(7)) }
    print("IX-AK cost: none \(unfocused) \(focused) no kind \(control) \(focusedControl) shaped \(shaped) \(shapedFocused)")
    for cost in [unfocused, focused, control, focusedControl, shaped, shapedFocused] { #expect(cost.requests == 32) }
    #expect(unfocused.allocations <= control.allocations && focused.allocations <= focusedControl.allocations)
    #expect(shaped.allocations <= control.allocations)
    #expect(shapedFocused.allocations <= focusedControl.allocations + 8)
}
