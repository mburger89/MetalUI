import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
import MetalUIScene
@testable import MetalUI

// The checkbox's checkmark (ruling `BY-Q`, record 466; probe `swiftui-checkbox-checkmark.swift` C3/C4): an on checkbox
// draws one round-capped white stroke inside its 14-point box, the primary text colour in a window that is not key;
// an off box draws nothing; a disabled on box is the separator grey with the text colour at 0.6 (0.3 inside the control's
// 0.5 scope). The mark is a cached texture (`CheckmarkImage`): a repeat frame rasterizes nothing. Counts are work (element requests, image quads, allocations), never time.

@MainActor private final class Flags {
    var values: [Bool]
    init(_ values: [Bool]) { self.values = values }
    func binding(_ index: Int) -> Binding<Bool> {
        Binding(get: { self.values[index] }, set: { self.values[index] = $0 })
    }
}

@MainActor private func window(_ flags: Flags, direction: LayoutDirection = .leftToRight) throws -> TestWindow {
    try TestWindow(size: Size(width: Pixels(300), height: Pixels(400))) {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<flags.values.count, id: \.self) { index in
                Toggle("Option", isOn: flags.binding(index)).id("t\(index)")
            }
        }
        .environment(\.layoutDirection, direction)
    }
}

/// The most opaque texel of an image quad's texture, as straight RGBA bytes.
@MainActor private func inkOf(_ w: TestWindow, _ image: MUIImage) -> [Int] {
    let texture = w.scene.textures[Int(image.texture)]
    var best = [0, 0, 0, 0]
    for y in 0..<texture.height {
        for x in 0..<texture.width {
            let i = (y * texture.width + x) * 4
            let a = Int(texture.pixels[i + 3])
            if a > best[3] { best = [Int(texture.pixels[i]), Int(texture.pixels[i + 1]), Int(texture.pixels[i + 2]), a] }
        }
    }
    guard best[3] > 0 else { return best }
    return (0..<3).map { min(255, best[$0] * 255 / best[3]) } + [best[3]]
}

/// **K1** An on checkbox draws exactly one mark, inside its 14-point box and centred on it (the probe's mark spans
/// x 3...12 of the 16-point box, y 3...12); an off box draws none. Mutations: draw the mark when off; draw it at the
/// toggle's origin rather than the box's centre line (a 20-point row makes the two differ).
@Test @MainActor func anOnCheckboxDrawsOneMarkInsideItsBoxAndAnOffBoxNone() throws {
    let off = try window(Flags([false]))
    #expect(off.allImages.isEmpty, "an off box has no mark")
    let on = try window(Flags([true]))
    let images = on.allImages
    try #require(images.count == 1, "one mark: \(images.count)")
    let toggle = try on.frame(ofID: "t0")
    let box = Bounds(origin: Point(x: toggle.origin.x, y: Pixels(toggle.origin.y.value + (toggle.size.height.value - 14) / 2)),
                     size: Size(width: Pixels(14), height: Pixels(14)))
    let mark = images[0].bounds
    #expect(mark.origin.x >= box.origin.x.value && mark.origin.x + mark.size.width <= box.origin.x.value + 14,
            "inside the box horizontally: \(mark) in \(box)")
    #expect(mark.origin.y >= box.origin.y.value && mark.origin.y + mark.size.height <= box.origin.y.value + 14,
            "inside the box vertically: \(mark) in \(box)")
    let centreX = mark.origin.x + mark.size.width / 2 - box.origin.x.value
    #expect(centreX > 5.5 && centreX < 8.5, "centred across the box: \(centreX)")
    let centreY = mark.origin.y + mark.size.height / 2 - box.origin.y.value
    #expect(centreY > 7.0 && centreY < 7.9, "centred down the box (the probe fit's ink centre is 7.4 of 14): \(centreY)")
}

/// **K2** Key window: white. A window that is not key: the box is `controlAccent`'s grey and the mark the primary text
/// colour (probe: `#FFFFFF` on `#008EFB`; `#2C2C2C` on grey in light, `#E8E7E7` in dark). Mutation: always white.
@Test @MainActor func theMarkIsWhiteInAKeyWindowAndTheTextColourOtherwise() throws {
    let w = try window(Flags([true]))
    #expect(inkOf(w, w.allImages[0]) == [255, 255, 255, 255], "white while key")
    w.setControlActiveState(.inactive)
    let inactive = inkOf(w, w.allImages[0])
    #expect(inactive != [255, 255, 255, 255], "not white when the window is not key: \(inactive)")
    let expected = w.window.theme[.textPrimary]
    let tolerance = 3
    let r = Int((expected.toRgba().r * 255).rounded())
    #expect(abs(inactive[0] - r) <= tolerance, "the primary text colour: \(inactive) vs \(r)")
}

/// **K3** Right-to-left reflects the box and its mark with the row (`LD-A`): the mark sits in the box at the row's
/// right end. Mutation: draw the mark unmirrored.
@Test @MainActor func theMarkFollowsTheBoxUnderRightToLeft() throws {
    let w = try window(Flags([true]), direction: .rightToLeft)
    let toggle = try w.frame(ofID: "t0")
    let mark = try #require(w.allImages.first).bounds
    let right = toggle.origin.x.value + toggle.size.width.value
    #expect(mark.origin.x + mark.size.width <= right && mark.origin.x >= right - 14, "in the box at the right end: \(mark) in \(toggle)")
}

