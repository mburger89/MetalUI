import MetalUICore

// The safe-area layouts (ruling `UK-H`; `docs/superpowers/2026-12-05-ios-backend-decisions.md`).
//
// One idea carries them: the layout tree keeps, out of line, a **safe line per edge** for the subtree under a node, and
// a node *touches* an edge when its placed rect sits on that line. The unsafe depth of a node on an edge is the
// distance from the line to the window's edge if it touches, else 0. That one function answers
// `GeometryProxy.safeAreaInsets`, the growth of `ignoresSafeArea`, of a shape-style `background` and of a scroller's
// clip. The table is `nil` on every tree that places none of these layouts (every desktop frame).

/// Where the safe region's four edges lie, in root-absolute coordinates, for a node and everything below it.
package struct SafeAreaLines: Equatable {
    package var top: Double
    package var left: Double
    package var bottom: Double
    package var right: Double

    package init(top: Double, left: Double, bottom: Double, right: Double) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// The lines the layouts below recorded this frame, keyed by node index, and the window's rect.
package final class SafeAreaTable {
    /// The window's rect (root-absolute): the depths are measured to its edges.
    package let window: LayoutRect
    /// The lines for a node and its descendants, written when the node's parent layout is placed.
    package var lines: [Int: SafeAreaLines] = [:]
    /// The node of the layer being painted, set by the paint of a layered modifier so a background can ask for its growth.
    package var paintNode: LayoutNodeID?
    /// The keyboard's top edge, while it covers more than the container's bottom inset (`UT-H`); `nil` otherwise.
    package var keyboardTop: Double?
    /// The container's bottom line: the window's bottom edge less its bottom inset.
    package var containerBottom: Double

    package init(window: LayoutRect, keyboardTop: Double? = nil, containerBottom: Double? = nil) {
        self.window = window
        self.keyboardTop = keyboardTop
        self.containerBottom = containerBottom ?? window.y + window.height
    }
}

/// How close a node's edge must be to a line to touch it (points, inclusive: a bar 44.5 tall puts a line at x.5, which its content must touch).
private let safeAreaTolerance = 0.5

extension LayoutTree {
    /// The lines in force for `node`: the nearest recorded ancestor's (or its own). `nil` without a table.
    package func safeAreaLines(for node: LayoutNodeID) -> SafeAreaLines? {
        guard let table = safeAreaTable else { return nil }
        var index = node.index
        while true {
            if let lines = table.lines[index] { return lines }
            guard let parent = nativeParents[index] else { return nil }
            index = parent
        }
    }

    /// The unsafe depth on each edge for `node` placed at `bounds`: the distance from the safe line to the window's edge
    /// where the node's own edge touches the line, else 0. `nil` without a table, so a desktop caller does nothing.
    ///
    /// With `growth`, the answer is the distance from the node's **own edge** to the window's edge instead (the same edges
    /// touch): what a growing rect must add to reach the window exactly, whatever fraction the line has (a 44.5-point bar's).
    package func safeAreaDepths(of node: LayoutNodeID, bounds: LayoutRect, growth: Bool = false) -> Edges<Double>? {
        guard let table = safeAreaTable, let lines = safeAreaLines(for: node) else { return nil }
        let window = table.window
        func touches(_ edge: Double, _ line: Double) -> Bool { abs(edge - line) <= safeAreaTolerance }
        // **The edges are compared rounded** (`roundedRect`'s rule: each edge rounded, half away from zero), so the answer is
        // the same whether layout asks with the unrounded rect or paint with the stored, rounded one.
        let top = growth ? bounds.y : lines.top, left = growth ? bounds.x : lines.left
        let bottom = growth ? bounds.y + bounds.height : lines.bottom, right = growth ? bounds.x + bounds.width : lines.right
        return Edges(top: touches(bounds.y.rounded(), lines.top) ? max(0, top - window.y) : 0,
                     right: touches((bounds.x + bounds.width).rounded(), lines.right)
                         ? max(0, window.x + window.width - right) : 0,
                     bottom: touches((bounds.y + bounds.height).rounded(), lines.bottom)
                         ? max(0, window.y + window.height - bottom) : 0,
                     left: touches(bounds.x.rounded(), lines.left) ? max(0, left - window.x) : 0)
    }
}

extension PlacementSubviews {
    /// The node of the layout whose `placeSubviews` this is: the parent of its first subview.
    fileprivate var ownNode: LayoutNodeID? {
        guard let first = nodes.first, let parent = run.tree.nativeParents[first.index] else { return nil }
        return LayoutNodeID(generation: first.generation, index: parent)
    }

    /// What the layout's own node placed at `bounds` must grow by on each touched edge (`nil` without a table).
    package func ownSafeAreaGrowth(at bounds: LayoutRect) -> Edges<Double>? {
        guard let node = ownNode else { return nil }
        return run.tree.safeAreaDepths(of: node, bounds: bounds, growth: true)
    }

    /// The lines in force at the layout's own node (`nil` without a table).
    fileprivate var inheritedLines: SafeAreaLines? {
        guard let node = ownNode else { return nil }
        return run.tree.safeAreaLines(for: node)
    }

    /// Records the lines for subview `index` and everything below it.
    fileprivate func record(_ lines: SafeAreaLines, forSubview index: Int) {
        run.tree.safeAreaTable?.lines[nodes[index].index] = lines
    }

    fileprivate func installSafeAreaTable(window: LayoutRect, keyboardTop: Double?, containerBottom: Double) {
        run.tree.safeAreaTable = SafeAreaTable(window: window, keyboardTop: keyboardTop, containerBottom: containerBottom)
    }

    /// The keyboard's top and the container's bottom line, while the keyboard is up (`UT-H`); `nil` without one.
    fileprivate var keyboardLines: (top: Double, container: Double, window: Double)? {
        guard let table = run.tree.safeAreaTable, let top = table.keyboardTop else { return nil }
        return (top, table.containerBottom, table.window.y + table.window.height)
    }
}

/// The alignment whose factors are `horizontal` and `vertical` (each 0, 0.5 or 1).
private func alignment(horizontal: Double, vertical: Double) -> ProposalAlignment {
    switch (horizontal, vertical) {
    case (0, 0): .topLeading
    case (0.5, 0): .top
    case (1, 0): .topTrailing
    case (0, 0.5): .leading
    case (1, 0.5): .trailing
    case (0, 1): .bottomLeading
    case (0.5, 1): .bottom
    case (1, 1): .bottomTrailing
    default: .center
    }
}

/// Places `subview` at the **physical** `position` and `anchor`. A node registered under a right-to-left environment has its
/// children's rects reflected about its bounds by the engine (`LD-A`), so under `rightToLeft` the request is reflected first
/// and the engine's reflection puts the child where the layout meant (a layout computes in physical terms: its lines and
/// depths are physical, and its leading edge is read from the environment when it is built).
private func put(_ subview: PlacementSubview, at position: Point<Double>, anchor: ProposalAlignment, proposal: ProposedSize,
                 in bounds: LayoutRect, rightToLeft: Bool) {
    guard rightToLeft else {
        subview.place(at: position, anchor: anchor, proposal: proposal)
        return
    }
    subview.place(at: Point(x: 2 * bounds.x + bounds.width - position.x, y: position.y),
                  anchor: alignment(horizontal: 1 - anchor.horizontalFactor, vertical: anchor.verticalFactor),
                  proposal: proposal)
}

/// The window's root (ruling `UK-H`): fills a finite offer, places its one child inside the window's insets, centred at
/// its answer (probe `IOS-A3`), and installs the table with the safe region's lines. Wrapped around the root by
/// `Frame.computeRootLayout` only when the window has non-zero insets.
package struct SafeAreaRootLayout: ProposalLayout {
    package var insets: Edges<Double>   // top, right, bottom, left, in points
    /// Whether the node is registered under a right-to-left environment (`LD-A`).
    package var rightToLeft: Bool
    /// The software keyboard's height from the window's bottom edge; it takes the bottom of the safe region when it exceeds the
    /// bottom inset (`UT-H`, probe `IOS-P6`: the larger of the two, never their sum).
    package var keyboard: Double

    package init(insets: Edges<Double>, keyboard: Double = 0, rightToLeft: Bool = false) {
        self.insets = insets; self.keyboard = keyboard; self.rightToLeft = rightToLeft
    }

    private var bottom: Double { max(insets.bottom, keyboard) }
    private var horizontal: Double { insets.left + insets.right }
    private var vertical: Double { insets.top + bottom }

    package func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        func offered(_ value: Double?, _ taken: Double) -> Double? {
            guard let value, value.isFinite else { return value }
            return max(0, value - taken)
        }
        let childProposal = ProposedSize(width: offered(proposal.width, horizontal), height: offered(proposal.height, vertical))
        let child = subviews.first.map { $0.sizeThatFits(childProposal) }?.size ?? .zero
        func answer(_ value: Double?, _ own: Double, _ taken: Double) -> Double {
            if let value, value.isFinite, value > 0 { return value }
            return own + taken
        }
        return LayoutMeasurement(size: SizeD(width: answer(proposal.width, child.width, horizontal),
                                             height: answer(proposal.height, child.height, vertical)))
    }

    package func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        let safe = LayoutRect(x: bounds.x + insets.left, y: bounds.y + insets.top,
                              width: max(0, bounds.width - horizontal), height: max(0, bounds.height - vertical))
        subviews.installSafeAreaTable(window: bounds, keyboardTop: keyboard > insets.bottom ? bounds.y + bounds.height - keyboard : nil,
                                      containerBottom: bounds.y + bounds.height - insets.bottom)
        guard !subviews.isEmpty else { return }
        subviews.record(SafeAreaLines(top: safe.y, left: safe.x, bottom: safe.y + safe.height, right: safe.x + safe.width),
                        forSubview: 0)
        put(subviews[0], at: Point(x: safe.x + safe.width / 2, y: safe.y + safe.height / 2), anchor: .center,
            proposal: ProposedSize(width: safe.width, height: safe.height), in: bounds, rightToLeft: rightToLeft)
    }
}

