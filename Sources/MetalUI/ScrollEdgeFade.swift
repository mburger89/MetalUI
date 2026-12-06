import MetalUICore

// A horizontal scroller's edge fade (`TBS-S`, record 467): a short ramp from a flat colour to clear over each edge of the
// viewport whose content is clipped at the current offset. Internal, opted into by `TabStrip.tabOverflowIndicator(_:)`; a
// scroller without it carries `nil` and paints nothing. The ramp is a few flat strips (alpha stepped), not a gradient
// raster, so it costs a handful of quads, no cache entry, and no timer: the fade is a function of the offset the
// scroller paints with anyway, so an idle frame repeats nothing.

/// The fade a scroller paints at a clipped edge: the colour it ramps from, or none (`TBS-T`) where the content itself fades. A class, so the scroller's optional field is one
/// word and a scroller without the fade is no larger than before (an element value that outgrew the inline buffer of an
/// existential would allocate at each copy).
final class ScrollEdgeFade {
    /// The colour at the viewport's very edge (the bar's own fill, so the tabs seem to dissolve into it). `nil` (a clear
    /// or material bar) or a colour that is not opaque at paint: there is no flat colour to dissolve into, so the content is
    /// multiplied by the ramp instead (`TBS-T`, ``openMask(bounds:offset:content:viewport:startIsLeft:pass:)``).
    let color: Color?

    init(color: Color?) { self.color = color }

    /// The colour the strips ramp from, or `nil` when the fade is an alpha mask (`TBS-T`): the bar's colour while it resolves
    /// opaque. A colour below full alpha, a clear bar and a material all fade the content.
    @MainActor
    func opaqueColor(_ pass: PaintPass) -> Color? {
        guard let color else { return nil }
        return pass.resolve(color).a >= 1 ? color : nil
    }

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
        guard ends.start || ends.finish, let color = opaqueColor(pass) else { return }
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

// MARK: - The alpha mask (`TBS-T`, record 473)

extension ScrollEdgeFade {
    /// A mask scope opened around a scroller's content, to be closed after the content is painted.
    struct OpenMask {
        let scope: PaintScope
        let ordinal: Int
        let depth: Int
    }

    /// The mask of a viewport at `bounds` whose `ends` are clipped: one white rect over the whole viewport less the
    /// ramp at each clipped end, and at each such end `steps` strips whose alpha rises from clear at the edge to opaque at the
    /// ramp's inner end (`alphas()` reversed). `dst *= mask.a` (`CM-A`), so the content's colour and alpha are multiplied by
    /// the ramp: the tabs dissolve into whatever lies behind the bar. In the space the content is emitted in now (the active
    /// offset and scale applied), no clip of its own.
    @MainActor
    static func maskPrimitives(bounds: Bounds<Pixels>, ends: (start: Bool, finish: Bool), startIsLeft: Bool,
                               frame: Frame) -> [CapturedPrimitive] {
        let width = length, strip = length / Float(steps)
        let x = bounds.origin.x.value, w = bounds.size.width.value
        let leftRamp = startIsLeft ? ends.start : ends.finish
        let rightRamp = startIsLeft ? ends.finish : ends.start
        var out: [CapturedPrimitive] = []
        out.reserveCapacity(1 + steps * ((leftRamp ? 1 : 0) + (rightRamp ? 1 : 0)))
        func rect(_ left: Float, _ across: Float, alpha: Float) {
            let box = Bounds(origin: Point(x: Pixels(left + frame.activeOffset.x.value),
                                           y: Pixels(bounds.origin.y.value + frame.activeOffset.y.value)),
                             size: Size(width: Pixels(across), height: bounds.size.height))
            let zero = MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)
            let r = MUIRect(bounds: MUIBounds(box.scaled(by: frame.scaleFactor)), contentMask: Frame.unboundedMask,
                            maskCornerRadii: zero, background: MUIHsla(h: 0, s: 0, l: 1, a: alpha),
                            borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0), cornerRadii: zero,
                            borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0,
                            shape: PrimitiveShape.roundedRectangle.rawValue)
            out.append(CapturedPrimitive(kind: .rect(r), layer: frame.activeLayer, innerMask: false))
        }
        let from = x + (leftRamp ? width : 0), to = x + w - (rightRamp ? width : 0)
        rect(from, to - from, alpha: 1)
        for index in 0..<steps {
            let alpha = (Float(index) + 0.5) / Float(steps)
            if leftRamp { rect(x + Float(index) * strip, strip, alpha: alpha) }
            if rightRamp { rect(x + w - Float(index + 1) * strip, strip, alpha: alpha) }
        }
        return out
    }

    /// Opens the mask scope for a scroller whose fade is an alpha mask, or answers `nil` when there is nothing to open: no end
    /// is clipped, the viewport is too narrow for two ramps, or the bar is an opaque colour (``paint(bounds:offset:content:viewport:startIsLeft:pass:)``
    /// draws that one). Called before the content is painted and outside its clip, so the mask is in the viewport's own space.
    @MainActor
    func openMask(bounds: Bounds<Pixels>, offset: Double, content: Double, viewport: Double, startIsLeft: Bool,
                  pass: PaintPass) -> OpenMask? {
        let ends = Self.clipped(offset: offset, content: content, viewport: viewport)
        guard ends.start || ends.finish, opaqueColor(pass) == nil, bounds.size.width.value > 2 * Self.length else { return nil }
        let frame = pass.frame
        var primitives = Self.maskPrimitives(bounds: bounds, ends: ends, startIsLeft: startIsLeft, frame: frame)
        let first = primitives.removeFirst()
        let (scope, ordinal) = frame.openMaskScope(first, seenThrough: frame.opensSeenThrough)
        scope.extraMask = primitives
        return OpenMask(scope: scope, ordinal: ordinal, depth: frame.clipDepth)
    }

    /// Closes the scope ``openMask(bounds:offset:content:viewport:startIsLeft:pass:)`` opened: the content painted since leaves marked with the ramp.
    @MainActor
    func closeMask(_ open: OpenMask, pass: PaintPass) {
        pass.frame.closeMaskScope(open.scope, ordinal: open.ordinal, maskDepth: open.depth)
    }
}
