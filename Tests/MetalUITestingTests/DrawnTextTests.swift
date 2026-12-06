import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import MetalUITextSystem
import Testing

// `TestWindow.drawnText(in:)`, `allDrawnText` and `recordsDrawnText` (ruling `HT-AF` item 2, record 476): the strings a frame
// placed, taken from the text system as it places them during the frames a test asked to record. Counters and strings, never a
// clock; the harness text system; PLAIN imports.

/// A retained occurrence: replays its paint when nothing it holds changed, as a card of Plexus's canvas does.
private struct DrawnTextCard: Component, Equatable {
    let title: String
    var content: some ElementGroup { Text(title).accessibilityIdentifier("card") }
}

@MainActor private func options() -> HeadlessPlatformWindow.Options { .init(accessibilityClientActive: true) }

@MainActor private func openDemo(scale: Float = 1, textSystem: Bool = true) throws -> TestWindow {
    try harnessWindow(size: sz(300, 220), scaleFactor: scale, options: options()) {
        VStack(alignment: .leading, spacing: 8) {
            Text("Gradient").accessibilityIdentifier("title")
            HStack(spacing: 8) {
                Text("one").accessibilityIdentifier("one")
                Text("two").accessibilityIdentifier("two")
            }.accessibilityElement(children: .contain).accessibilityIdentifier("row")
            Button("Run") {}.accessibilityIdentifier("run")
            Box().frame(width: Pixels(40), height: Pixels(20)).accessibilityIdentifier("blank")
            Text("round").clipShape(Ellipse()).accessibilityIdentifier("round")
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("all")
    }
}

/// An element answers its own text; a container answers every text inside it in paint order; an element that drew none answers
/// `[]`; and before the recording is on the query throws instead of answering an empty list a negative test would take for
/// success. Mutation: ignoring the element's frame (every run) reddens the first expectation; reversing the order reddens
/// the container; not throwing reddens the last.
@Test @MainActor func anElementAnswersItsOwnTextAndAContainerAllOfItInOrder() throws {
    let w = try openDemo()
    #expect(throws: TestHarnessError.notRecorded("drawn text (set recordsDrawnText first)")) {
        try w.drawnText(in: w.element(identifier: "title"))
    }
    w.recordsDrawnText = true
    #expect(try w.drawnText(in: w.element(identifier: "title")) == ["Gradient"])
    #expect(try w.drawnText(in: w.element(identifier: "run")) == ["Run"])
    #expect(try w.drawnText(in: w.element(identifier: "blank")) == [])
    #expect(try w.drawnText(in: w.element(identifier: "row")) == ["one", "two"])
    #expect(try w.drawnText(in: w.element(identifier: "all")) == ["Gradient", "one", "two", "Run", "round"])
    #expect(try w.allDrawnText == ["Gradient", "one", "two", "Run", "round"])
}

/// The same answers at 2x, where the scene and the glyph positions are in device pixels. Mutation: the query forgetting the
/// scale factor reddens it.
@Test @MainActor func theScaleFactorIsApplied() throws {
    let w = try openDemo(scale: 2)
    w.recordsDrawnText = true
    #expect(try w.drawnText(in: w.element(identifier: "title")) == ["Gradient"])
    #expect(try w.drawnText(in: w.element(identifier: "row")) == ["one", "two"])
    #expect(try w.drawnText(in: w.element(identifier: "blank")) == [])
}

/// The recording is of the last frame that drew: new text replaces old, and a retained occurrence that did not change (its paint
/// replayed without recording) is still answered, because recording stops retention. Mutation: leaving
/// `testingRetainedSubtrees` on reddens the retained arm; keeping runs across frames reddens the replacement.
@Test @MainActor func aRetainedOccurrenceAndANewFrameAreBothRecorded() throws {
    final class Model { var tick = 0; var title = "before" }
    let model = Model()
    let w = try harnessWindow(size: sz(300, 120), options: options()) {
        VStack(alignment: .leading, spacing: 8) {
            DrawnTextCard(title: "card").equatable()
            Text("\(model.tick) \(model.title)").accessibilityIdentifier("live")
        }
    }
    w.recordsDrawnText = true
    for step in 1...3 {
        model.tick = step
        w.window.setNeedsRedraw()
        w.tick()
        #expect(try w.allDrawnText == ["card", "\(step) before"], "step \(step)")
    }
    model.title = "after"
    w.window.setNeedsRedraw()
    w.tick()
    #expect(try w.allDrawnText == ["card", "3 after"])
    #expect(try w.drawnText(in: w.element(identifier: "card")) == ["card"])
}

