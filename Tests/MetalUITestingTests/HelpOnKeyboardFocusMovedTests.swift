import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUITesting
import MetalUITextSystem
import Observation
import Testing

// Record 530 (`MN-AY`) with record 534 (`RK-AW`): a help region now moves with its retained row, so the keyboard
// tooltip must be placed from the region as it stands when it shows, never from where the row was registered. The
// fixture is `HelpRetainedTests`' shape: a lazy transcript of `.equatable()` rows anchored at its end, the last row
// growing so the rows above it move. The scaled arm puts a render effect round the scroller: there a region's rect is
// in the effect's local space, not the window's.

@Observable @MainActor private final class KMModel { var step = 0 }

private struct KMIcon: Component {
    var content: some ElementGroup {
        #if canImport(Darwin)
        Image(systemName: "doc.on.doc")
        #else
        Text("copy")   // a symbol is a path off Apple, and a moved paint record refuses a path
        #endif
    }
}

#if canImport(Darwin)
@MainActor private let kmTextSystem: (@MainActor () -> any TextSystem)? = nil
#else
@MainActor private let kmTextSystem: (@MainActor () -> any TextSystem)? = { harnessTextSystem() }
#endif

private struct KMRow: Component, @MainActor Equatable {
    let index: Int
    var content: some ElementGroup {
        HStack(spacing: Pixels(4)) {
            Text("row \(index)")
            Button {} label: { KMIcon() }.buttonStyle(.plain).help("Copy code \(index)")
        }
        .frame(height: Pixels(30))
    }
}

private struct KMStreamRow: Component, @MainActor Equatable {
    let step: Int
    var content: some ElementGroup { Text("streaming \(step)").frame(height: Pixels(30 + Float(step) * 4)) }
}

private struct KMTranscript: Component {
    let model: KMModel
    var content: some ElementGroup {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<6, id: \.self) { index in KMRow(index: index).equatable() }
                KMStreamRow(step: model.step).equatable()
            }
        }
        .defaultScrollAnchor(.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct KMRoot: Component {
    let model: KMModel
    let optedIn: Bool
    let scaled: Bool
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            if scaled {
                VStack(spacing: Pixels(0)) { KMTranscript(model: model) }.scaleEffect(0.8)
            } else {
                KMTranscript(model: model)
            }
        }
        .helpOnKeyboardFocus(optedIn)
    }
}

@MainActor private struct KMSide {
    let window: TestWindow
    let model = KMModel()

    init(scaled: Bool, optedIn: Bool = true, step: Int = 12) throws {
        let model = self.model
        model.step = step
        window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(200)), textSystem: kmTextSystem) {
            VStack(spacing: Pixels(0)) { KMRoot(model: model, optedIn: optedIn, scaled: scaled) }
        }
        window.advanceFrames(2)
    }

    /// One streamed delta, one frame.
    @discardableResult func stream() -> Int {
        model.step += 1
        #if !canImport(Darwin)
        window.window.setNeedsRedraw()   // off Apple an observation's invalidation arrives a turn later
        #endif
        window.advanceFrames(1)
        return window.lastFrameWork.elementRequests + window.lastFrameWork.redoneElementRequests
    }

    /// Shift-Tab with nothing focused lands on the last row's button.
    func focusLastRow() { window.typeKey(.tab, modifierFlags: .shift) }
    func wheel() { window.scroll(at: Point(x: Pixels(300), y: Pixels(100)), byDeltaX: 0, deltaY: 12) }
    var tooltip: VisibleTooltip? {
        window.advance(by: TooltipPlacement.delay)
        return window.window.visibleTooltip
    }
}

private let verifyNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the counts are not its to read"

/// The focused row moves by retained translation during the wait: the tooltip shows where the row is, and no row is
/// redone for it. Mutation: the region's own rect taken as the anchor inside an effect too.
@Test(.enabled(if: !rsVerifying, verifyNote), arguments: [false, true]) @MainActor
func theTooltipFollowsARowThatMovedByReplay(scaled: Bool) throws {
    let side = try KMSide(scaled: scaled), twin = try KMSide(scaled: scaled, optedIn: false)
    for s in [side, twin] { for _ in 0..<6 { s.stream() } }
    let start = try KMSide(scaled: scaled, step: side.model.step)
    start.focusLastRow()
    let before = try #require(start.tooltip, "control: the unmoved row's tooltip")
    side.focusLastRow()
    twin.focusLastRow()
    for step in 0..<5 {
        let a = twin.stream(), b = side.stream()
        #expect(b == a, "step \(step): opted in asks \(b), not opted in \(a)")
        // Outside an effect the rows settle to a replayed frame; under one they are requested again, opted in or not.
        if step > 1 && !scaled { #expect(b <= 6, "set up: the rows replayed, \(b)") }
    }
    let fresh = try KMSide(scaled: scaled, step: side.model.step)
    fresh.focusLastRow()
    let expected = try #require(fresh.tooltip)
    #expect(expected.frame != before.frame, "control: the row moved")
    let shown = try #require(side.tooltip)
    #expect(shown.text == "Copy code 5")
    #expect(shown.frame == expected.frame)
    // Its window place, written out: the fresh window runs the same code, so it cannot catch a wrong mapping.
    #expect(abs(shown.frame.origin.y.value - (scaled ? 81.6 : 76)) < 0.1, "\(shown.frame)")
}

/// The same after a wheel step: the rows moved before Tab reached them.
@Test(arguments: [false, true]) @MainActor func theTooltipFollowsAScrolledRow(scaled: Bool) throws {
    func run(_ side: KMSide) {
        side.stream()
        side.wheel()
        side.wheel()
        side.focusLastRow()
    }
    let side = try KMSide(scaled: scaled), fresh = try KMSide(scaled: scaled)
    for _ in 0..<6 { side.stream() }
    fresh.model.step = side.model.step
    fresh.window.window.setNeedsRedraw()
    fresh.window.advanceFrames(2)
    run(side)
    run(fresh)
    let expected = try #require(fresh.tooltip)
    let shown = try #require(side.tooltip)
    #expect(shown.text == expected.text && shown.frame == expected.frame, "\(shown.frame) against \(expected.frame)")
}
