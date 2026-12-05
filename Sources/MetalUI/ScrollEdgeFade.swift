import MetalUICore

// A horizontal scroller's edge fade (`TBS-S`, record 467): a short ramp from a flat colour to clear over each edge of the
// viewport whose content is clipped at the current offset. Internal, opted into by `TabStrip.tabOverflowIndicator(_:)`; a
// scroller without it carries `nil` and paints nothing. The ramp is a few flat strips (alpha stepped), not a gradient
// raster, so it costs a handful of quads, no cache entry, and no timer: the fade is a function of the offset the
// scroller paints with anyway, so an idle frame repeats nothing.

/// The fade a scroller paints at a clipped edge: the colour it ramps from. A class, so the scroller's optional field is one
/// word and a scroller without the fade is no larger than before (an element value that outgrew the inline buffer of an
/// existential would allocate at each copy).
final class ScrollEdgeFade {
    /// The colour at the viewport's very edge (the bar's own fill, so the tabs seem to dissolve into it).
    let color: Color

    init(color: Color) { self.color = color }

    /// The ramp's length along the scroll axis, in points.
    static let length: Float = 24
    /// How many flat strips the ramp is cut into: `length / steps` points each.
    static let steps = 12
    /// A content edge within this many points of the viewport's edge is not clipped (a sub-point remainder is not a tab).
    static let tolerance = 0.5

    /// Which ends of the viewport are clipped at `offset`: the start end when the content has moved off it, the finish end
    /// while content remains beyond it.
    static func clipped(offset: Double, content: Double, viewport: Double) -> (start: Bool, finish: Bool) {
        (offset > tolerance, offset + viewport < content - tolerance)
    }

    /// The strip alphas of one ramp, edge first: opaque at the edge, easing to clear at the ramp's inner end.
    static func alphas() -> [Float] {
        (0..<steps).map { Float(1) - (Float($0) + 0.5) / Float(steps) }
    }

    /// Paints the ramps of `bounds`' clipped ends. `startIsLeft`: the scroller's start end is its left edge (false when mirrored).
    @MainActor
    func paint(bounds: Bounds<Pixels>, offset: Double, content: Double, viewport: Double, startIsLeft: Bool,
               pass: inout PaintPass) {
        let ends = Self.clipped(offset: offset, content: content, viewport: viewport)
        guard ends.start || ends.finish else { return }
        let base = pass.resolve(color)
        let width = Self.length, strip = Self.length / Float(Self.steps)
        let x = bounds.origin.x.value, y = bounds.origin.y.value
        let w = bounds.size.width.value, h = bounds.size.height.value
        guard w > 2 * width else { return }
        let alphas = Self.alphas()
        func ramp(left: Bool) {
            for (index, alpha) in alphas.enumerated() {
                var c = base
                c.a *= alpha
                let at = Float(index) * strip
                let sx = left ? x + at : x + w - at - strip
                pass.fill(Bounds(origin: Point(x: Pixels(sx), y: Pixels(y)), size: Size(width: Pixels(strip), height: Pixels(h))),
                          color: c)
            }
        }
        if ends.start { ramp(left: startIsLeft) }
        if ends.finish { ramp(left: !startIsLeft) }
    }
}