/// `ignoresSafeArea(_:edges:)` (ruling `UK-H`, probe `IOS-A2`, `A8`): the answer is the child's, so the parent never
/// sees growth; at placement the node's rect grows by its unsafe depth on the named edges, and the child is measured
/// at the grown size and placed at the grown rect, anchored toward the side it grew (`A8c`, `A8d`).
package struct IgnoringSafeAreaLayout: ProposalLayout {
    /// The physical edges that are ignored: top, right, bottom, left.
    package var edges: Edges<Bool>
    /// Whether the container region (the bars and the device's shape) and the keyboard region are ignored (`UT-H`).
    package var container: Bool
    package var keyboard: Bool
    /// Whether the node is registered under a right-to-left environment (`LD-A`).
    package var rightToLeft: Bool

    package init(edges: Edges<Bool>, container: Bool = true, keyboard: Bool = true, rightToLeft: Bool = false) {
        self.edges = edges; self.container = container; self.keyboard = keyboard; self.rightToLeft = rightToLeft
    }

    package func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        subviews.first.map { $0.sizeThatFits(proposal) } ?? LayoutMeasurement(size: .zero)
    }

    package func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard !subviews.isEmpty else { return }
        guard let depths = subviews.ownSafeAreaGrowth(at: bounds) else {
            put(subviews[0], at: Point(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2),
                anchor: .center, proposal: proposal, in: bounds, rightToLeft: rightToLeft)
            return
        }
        let top = edges.top && container ? depths.top : 0
        var bottom = 0.0
        let left = edges.left && container ? depths.left : 0, right = edges.right && container ? depths.right : 0
        var childLines: SafeAreaLines?
        if edges.bottom, depths.bottom > 0 {
            if let lines = subviews.keyboardLines {
                // The keyboard is up and the node sits on the safe line: it grows to the line of the region it ignores (probe `IOS-P6`).
                let target = keyboard ? (container ? lines.window : lines.container) : lines.top
                bottom = max(0, target - (bounds.y + bounds.height))
                if keyboard, var inherited = subviews.inheritedLines {
                    inherited.bottom = target
                    childLines = inherited
                }
            } else if container {
                bottom = depths.bottom
            }
        }
        if let childLines { subviews.record(childLines, forSubview: 0) }
        guard top + bottom + left + right > 0 else {
            put(subviews[0], at: Point(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2),
                anchor: .center, proposal: proposal, in: bounds, rightToLeft: rightToLeft)
            return
        }
        let grown = LayoutRect(x: bounds.x - left, y: bounds.y - top,
                               width: bounds.width + left + right, height: bounds.height + top + bottom)
        let h: Double = left > 0 && right == 0 ? 0 : (right > 0 && left == 0 ? 1 : 0.5)
        let v: Double = top > 0 && bottom == 0 ? 0 : (bottom > 0 && top == 0 ? 1 : 0.5)
        put(subviews[0], at: Point(x: grown.x + grown.width * h, y: grown.y + grown.height * v),
            anchor: alignment(horizontal: h, vertical: v),
            proposal: ProposedSize(width: grown.width, height: grown.height), in: bounds, rightToLeft: rightToLeft)
    }
}

