import MetalUICore
import MetalUILayout
import MetalUIPath
import MetalUIPrimitives

// R4-5 PR C — a shape clip as a masked group (ruling prefix `CM-`, record 220). A clip the per-primitive rounded-rect
// mask cannot express (an ellipse, a path, an even-odd or non-antialiased fill) paints its content into an offscreen
// group that is multiplied by the shape's coverage when it is drawn back; two crossing rounded clips do the same with
// the second rounded rect as the mask (divergence 92 retired). The bounding rect of the shape is still pushed as an
// ordinary clip, so hit testing, accessibility and every primitive's own mask are unchanged (`TE-AQ` item 4, `CM-E`).

/// The part of a shape clip a rounded-rect mask cannot draw (`CM-A`).
enum ClipMask {
    /// The ellipse inscribed in the rect (window points, before the paint offset).
    case ellipse(Bounds<Pixels>)
    /// A path in window points, filled under the style (its rule and its anti-aliasing).
    case path(Path, FillStyle)
}

/// What a shape clip pushes: the bounding rect and radii of the ordinary clip, and the mask when the shape is not that
/// rounded rectangle (`CM-A`).
struct ClipRegion {
    var bounds: Bounds<Pixels>
    var radii: Corners<Pixels>
    var mask: ClipMask?
}

extension ShapeGeometry {
    /// The clip this geometry pushes (`TE-AJ` items 1-2, `CM-A`): a rounded rectangle is today's clip with no mask; an
    /// ellipse is its bounding rect with an ellipse mask; a path is its bounding rect with a path mask. A fill style that
    /// is not the default (even-odd, or not anti-aliased) turns any geometry into a path mask, since a rounded-rect mask
    /// cannot draw either.
    func clip(style: FillStyle = FillStyle()) -> ClipRegion {
        let square = Corners(all: Pixels(0))
        switch kind {
        case let .roundedRectangle(radii, _):
            guard !style.isAntialiased else { return ClipRegion(bounds: rect, radii: radii, mask: nil) }
            return ClipRegion(bounds: rect, radii: square, mask: .path(Path(self), style))
        case .ellipse:
            guard !style.isAntialiased else { return ClipRegion(bounds: rect, radii: square, mask: .ellipse(rect)) }
            return ClipRegion(bounds: rect, radii: square, mask: .path(Path(self), style))
        case let .path(path, own):
            let merged = FillStyle(eoFill: style.isEOFilled || own.isEOFilled,
                                   antialiased: style.isAntialiased && own.isAntialiased)
            return ClipRegion(bounds: path.boundingRect, radii: square, mask: .path(path, merged))
        }
    }
}