#if canImport(Darwin)
/// **K4** What a window of checkboxes costs: an idle (forced) frame of 20 off and of 20 on boxes asks master's 60
/// element requests (the mark is no element), the on frame adds one image quad per box and nothing else; a toggled
/// box's frame asks what the same frame asks with the mark off. Allocations: the off frame is master's; each on box
/// adds about 15 per redrawn frame (one image quad from the cached texture, no path build, no raster key); 11 for a lone box.
@Test @MainActor func aWindowOfCheckboxesCostsMastersElementRequests() throws {
    func idle(_ values: [Bool]) throws -> (requests: Int, images: Int, allocations: Int) {
        let w = try window(Flags(values))
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
        var requests = 0
        let allocations = try #require(countAllocations {
            w.window.setNeedsRedraw(); w.advance(by: 0.05)
            requests = w.lastFrameWork.elementRequests
        })
        return (requests, w.allImages.count, allocations)
    }
    let off = try idle(Array(repeating: false, count: 20))
    let on = try idle(Array(repeating: true, count: 20))
    #expect(off.requests == 60 && on.requests == 60, "master's requests: \(off.requests), \(on.requests)")
    #expect(off.images == 0 && on.images == 20, "one quad per on box: \(off.images), \(on.images)")
    #expect(off.allocations <= 8337, "the off frame is at most master's: \(off.allocations)")
    // Master's all-on frame (no mark) is 8603: the 20 marks add 305, about 15 a box (one quad each, no path work).
    #expect(on.allocations <= 8908, "20 marks over master's 8603: \(on.allocations)")
    #expect(try idle([true]).allocations <= 491, "one mark over master's 480 (11)")
    // A toggle: one box turns on in a window of 20 off ones.
    let flags = Flags(Array(repeating: false, count: 20))
    let w = try window(flags)
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    flags.values[7] = true
    w.window.setNeedsRedraw(); w.advance(by: 0.05)
    #expect(w.lastFrameWork.elementRequests == 60, "the toggled frame: \(w.lastFrameWork.elementRequests)")
    #expect(w.allImages.count == 1)
}
#endif

private func rgba(_ c: MUIHsla) -> Rgba { Hsla(h: c.h, s: c.s, l: c.l, a: c.a).toRgba() }

/// **K5** A disabled on box is the separator grey with a dim mark, not the accent: the box rect carries the separator
/// colour and the mark's alpha is 0.6 (0.3 under the control's 0.5 scope; probe: `#BDBDBD` on `#F0F0F0` is 0.26 of the way
/// to the label, `#757575` on `#3E3C3C` 0.32). Mutation: paint the disabled box in the accent, or the mark white.
@Test @MainActor func aDisabledOnBoxIsGreyWithADimMark() throws {
    let flags = Flags([true])
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(100))) {
        Toggle("Option", isOn: flags.binding(0)).disabled(true)
    }
    let mark = try #require(w.allImages.first)
    let ink = inkOf(w, mark)
    #expect(ink[3] == 153, "alpha 0.6: \(ink)")
    let text = w.window.theme[.textPrimary].toRgba()
    #expect(abs(ink[0] - Int((text.r * 255).rounded())) <= 3, "the text colour, not white: \(ink)")
    let separator = w.window.theme[.separator].toRgba()
    let boxes = w.allRects.filter { $0.background.a > 0 }
    #expect(boxes.contains { abs(rgba($0.background).r - separator.r) < 0.01 }, "the separator-grey box")
    let accent = w.window.theme[.accent].toRgba()
    #expect(!boxes.contains { abs(rgba($0.background).r - accent.r) < 0.01 && abs(rgba($0.background).b - accent.b) < 0.01 },
            "no accent box")
}

/// **K6** The mark is rasterized once per scale, colour and direction, not per box or per frame: 20 on boxes over six
/// rebuilt frames make exactly one texture, and the cache holds at most its limit however many colours ask. Mutations:
/// key the texture by something per call (the box's position); drop the clear at the limit.
@Test @MainActor func theMarkIsRasterizedOnceAndTheCacheIsBounded() throws {
    let w = try window(Flags(Array(repeating: true, count: 20)))
    let before = CheckmarkImage.rasterizations
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    #expect(CheckmarkImage.rasterizations == before, "a repeat frame rasterizes nothing: \(CheckmarkImage.rasterizations - before)")
    let textures = Set(w.allImages.map { ObjectIdentifier(w.scene.textures[Int($0.texture)]) })
    #expect(w.allImages.count == 20 && textures.count == 1, "twenty quads, one texture: \(textures.count)")
    for step in 0..<(CheckmarkImage.limit * 3) {
        _ = CheckmarkImage.entry(side: 14, scale: 1, color: Hsla(h: Float(step) / 100, s: 0.5, l: 0.5, a: 1), mirrored: false)
    }
    #expect(CheckmarkImage.held <= CheckmarkImage.limit, "bounded: \(CheckmarkImage.held)")
}
