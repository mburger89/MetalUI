import Testing
import Metal
import MetalUICore
import MetalUIRender
import MetalUIScene
@testable import MetalUI

// A popover panel's shape (`MN-AZ`, record 532): `presentationCornerRadius(_:)` and `popoverContentPadding(_:)`,
// written inside the popover's content. SwiftUI's side is `docs/probes/swiftui-popover-chrome.swift`: it adds no
// padding, has no padding modifier and ignores `presentationCornerRadius` on a popover.
//
// The window is 400 x 400, the anchor 40 x 20 at (180, 190), the content 100 x 50: by default a 124 x 74 panel
// at (138, 108); at Bismuth's padding 6 a 112 x 62 one at (144, 120).

private func px(_ v: Float) -> Pixels { Pixels(v) }

@MainActor private final class ShapeLog { var shown = true }

@MainActor private func shownBinding(_ log: ShapeLog) -> Binding<Bool> {
    Binding(get: { log.shown }, set: { log.shown = $0 })
}

@MainActor private func content100x50() -> ModifiedElement<Box<EmptyGroup>> {
    Box().frame(width: px(100), height: px(50))
}

@MainActor private func at<A: Element>(_ anchor: A) -> some Element {
    Column {
        Box().frame(width: px(1), height: px(190))
        Row {
            Box().frame(width: px(180), height: px(1))
            anchor
            Box().frame(width: px(180), height: px(1))
        }
        Box().frame(width: px(1), height: px(190))
    }
}

@MainActor private func declarer<P: ElementGroup>(_ log: ShapeLog,
                                                  @ElementBuilder _ content: @escaping @MainActor () -> P) -> some Element {
    at(Box().frame(width: px(40), height: px(20)).popover(isPresented: shownBinding(log)) { content() })
}

@MainActor private func drawUntilClean(_ window: Window) {
    for _ in 0..<6 where window.needsRedraw { window.drawFrameIfNeeded() }
}

@MainActor private func shapeWindow<Root: Element>(_ content: @escaping @MainActor () -> Root) throws
    -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let (window, platform) = try makeFakeWindow(device: device, size: 400, content: content)
    window.drawFrameIfNeeded()
    drawUntilClean(window)
    return (window, platform)
}

private func xywh(_ b: MUIBounds) -> [Float] { [b.origin.x, b.origin.y, b.size.width, b.size.height] }
private func corners(_ c: MUICorners) -> [Float] { [c.topLeft, c.topRight, c.bottomRight, c.bottomLeft] }
private func all(_ r: Float) -> [Float] { [r, r, r, r] }

/// The rects of the popover's layer (the highest), in draw order.
@MainActor private func popoverRects(_ window: Window) throws -> [MUIRect] {
    let scene = window.lastScene
    let layer = try #require(scene.highestLayer)
    try #require(layer > 0, "a presentation is on a higher layer")
    return scene.rects.indices.filter { scene.layer(of: .rect, at: $0) == layer }.map { scene.rects[$0] }
}

/// The panel: the popover layer's bordered rect.
@MainActor private func panel(_ window: Window) throws -> MUIRect {
    try #require(try popoverRects(window).first { $0.borderWidths.top == 1 }, "the panel rect")
}

@MainActor private func popoverImages(_ window: Window) throws -> [MUIImage] {
    let scene = window.lastScene
    let layer = try #require(scene.highestLayer)
    return scene.images.indices.filter { scene.layer(of: .image, at: $0) == layer }.map { scene.images[$0] }
}

/// Every popover-layer rect as bounds and radii, for "nothing changed" comparisons.
@MainActor private func shapes(_ window: Window) throws -> [[Float]] {
    try popoverRects(window).map { xywh($0.bounds) + corners($0.cornerRadii) }
}

private let bismuthPanel: [Float] = [144, 120, 112, 62]
private let defaultPanel: [Float] = [138, 108, 124, 74]

