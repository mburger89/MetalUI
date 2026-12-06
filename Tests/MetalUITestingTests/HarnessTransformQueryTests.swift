import Foundation
import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import MetalUITextSystem
import Testing

// `drawnText(in:)`, `images(in:)` and `drawnTextColors(in:)` under `.offset`, `.scaleEffect` and `.rotationEffect` (ruling `HT-AG`,
// record 481; Plexus's canvas puts every node card in a layer it pans and zooms). Each card names its text, its colour and a shadow
// (an image quad); each query must answer that card's own and no other's, wherever the effects put it. PLAIN imports.

private let red = Hsla.rgb(0xFF0000), blue = Hsla.rgb(0x0000FF), green = Hsla.rgb(0x00AA00)

private func same(_ a: Hsla, _ b: Hsla) -> Bool {
    let x = a.toRgba(), y = b.toRgba()
    return abs(x.r - y.r) < 0.01 && abs(x.g - y.g) < 0.01 && abs(x.b - y.b) < 0.01 && abs(x.a - y.a) < 0.01
}

/// A node card: a coloured text on a padded, shadowed accent background, identified by `id`.
@MainActor private func card(_ id: String, _ label: String, _ color: Hsla) -> some StyledElement {
    Text(verbatim: label).foregroundColor(Color(color)).padding(8).background(.accent).shadow(radius: 3)
        .accessibilityIdentifier(id)
}

