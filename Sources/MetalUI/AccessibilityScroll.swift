import MetalUICore
import MetalUIPlatform

extension Window {
    /// Hands a platform window that scrolls for its accessibility client (`UV-D`) the core's entry. A desktop window does not
    /// conform, so nothing is installed and nothing runs there.
    func installAccessibilityScrolling() {
        guard let host = platformWindow as? any AccessibilityScrollHosting else { return }
        host.onAccessibilityScroll = { [weak self] in self?.handleAccessibilityScroll($0) }
        host.onAccessibilityTextClient = { [weak self] in self?.textInputClient(for: $0) }   // `UV-F`: asked only by a reading client
    }

    /// A touch accessibility client scrolls (`UV-D`): the least distance that shows a node, or a page. Answers where the
    /// scroller is now, or nil when nothing moved. Written like a page key (`dispatchScrollKey`): instant, clamped, phases
    /// reported, so `scrollPosition(id:)` and lazy rows follow.
    func handleAccessibilityScroll(_ request: AccessibilityScrollRequest) -> AccessibilityScrollStatus? {
        switch request {
        case .reveal(let node): reveal(node)
        case .page(let node, let side): page(node, side)
        }
    }

    // MARK: finding scrollers

    /// The id a published node's element lives at; the synthesized outline and text nodes name their owner.
    private func accessibilityElementID(_ node: AccessibilityNodeID) -> GlobalElementID? {
        if let id = node.base as? GlobalElementID { return id }
        if let text = node.base as? ContainedText { return text.id }
        if let cell = node.base as? OutlineCell { return cell.row }
        if let triangle = node.base as? OutlineTriangle { return triangle.row }
        return nil
    }

    /// Indices into `lastHitboxes` of the scrollers around `node`, innermost first, on the node's own layer: up the element's
    /// parents, then up its published parents (a `List` row's content does not hang under the row's id, `OG-F`).
    private func accessibilityScrollers(of node: AccessibilityNodeID) -> [Int] {
        guard let layer = accessibility.lastPublished.geometry[node]?.layer else { return [] }
        let own = accessibilityElementID(node)
        var found: [Int] = []
        var seen: Set<GlobalElementID> = []
        var visited: Set<AccessibilityNodeID> = []
        var current: AccessibilityNodeID? = node
        while let at = current, visited.insert(at).inserted {
            var cursor = accessibilityElementID(at)
            while let id = cursor {
                if seen.insert(id).inserted, id != own, let index = scrollerIndex(of: id, on: layer) { found.append(index) }
                cursor = id.parent
            }
            current = accessibility.lastPublished.nodes.first { $0.value.children.contains(at) }?.key
        }
        return found
    }

    private func scrollerIndex(of id: GlobalElementID, on layer: Int) -> Int? {
        lastHitboxes.lastIndex {
            $0.id == id && $0.scroll != nil && $0.layer == layer && ($0.scrollContent.width.value > 0 || $0.scrollContent.height.value > 0)
        }
    }

    /// The axes a scroller moves on and that have something to scroll.
    private func accessibilityAxes(of box: Hitbox) -> [ScrollAxis] {
        let declared = box.scrollAxes.isEmpty ? Axis.Set(box.scroll == .horizontal ? .horizontal : .vertical) : box.scrollAxes
        var axes: [ScrollAxis] = []
        if declared.contains(.vertical), box.scrollTakes.contains(.vertical) { axes.append(.vertical) }
        if declared.contains(.horizontal), box.scrollTakes.contains(.horizontal) { axes.append(.horizontal) }
        return axes
    }

    // MARK: reveal

    /// How far past the least distance a reveal scrolls (`UV-D`, measured +155 the first time, then +150).
    private static var revealSlack: Double { 150 }

    private func reveal(_ node: AccessibilityNodeID) -> AccessibilityScrollStatus? {
        guard isOfferedUnderIsolation(node), let geometry = accessibility.lastPublished.geometry[node] else { return nil }
        var rect = AXRect(geometry.frame)
        let size = platformWindow.contentSize
        let insets = safeAreaInsets
        let safe = AXRect(minX: Double(insets.left.value), minY: Double(insets.top.value),
                          maxX: Double(size.width.value - insets.right.value), maxY: Double(size.height.value - insets.bottom.value))
        var result: AccessibilityScrollStatus?
        for index in accessibilityScrollers(of: node) {
            let box = lastHitboxes[index]
            let viewport = AXRect(box.unclipped ?? box.bounds)
            let visible = viewport.intersection(rect: box.mapToLocal(safe))
            var local = box.mapToLocal(rect)
            for axis in accessibilityAxes(of: box) {
                let mirrored = axis == .horizontal && box.scrollMirrored
                let lo = local.lo(axis), hi = local.hi(axis)
                let vlo = visible.lo(axis), vhi = visible.hi(axis)
                // SwiftUI scrolls only when the node is wholly beyond an edge (touching one is inside), and then with
                // `Self.revealSlack` to spare past the least distance (probe `swiftui-ios-accessibility.swift`).
                var shift = 0.0   // how far the content must move toward the window's start along the axis
                if lo > vhi {
                    shift = hi - vhi + Self.revealSlack
                } else if hi < vlo {
                    shift = lo - vlo - Self.revealSlack
                }
                guard abs(shift) > 0.001 else { continue }
                guard let move = writeOffset(of: box, axis, by: mirrored ? -shift : shift, viewport: viewport) else { continue }
                if result == nil { result = move.status }
                let applied = mirrored ? -move.applied : move.applied   // the content moved by -applied, in layout points
                local.shift(axis, by: -applied)
                rect.shift(axis, by: -applied / box.localPerWindow(axis))
            }
        }
        return result
    }