extension Frame {
    /// The mask as a primitive in the space the content is emitted in now: the active offset and scale applied, no clip of
    /// its own (the content is already cut by the bounding clip, and the product with the shape is the same whichever
    /// side cuts first). A white ellipse rect, or a white path still a vector until it reaches a scene.
    func maskPrimitive(for mask: ClipMask) -> CapturedPrimitive {
        let white = MUIHsla(h: 0, s: 0, l: 1, a: 1)
        switch mask {
        case let .ellipse(rect):
            let translated = Bounds(
                origin: Point(x: Pixels(rect.origin.x.value + activeOffset.x.value),
                              y: Pixels(rect.origin.y.value + activeOffset.y.value)),
                size: rect.size)
            let scaled = MUIBounds(translated.scaled(by: scaleFactor))
            let zeroCorners = MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)
            let r = MUIRect(bounds: scaled, contentMask: Self.unboundedMask, maskCornerRadii: zeroCorners,
                            background: white, borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0), cornerRadii: zeroCorners,
                            borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0,
                            shape: PrimitiveShape.ellipse.rawValue)
            return CapturedPrimitive(kind: .rect(r), layer: activeLayer, innerMask: false)
        case let .path(path, style):
            let s = Double(scaleFactor)
            let local = Affine2D(a: s, d: s, tx: Double(activeOffset.x.value) * s, ty: Double(activeOffset.y.value) * s)
            let paint = PathPaint(geometry: path.storage, mode: .fill(style.rule, antialiased: style.isAntialiased),
                                  local: local, color: Hsla(h: 0, s: 0, l: 1, a: 1), contentMask: Self.unboundedMask,
                                  maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0))
            return CapturedPrimitive(kind: .path(paint), layer: activeLayer, innerMask: false)
        }
    }

    /// Paint inside a mask scope (`CM-A`): every leaf that reaches it (after the scopes inside it) is collected, as a
    /// composite scope collects, and when it closes the collection leaves marked with the mask, so `insertLeaves` renders it
    /// as one offscreen group multiplied by the shape. **Always pushed**: unlike an opacity group there is no reader to
    /// wait for. The mark carries alpha 1: an opacity outside a clip fades each leaf (probe `CM6`, `CM-C`). A scope holding
    /// a material or glass is not marked: its live backdrop cannot move into a group, so it keeps the bounding clip
    /// (divergence 224, `masksFlattenedBackdrop`).
    func paintWithMask(_ mask: ClipMask, _ body: () -> Void) {
        paintWithMask(primitive: maskPrimitive(for: mask), maskDepth: clipDepth, body)
    }

    /// ``paintWithMask(_:_:)`` for a mask primitive already built (`CM-A`).
    /// `maskDepth` is the clip depth the mask's own clip was read at (`GroupMark.maskDepth`).
    func paintWithMask(primitive: CapturedPrimitive, maskDepth: Int, _ body: () -> Void) {
        let (scope, ordinal) = openMaskScope(primitive)
        body()
        closeMaskScope(scope, ordinal: ordinal, maskDepth: maskDepth)
    }

    /// Opens a mask scope around what follows (`CM-A`): the first half of ``paintWithMask(primitive:maskDepth:_:)``, split so a replay can open
    /// the scope a recorded clip opened and close it after the ops the clip covered (`FS-Z`). `entryDepth` is the clip depth the scope is entered at
    /// (the live depth when `nil`). **`seenThrough`**: the recorders at paint height 0 note what enters the scope as their own leaves and what leaves it in
    /// their final stream, as a paint with no scope around the leaves would (`FS-Z`).
    func openMaskScope(_ primitive: CapturedPrimitive, seenThrough: Bool = false, entryDepth: Int? = nil) -> (scope: PaintScope, ordinal: Int) {
        maskScopesPushed += 1
        let scope = PaintScope(kind: .composite, effect: .identity, entryClipDepth: entryDepth ?? clipDepth)
        scope.mask = primitive
        scope.seenThrough = seenThrough
        let ordinal = reserveCaptures(of: scope)
        paintScopes.append(scope)
        if seenThrough {
            retainLog?.noteSeenOpen(scope, rangeCount: animationStore.transitions.ranges.count, matchedCount: animationStore.matched.noted.count)
        }
        return (scope, ordinal)
    }

    /// Whether a mask scope opened now is seen through (`FS-Z`): no scope is open around it and a recorder at paint height 0 can still leave a record.
    var opensSeenThrough: Bool { paintScopes.isEmpty && retainLog?.seesThroughAtZero == true }

    /// Closes the scope ``openMaskScope(_:seenThrough:entryDepth:)`` opened: what it collected leaves marked with the mask (`CM-A`). `emittedAt` is the clip
    /// depth the collection was emitted at (the live depth when `nil`). Answers what the scope collected and what its close emitted.
    @discardableResult
    func closeMaskScope(_ scope: PaintScope, ordinal: Int, maskDepth: Int, emittedAt depth: Int? = nil) -> (captured: Int, emitted: Int) {
        paintScopes.removeLast()
        // A hosted view painted inside waits for this close for its overlay cut (`NV-D`): one optional-chained call.
        defer { surfaceRegistry.native?.resolvePendingCuts(closedIndex: paintScopes.count, emission: scene.emissionCount) }
        let captured = scope.captures.count
        noteCaptured(captured, ordinal: ordinal)
        guard !scope.captures.isEmpty, let primitive = scope.mask else {
            if scope.seenThrough { closeSeen(scope, captured: captured, emitted: 0) }
            return (captured, 0)
        }
        var captures = scope.captures   // taken, not copied (`G51`)
        scope.captures = []
        if scope.seenThrough {
            for capture in captures where !RetainLog.isCountable(capture) { scope.inexact = true; break }
        }
        let before = scene.nextEmissionSequence
        if captures.contains(where: { if case .backdrop = $0.kind { true } else { false } }) {
            masksFlattenedBackdrop += 1
            insertThroughScopes(leaf: captures, depths: scope.captureDepths, emittedAt: depth, closing: scope.seenThrough)
        } else if paintScopes.isEmpty, retainLog == nil, stateTable.contentMemos.finalTap == nil {
            // Nothing outside the scope maps, notes or records the leaves: the mark `insertLeaves` would read off each of them
            // and take away again is the group it makes, made directly (`CM-K`).
            insertMaskedGroup(captures, mask: scope.extraMask.isEmpty ? [primitive] : [primitive] + scope.extraMask)
        } else {
            let mark = GroupMark(token: GroupToken(), alpha: 1, mask: scope.extraMask.isEmpty ? [primitive] : [primitive] + scope.extraMask,
                                 maskDepth: maskDepth)
            for i in captures.indices { captures[i].groups.insert(mark, at: 0) }
            insertThroughScopes(leaf: captures, depths: scope.captureDepths, emittedAt: depth, closing: scope.seenThrough)
        }
        let emitted = scene.nextEmissionSequence - before
        if scope.seenThrough { closeSeen(scope, captured: captured, emitted: emitted) }
        return (captured, emitted)
    }

    private func closeSeen(_ scope: PaintScope, captured: Int, emitted: Int) {
        retainLog?.noteSeenClose(scope, captured: captured, emitted: emitted, matchedCount: animationStore.matched.noted.count)
    }

    /// `pushClip` around `body`, inside a mask scope when the pushed clip crosses the one in force (`CM-B`, divergence 92
    /// retired): both are rounded and neither contains the other, so ``intersect(_:radii:_:radii:)`` pushes their square
    /// box, and the content is multiplied by the pair's exact coverage as well. One mask rect: the new clip as its own
    /// outline, the clip in force as its content mask, so the coverage is the product of both rounded rects. The pushed clip
    /// stays the square box, so hit testing and every primitive's own mask are unchanged.
    func paintClipped(_ bounds: Bounds<Pixels>, offset: Point<Pixels>, radii: Corners<Pixels>, _ body: () -> Void) {
        var crossing: CapturedPrimitive?
        if Self.opensCrossingScope(bounds, radii: radii, activeClip: activeClip, activeRadii: activeClipRadii,
                                   activeOffset: activeOffset, atFlatteningEntry: atFlatteningEntry) {
            crossing = Self.crossingMask(bounds, radii: radii, activeClip: activeClip, activeRadii: activeClipRadii,
                                         activeOffset: activeOffset, scale: scaleFactor, layer: activeLayer)
        }
        let readAt = clipDepth
        let seen = crossing != nil && opensSeenThrough
        pushClip(bounds, offset: offset, radii: radii, painted: true, seenThrough: seen)
        defer { popClip() }
        if let crossing {
            let (scope, ordinal) = openMaskScope(crossing, seenThrough: seen)
            body()
            closeMaskScope(scope, ordinal: ordinal, maskDepth: readAt)
        } else { body() }
    }

    /// Whether a clip pushed with `bounds` and `radii` (`pushClip`'s own arguments) opens a crossing mask scope against the clip in force (`CM-B`): the one
    /// copy of ``paintClipped(_:offset:radii:_:)``'s test, which a moved record asks again at the position it moves to (`FS-Z`).
    static func opensCrossingScope(_ bounds: Bounds<Pixels>, radii: Corners<Pixels>, activeClip: Bounds<Pixels>, activeRadii: Corners<Pixels>,
                                   activeOffset: Point<Pixels>, atFlatteningEntry: Bool) -> Bool {
        func square(_ c: Corners<Pixels>) -> Bool {
            c.topLeft == Pixels(0) && c.topRight == Pixels(0) && c.bottomRight == Pixels(0) && c.bottomLeft == Pixels(0)
        }
        guard !(square(radii) && square(activeRadii)), !atFlatteningEntry else { return false }
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        return clipsCross(activeClip, radii: activeRadii, translated, radii: radii)
    }

    /// The mask rect of a crossing clip (`CM-B`): the new clip as its own outline, the clip in force as its content mask, so the coverage is the product of both
    /// rounded rects. The one copy of its arithmetic.
    static func crossingMask(_ bounds: Bounds<Pixels>, radii: Corners<Pixels>, activeClip: Bounds<Pixels>, activeRadii: Corners<Pixels>,
                             activeOffset: Point<Pixels>, scale: Float, layer: Int) -> CapturedPrimitive {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let none = MUIHsla(h: 0, s: 0, l: 0, a: 0)
        let r = MUIRect(bounds: MUIBounds(translated.scaled(by: scale)),
                        contentMask: MUIBounds(activeClip.scaled(by: scale)),
                        maskCornerRadii: MUICorners(activeRadii.scaled(by: scale)),
                        background: MUIHsla(h: 0, s: 0, l: 1, a: 1), borderColor: none,
                        cornerRadii: MUICorners(radii.scaled(by: scale)),
                        borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0,
                        shape: PrimitiveShape.roundedRectangle.rawValue)
        return CapturedPrimitive(kind: .rect(r), layer: layer, innerMask: false)
    }

    /// The flags `processScopes` sets on `p`'s own mask, set on the masks its marks carry (`CM-A`): whether each mask's clip
    /// was pushed inside the scope that is about to map it, and its transform's outer mask.
    static func flagMarkMasks(_ p: inout CapturedPrimitive, _ entryDepth: Int) {
        for k in p.groups.indices where p.groups[k].isMasked {
            for m in p.groups[k].mask.indices {
                p.groups[k].mask[m].innerMask = p.groups[k].maskDepth > entryDepth
                p.groups[k].mask[m].outerMaskInner = p.groups[k].mask[m].transform.map { $0.outerDepth > entryDepth } ?? false
            }
        }
    }

    /// One masked offscreen group (`CM-A`): `children` rendered into a scene of their own, `mask` into another, the box the
    /// overlap of their painted extents grown a pixel, and the pair drawn back as one quad the renderer multiplies by the
    /// mask's alpha. A lone plain rect that covers an ellipse mask is that ellipse instead (an exact shortcut); a group
    /// over the target limit is drawn per primitive under the bounding clip alone.
    func insertMaskedGroup(_ children: [CapturedPrimitive], mask: [CapturedPrimitive], inkMask: Bool = false) {
        if mask.count == 1, children.count == 1, children[0].groups.isEmpty,
           let baked = Self.bakingToEllipse(children[0], mask: mask[0]) {
            masksBakedToEllipse += 1
            insertIntoScene(baked)
            return
        }
        var inner = collectingIntoFreshScene(reserving: children) { insertLeaves(children) }
        var maskScene = collectingIntoFreshScene(reserving: mask) { for m in mask { insertIntoScene(m) } }
        guard let content = inner.paintedBounds(), let shape = maskScene.paintedBounds() else { return }
        let painted = (minX: max(content.minX, shape.minX), minY: max(content.minY, shape.minY),
                       maxX: min(content.maxX, shape.maxX), maxY: min(content.maxY, shape.maxY))
        guard painted.maxX > painted.minX, painted.maxY > painted.minY else { return }
        let limitX = Float(contentSize.width.value * scaleFactor), limitY = Float(contentSize.height.value * scaleFactor)
        func floorInt(_ v: Float) -> Float { let t = Float(Int(v)); return t > v ? t - 1 : t }
        func ceilInt(_ v: Float) -> Float { let t = Float(Int(v)); return t < v ? t + 1 : t }
        let x0 = max(floorInt(painted.minX - 1), 0), y0 = max(floorInt(painted.minY - 1), 0)
        let x1 = min(ceilInt(painted.maxX + 1), ceilInt(limitX)), y1 = min(ceilInt(painted.maxY + 1), ceilInt(limitY))
        guard x1 > x0, y1 > y0 else { return }
        if x1 - x0 > Float(Self.maxGroupTargetSide) || y1 - y0 > Float(Self.maxGroupTargetSide) {
            // Too large for one target: drawn per primitive under the bounding clip alone, as before this existed.
            masksFlattenedOversize += 1
            if inkMask, children.count == 1, case let .gradient(paint) = children[0].kind {
                // A gradient text over the limit draws its ink in the gradient's first stop, as before this existed (`TG-E`): the
                // glyphs, cut by the content's clip, at the stop's alpha times the content's opacity.
                let alpha = (paint.stops.colors.count >= 4 ? paint.stops.colors[3] : 1) * paint.opacity
                for var p in mask {
                    switch p.kind {
                    case var .glyph(g):
                        g.contentMask = paint.contentMask; g.maskCornerRadii = paint.maskCornerRadii
                        g.color.a = alpha
                        p.kind = .glyph(g)
                    case var .rect(r):
                        r.contentMask = paint.contentMask; r.maskCornerRadii = paint.maskCornerRadii
                        r.background.a = alpha
                        p.kind = .rect(r)
                    default: break
                    }
                    insertIntoScene(p)
                }
                return
            }
            var flat = children
            for k in flat.indices { flat[k].bakeGroupAlpha() }
            insertLeaves(flat)
            return
        }
        inner.finalize()
        maskScene.finalize()
        let box = MUIBounds(origin: MUIPoint(x: x0, y: y0), size: MUISize(width: x1 - x0, height: y1 - y0))
        let quad = MUIImage(bounds: box, contentMask: box,
                            maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
                            opacity: 1, texture: 0, filter: ImageFilter.nearest.rawValue, order: 0)
        groupsMasked += 1
        insertMaskedQuad(quad, group: inner, mask: maskScene, layer: children.first?.layer ?? activeLayer)
    }

    /// `content` as the ellipse `mask` draws it, when it is a plain untransformed rect with no rounding or border whose
    /// bounds hold the whole ellipse: the rect's fill under the ellipse's coverage is exactly the ellipse rect's.
    private static func bakingToEllipse(_ content: CapturedPrimitive, mask: CapturedPrimitive) -> CapturedPrimitive? {
        guard content.transform == nil, mask.transform == nil,
              case var .rect(r) = content.kind, case let .rect(m) = mask.kind,
              m.shape == PrimitiveShape.ellipse.rawValue, r.shape == PrimitiveShape.roundedRectangle.rawValue,
              r.cornerRadii.topLeft == 0, r.cornerRadii.topRight == 0,
              r.cornerRadii.bottomRight == 0, r.cornerRadii.bottomLeft == 0,
              r.borderWidths.top == 0, r.borderWidths.right == 0, r.borderWidths.bottom == 0, r.borderWidths.left == 0,
              r.bounds.origin.x <= m.bounds.origin.x, r.bounds.origin.y <= m.bounds.origin.y,
              r.bounds.origin.x + r.bounds.size.width >= m.bounds.origin.x + m.bounds.size.width,
              r.bounds.origin.y + r.bounds.size.height >= m.bounds.origin.y + m.bounds.size.height
        else { return nil }
        r.bounds = m.bounds
        r.shape = PrimitiveShape.ellipse.rawValue
        var baked = content
        baked.kind = .rect(r)
        return baked
    }
}