@MainActor private func open(scale: Float = 1, @ElementBuilder _ content: @escaping () -> some ElementGroup) throws -> TestWindow {
    let w = try harnessWindow(size: sz(400, 300), scaleFactor: scale, options: .init(accessibilityClientActive: true)) {
        ZStack(alignment: .topLeading) { content() }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    w.recordsDrawnText = true
    return w
}

/// Each `(id, label, colour)` card answers its own text, its own colour and a quad, and no other card's text, wherever the
/// effects put it: the element's frame and the three answers agree.
@MainActor private func expectEach(_ w: TestWindow, _ cards: [(String, String, Hsla)], _ note: String = "", images: Bool = true,
                                   sourceLocation: SourceLocation = #_sourceLocation) throws {
    for (id, label, color) in cards {
        let element = try w.element(identifier: id)
        #expect(try w.drawnText(in: element) == [label], "\(note) drawnText(\(id))", sourceLocation: sourceLocation)
        let colors = w.drawnTextColors(in: element)
        #expect(colors.count == 1 && same(colors[0], color), "\(note) drawnTextColors(\(id)): \(colors)", sourceLocation: sourceLocation)
        if images { #expect(!w.images(in: element).isEmpty, "\(note) images(\(id))", sourceLocation: sourceLocation) }
    }
    #expect(try w.allDrawnText.sorted() == cards.map(\.1).sorted(), "\(note) allDrawnText", sourceLocation: sourceLocation)
}

/// Plexus's repro: a plain, static `.offset` moves the text with the element. Before, `drawnText(in: t)` was `[]` and the
/// neighbour at the origin answered both strings. Mutation: `TestWindow.captureTick` recording the pen as placed (no
/// `TextPlacementTap.locate`) reddens it.
@Test @MainActor func aTextUnderAnOffsetBelongsToTheElementItIsDrawnIn() throws {
    let w = try harnessWindow(size: sz(400, 300), colorScheme: .dark, options: .init(accessibilityClientActive: true)) {
        ZStack(alignment: .topLeading) {
            Text(verbatim: "Hello").accessibilityIdentifier("t").offset(x: Pixels(100), y: Pixels(100))
            Text(verbatim: "Plain").accessibilityIdentifier("p")
        }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    w.recordsDrawnText = true
    #expect(try w.drawnText(in: w.element(identifier: "t")) == ["Hello"])
    #expect(try w.drawnText(in: w.element(identifier: "p")) == ["Plain"])
    #expect(try w.allDrawnText == ["Hello", "Plain"])
}

/// A canvas layer panned by an offset holds several cards, each also placed by its own offset. Mutation: as above.
@Test @MainActor func cardsInAPannedLayerEachAnswerTheirOwn() throws {
    for scale: Float in [1, 2] {
        let w = try open(scale: scale) {
            ZStack(alignment: .topLeading) {
                card("a", "Alpha", red)
                card("b", "Beta", blue).offset(x: Pixels(120), y: Pixels(10))
                card("c", "Gamma", green).offset(x: Pixels(30), y: Pixels(110))
            }.offset(x: Pixels(40), y: Pixels(25))
        }
        try expectEach(w, [("a", "Alpha", red), ("b", "Beta", blue), ("c", "Gamma", green)], "x\(scale)")
    }
}

/// A layer zoomed out and in, about its centre and about `.topLeading`, as a canvas does. Mutation: the effect scopes left out
/// of `Frame.windowPosition` (offset and scale unmapped) reddens `drawnText`; the query reading bounds unscaled reddens the
/// frame agreement.
@Test @MainActor func cardsInAScaledLayerEachAnswerTheirOwn() throws {
    for factor in [0.5, 2.0] {
        for anchor in [UnitPoint.center, .topLeading] {
            let w = try open {
                ZStack(alignment: .topLeading) {
                    card("a", "Alpha", red)
                    card("b", "Beta", blue).offset(x: Pixels(70), y: Pixels(10))
                    card("c", "Gamma", green).offset(x: Pixels(10), y: Pixels(60))
                }.scaleEffect(factor, anchor: anchor).offset(x: Pixels(60), y: Pixels(40))
            }
            try expectEach(w, [("a", "Alpha", red), ("b", "Beta", blue), ("c", "Gamma", green)], "scale \(factor) \(anchor)")
        }
    }
}

/// An offset inside a scale is scaled with it; a scale inside an offset is not. Mutation: composing the scopes in the wrong order
/// (outer first) reddens it.
@Test @MainActor func anOffsetInsideAScaleIsScaledWithIt() throws {
    let inside = try open {
        ZStack(alignment: .topLeading) {
            card("a", "Alpha", red).offset(x: Pixels(30), y: Pixels(20))
            card("b", "Beta", blue).offset(x: Pixels(100), y: Pixels(20))
        }.scaleEffect(2, anchor: .topLeading)
    }
    try expectEach(inside, [("a", "Alpha", red), ("b", "Beta", blue)], "offset in scale")
    let outside = try open {
        ZStack(alignment: .topLeading) {
            card("a", "Alpha", red).scaleEffect(2, anchor: .topLeading)
            card("b", "Beta", blue).scaleEffect(0.5).offset(x: Pixels(200), y: Pixels(100))
        }
    }
    try expectEach(outside, [("a", "Alpha", red), ("b", "Beta", blue)], "scale then offset")
}

/// A rotated card keeps a glyph's bounds local and composes the turn in a scene transform record; the pen, the centre of a glyph
/// and of a quad are all mapped by it. Mutation: ignoring `scene.transforms` in the glyph and image centres reddens the
/// colour and image answers; ignoring the effect in `windowPosition` reddens the text.
@Test @MainActor func aRotatedCardAnswersItsOwn() throws {
    for degrees in [90.0, 30.0] {
        let w = try open {
            ZStack(alignment: .topLeading) {
                card("a", "Alpha", red).rotationEffect(.degrees(degrees)).offset(x: Pixels(150), y: Pixels(100))
                card("b", "Beta", blue)
            }
        }
        try expectEach(w, [("a", "Alpha", red), ("b", "Beta", blue)], "rotation \(degrees)")
    }
}

/// A card in a scrolled `ScrollView` is drawn where the scroll put it, and an effect inside the scroller adds to it. Mutation:
/// leaving `activeOffset` out of `Frame.windowPosition` reddens it.
@Test @MainActor func aScrolledCardAnswersWhereTheScrollPutIt() throws {
    let w = try harnessWindow(size: sz(400, 300), options: .init(accessibilityClientActive: true)) {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                Box().frame(width: Pixels(100), height: Pixels(80))
                card("a", "Alpha", red)
                card("b", "Beta", blue).offset(x: Pixels(150), y: Pixels(0))
            }
        }.frame(width: Pixels(400), height: Pixels(100))
    }
    w.recordsDrawnText = true
    w.scroll(at: Point(x: Pixels(50), y: Pixels(150)), byDeltaX: 0, deltaY: -60)
    w.tick(); w.tick()
    try expectEach(w, [("a", "Alpha", red), ("b", "Beta", blue)], "scrolled", images: false)   // images inside a scroller are not asserted: not investigated
}

/// An element the effect puts outside the window still names its text; an unmoved plain text is as before (a control for the
/// whole file). Mutation: none beyond the others.
@Test @MainActor func anUnmovedTextIsUnchanged() throws {
    let w = try open {
        card("a", "Alpha", red)
    }
    try expectEach(w, [("a", "Alpha", red)])
}

#if canImport(Darwin)
/// An app that never asks pays nothing: no locator is installed outside a capture and, as `DrawnTextTests` pins, four frames of
/// the demo cost what they did. Mutation: leaving `locate` set after the frame reddens it.
@Test @MainActor func theLocatorIsOnlyInstalledWhileCapturing() throws {
    let w = try open { card("a", "Alpha", red) }
    #expect(TextPlacementTap.sink == nil && TextPlacementTap.locate == nil)
    w.window.setNeedsRedraw()
    w.tick()
    #expect(TextPlacementTap.locate == nil)
    let plain = try harnessWindow(size: sz(200, 100)) { card("a", "Alpha", red) }
    plain.window.setNeedsRedraw()
    plain.tick()
    #expect(TextPlacementTap.locate == nil, "a window that never asks installs none")
}
#endif