/// Bismuth's padding 6 and radius 14. Mutations: ignore either report.
@MainActor
@Test func aPopoverTakesBismuthsPaddingAndCornerRadius() throws {
    let log = ShapeLog()
    let (window, _) = try shapeWindow {
        declarer(log) { content100x50().popoverContentPadding(6).presentationCornerRadius(14) }
    }
    let rect = try panel(window)
    #expect(xywh(rect.bounds) == bismuthPanel, "\(xywh(rect.bounds))")
    #expect(corners(rect.cornerRadii) == all(14), "\(corners(rect.cornerRadii))")
    #expect(window.lastOpenPopovers.last?.bounds.size.width == px(112), "the hit and dismiss bounds follow")
    withExtendedLifetime(window) {}
}

/// The first frame that shows the popover is already laid out at its padding: no frame at 12. Mutation: apply the
/// report one frame late.
@MainActor
@Test func theOpeningFrameAlreadyHasThePopoversPadding() throws {
    let log = ShapeLog()
    log.shown = false
    let (window, _) = try shapeWindow { declarer(log) { content100x50().popoverContentPadding(14) } }
    #expect(window.lastOpenPopovers.isEmpty)
    log.shown = true
    window.setNeedsRedraw()
    var widths: [Float] = []
    for _ in 0..<6 where window.needsRedraw {
        window.drawFrameIfNeeded()
        if let open = window.lastOpenPopovers.last { widths.append(open.bounds.size.width.value) }
    }
    #expect(!widths.isEmpty && widths.allSatisfy { $0 == 128 }, "every frame with the popover: \(widths)")
    withExtendedLifetime(window) {}
}

/// The radius reaches the fill, the border, the shadow and the clip of a background's content. Mutation: any one of
/// them keeps the constant 10.
@MainActor
@Test func thePresentationCornerRadiusIsDrawnOnTheWholePanel() throws {
    func shadow<P: ElementGroup>(_ content: @escaping @MainActor () -> P) throws -> [UInt8] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow { declarer(log, content) }
        let images = try popoverImages(window)
        try #require(images.count == 1, "the shadow")
        return window.lastScene.textures[Int(images[0].texture)].pixels
    }
    let standard = try shadow { content100x50() }
    #expect(try shadow { content100x50().presentationCornerRadius(10) } == standard)
    #expect(try shadow { content100x50().presentationCornerRadius(30) } != standard, "the shadow's corners")

    let log = ShapeLog()
    let (window, _) = try shapeWindow {
        declarer(log) { content100x50().presentationBackground { Color.red }.presentationCornerRadius(14) }
    }
    let rect = try panel(window)
    #expect(corners(rect.cornerRadii) == all(14))
    let background = try #require(try popoverRects(window).first { $0.borderWidths.top == 0 && $0.background.a == 1 })
    #expect(corners(background.maskCornerRadii) == all(14), "the background is clipped to the panel's corners")
    withExtendedLifetime(window) {}
}

/// The shape and a background compose in either order, and a material and a gradient take the radius.
@MainActor
@Test func theShapeComposesWithAPresentationBackground() throws {
    let blue = Color(red: 0.2, green: 0.4, blue: 0.8)
    for shapeFirst in [false, true] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow {
            declarer(log) {
                if shapeFirst {
                    content100x50().presentationCornerRadius(14).popoverContentPadding(6).presentationBackground(blue)
                } else {
                    content100x50().presentationBackground(blue).popoverContentPadding(6).presentationCornerRadius(14)
                }
            }
        }
        let rect = try panel(window)
        #expect(xywh(rect.bounds) == bismuthPanel && corners(rect.cornerRadii) == all(14), "shape first: \(shapeFirst)")
        let want = blue.resolved(theme: window.lightTheme, scheme: .light)
        #expect(rect.background.h == want.h && rect.background.l == want.l, "the colour, shape first: \(shapeFirst)")
        withExtendedLifetime(window) {}
    }
    let log = ShapeLog()
    let (window, _) = try shapeWindow {
        declarer(log) {
            content100x50().presentationCornerRadius(14).presentationBackground(Material.regularMaterial)
        }
    }
    let backdrop = try #require(window.lastScene.backdrops.first)
    #expect(corners(backdrop.cornerRadii) == all(14))
    withExtendedLifetime(window) {}
}