    // MARK: page

    private func page(_ node: AccessibilityNodeID?, _ side: AccessibilityScrollSide) -> AccessibilityScrollStatus? {
        let chain: [Int]
        if let node {
            guard isOfferedUnderIsolation(node) else { return nil }
            chain = accessibilityScrollers(of: node)
        } else {
            let size = platformWindow.contentSize
            let centre = Point(x: Pixels(size.width.value / 2), y: Pixels(size.height.value / 2))
            guard let top = topmostHitbox(in: lastHitboxes, at: centre, where: { $0.scroll != nil }) else { return nil }
            let layer = lastHitboxes[top].layer
            var indices: [Int] = []
            var cursor: GlobalElementID? = lastHitboxes[top].id
            while let id = cursor {
                if let index = scrollerIndex(of: id, on: layer) { indices.append(index) }
                cursor = id.parent
            }
            chain = indices
        }
        let axis: ScrollAxis = side == .below || side == .above ? .vertical : .horizontal
        let towardsEnd = side == .below || side == .right   // the side of the window the wanted content lies on
        for index in chain {
            let box = lastHitboxes[index]
            guard accessibilityAxes(of: box).contains(axis) else { continue }
            let mirrored = axis == .horizontal && box.scrollMirrored
            let grows = towardsEnd != mirrored
            guard box.scrollRoom.allows(growing: grows, on: axis) else { continue }
            let viewport = AXRect(box.unclipped ?? box.bounds)
            let step = viewport.hi(axis) - viewport.lo(axis)   // a whole viewport, no overlap (measured)
            if let move = writeOffset(of: box, axis, by: grows ? step : -step, viewport: viewport) { return move.status }
        }
        return nil
    }

    // MARK: the write

    /// Moves `box`'s offset on `axis` by `delta`, clamped to its content, as a page key does. nil when it does not change.
    private func writeOffset(of box: Hitbox, _ axis: ScrollAxis, by delta: Double, viewport: AXRect)
        -> (applied: Double, status: AccessibilityScrollStatus)? {
        let isCross = axis != box.scroll
        let extent = viewport.hi(axis) - viewport.lo(axis)
        let content = Double(axis == .horizontal ? box.scrollContent.width.value : box.scrollContent.height.value)
        let maximum = max(0, content - extent)
        guard let state = stateTable.stored(box.id, as: ScrollState.self) else { return nil }
        let base = isCross ? ScrollChrome.currentCrossOffset(state, now: lastTick) : ScrollChrome.currentOffset(state, now: lastTick)
        let target = min(max(0, base + delta), maximum)
        guard abs(target - base) > 0.001 else { return nil }
        stateTable.yieldTouchScroll(to: box.id, reportsPhase: true)
        stateTable.withState(box.id, initial: ScrollState()) {
            if isCross {
                $0.cross.offset = target
                $0.cross.glide = nil
                $0.cross.residue = 0
            } else {
                $0.offset = target
                $0.glide = nil
                $0.residue = 0
            }
            $0.lastScrollTime = lastTick
        }
        stateTable.scrollPhases?.wheel(box.id, phase: .none, momentum: .none, moves: true, at: lastTick)
        setNeedsRedraw()
        return (target - base, AccessibilityScrollStatus(offset: target, viewport: extent, content: content))
    }
}

/// A rectangle in doubles, the maths of one reveal.
private struct AXRect {
    var minX: Double, minY: Double, maxX: Double, maxY: Double

    init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    init(_ bounds: Bounds<Pixels>) {
        self.init(minX: Double(bounds.minX.value), minY: Double(bounds.minY.value),
                  maxX: Double(bounds.maxX.value), maxY: Double(bounds.maxY.value))
    }

    func lo(_ axis: ScrollAxis) -> Double { axis == .horizontal ? minX : minY }
    func hi(_ axis: ScrollAxis) -> Double { axis == .horizontal ? maxX : maxY }

    mutating func shift(_ axis: ScrollAxis, by amount: Double) {
        if axis == .horizontal {
            minX += amount
            maxX += amount
        } else {
            minY += amount
            maxY += amount
        }
    }

    func intersection(rect other: AXRect) -> AXRect {
        AXRect(minX: max(minX, other.minX), minY: max(minY, other.minY), maxX: min(maxX, other.maxX), maxY: min(maxY, other.maxY))
    }
}

private extension Hitbox {
    /// `rect` (window space) in the space this scroller's offsets and extents are in: through the effect's inverse.
    func mapToLocal(_ rect: AXRect) -> AXRect {
        let a = localPoint(Point(x: Pixels(Float(rect.minX)), y: Pixels(Float(rect.minY))))
        let b = localPoint(Point(x: Pixels(Float(rect.maxX)), y: Pixels(Float(rect.maxY))))
        return AXRect(minX: Double(min(a.x.value, b.x.value)), minY: Double(min(a.y.value, b.y.value)),
                      maxX: Double(max(a.x.value, b.x.value)), maxY: Double(max(a.y.value, b.y.value)))
    }

    /// How many layout points one window point is, along `axis` (1 outside every effect).
    func localPerWindow(_ axis: ScrollAxis) -> Double {
        let origin = localPoint(Point(x: Pixels(0), y: Pixels(0)))
        let unit = localPoint(axis == .horizontal ? Point(x: Pixels(1), y: Pixels(0)) : Point(x: Pixels(0), y: Pixels(1)))
        let value = axis == .horizontal ? Double(unit.x.value - origin.x.value) : Double(unit.y.value - origin.y.value)
        return abs(value) > 0.000_001 ? value : 1
    }
}