/// `safeAreaPadding` (ruling `UK-H`, probe `IOS-A7`): insets the layout by `insets` and moves the safe lines of its
/// child inward by the same amounts.
package struct SafeAreaPaddingLayout: ProposalLayout {
    package var insets: Edges<Double>   // top, right, bottom, left
    /// Whether the node is registered under a right-to-left environment (`LD-A`).
    package var rightToLeft: Bool

    package init(insets: Edges<Double>, rightToLeft: Bool = false) { self.insets = insets; self.rightToLeft = rightToLeft }

    package func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        func taken(_ value: Double?, _ by: Double) -> Double? {
            guard let value, value.isFinite else { return value }
            return max(0, value - by)
        }
        let horizontal = insets.left + insets.right, vertical = insets.top + insets.bottom
        let child = subviews.first.map {
            $0.sizeThatFits(ProposedSize(width: taken(proposal.width, horizontal), height: taken(proposal.height, vertical)))
        }?.size ?? .zero
        return LayoutMeasurement(size: SizeD(width: child.width + horizontal, height: child.height + vertical))
    }

    package func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard !subviews.isEmpty else { return }
        let inner = LayoutRect(x: bounds.x + insets.left, y: bounds.y + insets.top,
                               width: max(0, bounds.width - insets.left - insets.right),
                               height: max(0, bounds.height - insets.top - insets.bottom))
        if let lines = subviews.inheritedLines {
            subviews.record(SafeAreaLines(top: lines.top + insets.top, left: lines.left + insets.left,
                                          bottom: lines.bottom - insets.bottom, right: lines.right - insets.right),
                            forSubview: 0)
        }
        put(subviews[0], at: Point(x: inner.x, y: inner.y), anchor: .topLeading,
            proposal: ProposedSize(width: inner.width, height: inner.height), in: bounds, rightToLeft: rightToLeft)
    }
}