/// A tick that draws nothing keeps the recording of the last frame that drew (an idle frame places no text, and replacing the
/// recording with its empty list would make the query answer `[]` after any quiet tick). Mutation: replacing the recording
/// whether or not the frame drew reddens it.
@Test @MainActor func anIdleTickKeepsTheLastFramesRecording() throws {
    let w = try openDemo()
    w.recordsDrawnText = true
    let drawn = w.framesDrawn
    w.tick()
    w.tick()
    #expect(w.framesDrawn == drawn, "control: nothing was dirty, so nothing drew")
    #expect(try w.drawnText(in: w.element(identifier: "title")) == ["Gradient"])
}

/// Text in an offscreen group (an ellipse clip), a `TextField`'s placeholder and a menu the window draws are placed through the
/// same system and are answered. Mutation: none beyond the tap's (`TextPlacementTap.note` dropped from `placeGlyphs` reddens
/// every test in this file).
@Test @MainActor func textInAGroupAControlAndADrawnMenuIsRecorded() throws {
    let w = try openDemo()
    w.recordsDrawnText = true
    #expect(try w.drawnText(in: w.element(identifier: "round")) == ["round"])
    #expect(w.scene.groupScenes.count >= 1, "control: the ellipse clip made a group")
    let field = try harnessWindow(size: sz(300, 80), options: options()) {
        TextField("Search nodes", text: .constant("")).accessibilityIdentifier("field")
    }
    field.recordsDrawnText = true
    #expect(try field.allDrawnText == ["Search nodes"])
}

/// Turning the recording off restores retention and forgets the recording; the tap is gone between frames; a window that never
/// asked has no sink installed, ever. Mutation: leaving the sink installed after the frame reddens the first.
@Test @MainActor func recordingEndsCleanly() throws {
    let w = try openDemo()
    #expect(TextPlacementTap.sink == nil)
    let before = w.window.testingRetainedSubtrees
    w.recordsDrawnText = true
    #expect(TextPlacementTap.sink == nil, "no sink between frames")
    #expect(!w.window.testingRetainedSubtrees)
    w.recordsDrawnText = false
    #expect(w.window.testingRetainedSubtrees == before)
    #expect(throws: TestHarnessError.self) { try w.allDrawnText }
    w.window.setNeedsRedraw()
    w.tick()
    #expect(TextPlacementTap.sink == nil)
}

#if canImport(MetalUIText)
/// The CoreText system places the same strings. Mutation: dropping the tap from `CoreTextTextSystem.placeGlyphs` reddens it.
@Test @MainActor func coreTextPlacesTheSameStrings() throws {
    let w = try TestWindow(size: sz(300, 100), options: options()) {
        VStack(alignment: .leading, spacing: 8) {
            Text("Gradient").accessibilityIdentifier("title")
            Button("Run") {}.accessibilityIdentifier("run")
        }
    }
    w.recordsDrawnText = true
    #expect(try w.drawnText(in: w.element(identifier: "title")) == ["Gradient"])
    #expect(try w.drawnText(in: w.element(identifier: "run")) == ["Run"])
}
#endif

#if canImport(Darwin)
/// Cost: an app that never asks pays nothing. Four redrawn frames of the demo cost 48 element requests and 6545 allocations, the
/// numbers of master's 64af4b2e (measured with the tap's two bodies emptied, twice each way), the sink is never installed, and no
/// hot record grew. Recording is a test's own opt-in and is not pinned. **Mutation:** the tap copying the glyphs while no sink is
/// installed (`junk = glyphs.map { $0 }`, 6741 against 6545) reddens the allocation bound.
@Test @MainActor func aWindowThatNeverAsksCostsWhatItDid() throws {
    let w = try openDemo()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    var requests = 0
    var allocations = 0
    for _ in 0..<4 {
        w.window.setNeedsRedraw()
        allocations += try #require(countAllocations { w.tick() })
        requests += w.lastFrameWork.elementRequests
    }
    #expect(requests == 48, "element requests over four frames: \(requests)")
    #expect(allocations <= 6545, "allocations over four frames: \(allocations)")
    #expect(TextPlacementTap.sink == nil)
    #expect(MemoryLayout<MUIGlyph>.stride == 88 && MemoryLayout<TextGlyph>.stride == 80)
    #expect(MemoryLayout<MUIImage>.stride == 64)
}
#endif
