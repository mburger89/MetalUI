import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// `TestWindow.images(in:)` (ruling `HT-AF` item 3, record 476): the image quads a frame drew inside an element, by the rule
// `drawnTextColors(in:)` applies to a glyph. Read from the scene after the fact; PLAIN imports.

@MainActor private func openCards(scale: Float = 1) throws -> TestWindow {
    try harnessWindow(size: sz(300, 200), scaleFactor: scale, options: .init(accessibilityClientActive: true)) {
        VStack(alignment: .leading, spacing: 30) {
            Box().frame(width: Pixels(60), height: Pixels(40)).background(.accent)
                .shadow(radius: 8).accessibilityIdentifier("shadowed")
            Box().frame(width: Pixels(60), height: Pixels(40)).background(.accent).accessibilityIdentifier("flat")
        }
        .padding(20)
        .accessibilityElement(children: .contain).accessibilityIdentifier("all")
    }
}

/// A shadowed card has image quads inside its frame, a flat one has none, and the container sees what its children do; an
/// element's quads are a subset of the window's. Mutation: the query ignoring the frame (all images) reddens the flat card;
/// testing overlap rather than centre is the same rule for these frames and is pinned by the next test.
@Test @MainActor func anElementAnswersTheQuadsDrawnInsideIt() throws {
    let w = try openCards()
    let shadowed = try w.images(in: w.element(identifier: "shadowed"))
    #expect(!shadowed.isEmpty, "control: a shadow is an image")
    #expect(try w.images(in: w.element(identifier: "flat")).isEmpty)
    #expect(try w.images(in: w.element(identifier: "all")).count == w.allImages.count)
    #expect(shadowed.count <= w.allImages.count)
}

/// A quad is attributed by its centre, not by overlap: a shadow reaches past its card's frame but its centre is inside it, so
/// the neighbour whose frame the blur touches does not see it. Mutation: overlap in place of centre reddens it.
@Test @MainActor func aQuadBelongsToTheElementHoldingItsCentre() throws {
    let w = try openCards()
    let shadowed = try w.element(identifier: "shadowed"), flat = try w.element(identifier: "flat")
    let quad = try #require(w.images(in: shadowed).first)
    #expect(Float(quad.bounds.size.height) > Float(shadowed.frame.size.height.value), "the blur reaches past its card")
    let neighbour = w.images(in: flat)
    #expect(neighbour.allSatisfy { $0.bounds.origin.y != quad.bounds.origin.y || $0.bounds.origin.x != quad.bounds.origin.x })
}

/// The same at 2x, where the scene is in device pixels. Mutation: forgetting the scale factor reddens it.
@Test @MainActor func theScaleFactorIsAppliedToTheFrame() throws {
    for scale: Float in [1, 2] {
        let w = try openCards(scale: scale)
        #expect(try !w.images(in: w.element(identifier: "shadowed")).isEmpty, "x\(scale)")
        #expect(try w.images(in: w.element(identifier: "flat")).isEmpty, "x\(scale)")
    }
}

#if canImport(Darwin)
/// Asking costs the frame nothing: two identical windows, one asked every frame, do the same work over four steady frames and
/// the quad record is unchanged. **Mutation:** the query storing anything in the window (a count in `lastFrameWork`'s recorder)
/// is not expressible without a field; dropping the test's `images(in:)` call from the asked window must not move its sum, so the
/// pin is that the sums are equal and the record's stride is `MUIImage`'s.
@Test @MainActor func askingForImagesCostsTheFrameNothing() throws {
    let asked = try openCards(), quiet = try openCards()
    for w in [asked, quiet] { w.window.testingTimelineClockOffset = 0 }
    func step(_ w: TestWindow) { w.window.setNeedsRedraw(); w.tick() }
    for _ in 0..<6 { step(asked); step(quiet) }
    var askedWork = FrameWork(), quietWork = FrameWork()
    for _ in 0..<4 {
        step(asked)
        _ = try asked.images(in: asked.element(identifier: "shadowed"))
        askedWork += asked.lastFrameWork
        step(quiet)
        quietWork += quiet.lastFrameWork
    }
    #expect(askedWork == quietWork && askedWork.builds >= 4)
    #expect(asked.allImages.count == quiet.allImages.count)
}
#endif