/// `safeAreaInset(edge:alignment:spacing:content:)` (ruling `UK-H`, probe `IOS-A6`): children are the content and the
/// bar. The bar sits flush on `edge`; the content takes the rest less `spacing` (8 by default, `A6`), and its safe line
/// on that edge moves inward by the bar and the spacing.
package struct SafeAreaInsetLayout: ProposalLayout {
    package enum Side: Sendable { case top, bottom, left, right }
    package var side: Side
    /// Where the bar sits along the edge, 0 leading to 1 trailing (the centre by default).
    package var crossFactor: Double
    package var spacing: Double?
    /// Whether the node is registered under a right-to-left environment (`LD-A`).
    package var rightToLeft: Bool

    package init(side: Side, crossFactor: Double = 0.5, spacing: Double? = nil, rightToLeft: Bool = false) {
        self.side = side
        self.crossFactor = crossFactor
        self.spacing = spacing
        self.rightToLeft = rightToLeft
    }

    private var isVertical: Bool { side == .top || side == .bottom }
    private var gap: Double { spacing ?? 8 }

    package func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        guard subviews.count == 2 else { return LayoutMeasurement(size: .zero) }
        let cross = isVertical ? proposal.width : proposal.height
        let along = isVertical ? proposal.height : proposal.width
        let barProposal = isVertical ? ProposedSize(width: cross, height: nil) : ProposedSize(width: nil, height: cross)
        let bar = subviews[1].sizeThatFits(barProposal).size
        let barAlong = isVertical ? bar.height : bar.width
        let used = barAlong + gap
        var contentAlong = along
        if let value = along, value.isFinite { contentAlong = max(0, value - used) }
        let contentProposal = isVertical ? ProposedSize(width: cross, height: contentAlong)
                                         : ProposedSize(width: contentAlong, height: cross)
        let content = subviews[0].sizeThatFits(contentProposal).size
        if isVertical {
            return LayoutMeasurement(size: SizeD(width: max(content.width, bar.width), height: content.height + used))
        }
        return LayoutMeasurement(size: SizeD(width: content.width + used, height: max(content.height, bar.height)))
    }

    package func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard subviews.count == 2 else { return }
        let crossExtent = isVertical ? bounds.width : bounds.height
        let barProposal = isVertical ? ProposedSize(width: crossExtent, height: nil) : ProposedSize(width: nil, height: crossExtent)
        let bar = subviews[1].sizeThatFits(barProposal).size
        let barAlong = isVertical ? bar.height : bar.width
        let used = barAlong + gap
        let barCross = isVertical ? bar.width : bar.height
        let barOffset = (crossExtent - barCross) * crossFactor
        var content = bounds
        switch side {
        case .top:
            put(subviews[1], at: Point(x: bounds.x + barOffset, y: bounds.y), anchor: .topLeading,
                proposal: ProposedSize(width: crossExtent, height: nil), in: bounds, rightToLeft: rightToLeft)
            content = LayoutRect(x: bounds.x, y: bounds.y + used, width: bounds.width, height: max(0, bounds.height - used))
        case .bottom:
            put(subviews[1], at: Point(x: bounds.x + barOffset, y: bounds.y + bounds.height), anchor: .bottomLeading,
                proposal: ProposedSize(width: crossExtent, height: nil), in: bounds, rightToLeft: rightToLeft)
            content = LayoutRect(x: bounds.x, y: bounds.y, width: bounds.width, height: max(0, bounds.height - used))
        case .left:
            put(subviews[1], at: Point(x: bounds.x, y: bounds.y + barOffset), anchor: .topLeading,
                proposal: ProposedSize(width: nil, height: crossExtent), in: bounds, rightToLeft: rightToLeft)
            content = LayoutRect(x: bounds.x + used, y: bounds.y, width: max(0, bounds.width - used), height: bounds.height)
        case .right:
            put(subviews[1], at: Point(x: bounds.x + bounds.width, y: bounds.y + barOffset), anchor: .topTrailing,
                proposal: ProposedSize(width: nil, height: crossExtent), in: bounds, rightToLeft: rightToLeft)
            content = LayoutRect(x: bounds.x, y: bounds.y, width: max(0, bounds.width - used), height: bounds.height)
        }
        if var lines = subviews.inheritedLines {
            subviews.record(lines, forSubview: 1)   // the bar keeps the lines it was given
            switch side {
            case .top: lines.top += used
            case .bottom: lines.bottom -= used
            case .left: lines.left += used
            case .right: lines.right -= used
            }
            subviews.record(lines, forSubview: 0)
        }
        put(subviews[0], at: Point(x: content.x + content.width / 2, y: content.y + content.height / 2), anchor: .center,
            proposal: ProposedSize(width: content.width, height: content.height), in: bounds, rightToLeft: rightToLeft)
    }
}