/// The innermost write of each wins, `nil` included (it asks for the default). Mutations: the outer overwrites; a
/// `nil` is not recorded.
@MainActor
@Test func theInnermostPopoverShapeWins() throws {
    func shape<P: ElementGroup>(_ content: @escaping @MainActor () -> P) throws -> [Float] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow { declarer(log, content) }
        defer { withExtendedLifetime(window) {} }
        let rect = try panel(window)
        return xywh(rect.bounds) + corners(rect.cornerRadii)
    }
    #expect(try shape {
        content100x50().popoverContentPadding(6).presentationCornerRadius(14)
            .popoverContentPadding(20).presentationCornerRadius(3)
    } == bismuthPanel + all(14))
    #expect(try shape {
        content100x50().popoverContentPadding(nil).presentationCornerRadius(nil)
            .popoverContentPadding(20).presentationCornerRadius(3)
    } == defaultPanel + all(10))
    #expect(try shape { content100x50().popoverContentPadding(nil).presentationCornerRadius(nil) }
        == defaultPanel + all(10))
}

/// A negative value is 0. Mutation: drop the clamp.
@MainActor
@Test func aNegativePopoverShapeClampsToZero() throws {
    let log = ShapeLog()
    let (window, _) = try shapeWindow {
        declarer(log) { content100x50().popoverContentPadding(-5).presentationCornerRadius(-5) }
    }
    let rect = try panel(window)
    #expect(xywh(rect.bounds)[2...] == [100, 50], "\(xywh(rect.bounds))")
    #expect(corners(rect.cornerRadii) == all(0), "\(corners(rect.cornerRadii))")
    withExtendedLifetime(window) {}
}

/// Outside a popover's content the two do nothing: on the declarer, in a sheet's content and in an
/// `anchoredOverlay`'s. Mutations: report outside a bracket; a sheet or an overlay reads the report.
@MainActor
@Test func thePopoverShapeIsIgnoredOutsideAPopoversContent() throws {
    func outside(_ written: Bool) throws -> [[Float]] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow {
            Row {
                if written {
                    declarer(log) { content100x50() }.popoverContentPadding(6).presentationCornerRadius(14)
                } else {
                    declarer(log) { content100x50() }
                }
            }
        }
        defer { withExtendedLifetime(window) {} }
        return try shapes(window)
    }
    #expect(try outside(true) == outside(false), "on the declarer")

    func sheet(_ written: Bool) throws -> [[Float]] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow {
            at(Box().frame(width: px(40), height: px(20)).sheet(isPresented: shownBinding(log)) {
                if written {
                    content100x50().popoverContentPadding(30).presentationCornerRadius(3)
                } else {
                    content100x50()
                }
            })
        }
        defer { withExtendedLifetime(window) {} }
        return try shapes(window)
    }
    #expect(try sheet(true) == sheet(false), "in a sheet")

    func overlay(_ written: Bool) throws -> [[Float]] {
        let log = ShapeLog()
        let (window, _) = try shapeWindow {
            at(Box().frame(width: px(40), height: px(20))
                .anchoredOverlay(isPresented: shownBinding(log), at: Point(x: px(5), y: px(5))) {
                    if written {
                        content100x50().background(.accent).popoverContentPadding(30).presentationCornerRadius(3)
                    } else {
                        content100x50().background(.accent)
                    }
                })
        }
        defer { withExtendedLifetime(window) {} }
        return try shapes(window)
    }
    #expect(try overlay(true) == overlay(false), "in an anchoredOverlay")
}

/// The proposal vocabulary's popover takes them too. Mutation: only the legacy entry reads the report.
@MainActor
@Test func aProposalPathPopoverTakesTheShape() throws {
    let log = ShapeLog()
    let (window, _) = try shapeWindow {
        HStack {
            ProposalText("a").frame(width: px(40), height: px(20))
                .popover(isPresented: shownBinding(log)) {
                    content100x50().popoverContentPadding(6).presentationCornerRadius(14)
                }
        }
    }
    let rect = try panel(window)
    #expect(xywh(rect.bounds)[2...] == [112, 62], "\(xywh(rect.bounds))")
    #expect(corners(rect.cornerRadii) == all(14))
    withExtendedLifetime(window) {}
}
