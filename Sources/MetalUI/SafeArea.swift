import MetalUICore
import MetalUILayout

// Safe areas (ruling `UK-H`; probe `docs/probes/swiftui-ios-safe-area.swift`, arms `IOS-A1`..`A9`). The mechanism is in
// `Sources/MetalUILayout/SafeAreaLayout.swift`: one table of safe lines per layout tree, `nil` on a desktop frame.

/// The environment key the window stamps its safe-area insets into **only when they are not zero** (ruling `UK-H`).
/// A custom key, so the retained fingerprint gains no field and a frame no stored property; a desktop frame stamps
/// nothing and reads an empty dictionary.
struct SafeAreaWindowInsetsKey: EnvironmentKey { static let defaultValue: Edges<Pixels>? = nil }

extension EnvironmentValues {
    /// The window's non-zero safe-area insets, or `nil` (a desktop window, a window with no bars).
    var safeAreaWindowInsets: Edges<Pixels>? {
        get { self[SafeAreaWindowInsetsKey.self] }
        set { self[SafeAreaWindowInsetsKey.self] = newValue }
    }
}

/// The regions of the safe area a view can ignore — SwiftUI's `SafeAreaRegions`.
public struct SafeAreaRegions: OptionSet, Sendable, Hashable {
    /// The set's bits.
    public let rawValue: UInt
    /// A set from its bits.
    public init(rawValue: UInt) { self.rawValue = rawValue }

    /// The areas the system's bars and the device's shape cover (the status bar, the home indicator, a notch).
    public static let container = SafeAreaRegions(rawValue: 1 << 0)
    /// The area the software keyboard covers. **Accepted and without effect until iOS stage 2** (a divergence).
    public static let keyboard = SafeAreaRegions(rawValue: 1 << 1)
    /// Every region.
    public static let all: SafeAreaRegions = [.container, .keyboard]
}

/// A horizontal edge of a view — SwiftUI's `HorizontalEdge`: `.leading` or `.trailing`.
public enum HorizontalEdge: Sendable, Hashable {
    /// The leading edge.
    case leading
    /// The trailing edge.
    case trailing
}

private extension LayoutDirection {
    var isRightToLeft: Bool { self == .rightToLeft }
}

private extension Edge.Set {
    /// The physical edges (top, right, bottom, left) this set names under `rightToLeft`.
    func physical(rightToLeft: Bool) -> Edges<Bool> {
        Edges(top: contains(.top), right: contains(rightToLeft ? .leading : .trailing),
              bottom: contains(.bottom), left: contains(rightToLeft ? .trailing : .leading))
    }
}

private func points(_ insets: Edges<Pixels>) -> Edges<Double> {
    Edges(top: Double(insets.top.value), right: Double(insets.right.value),
          bottom: Double(insets.bottom.value), left: Double(insets.left.value))
}

/// One node's children combined into one: the node itself, or a vertical stack of them (a `ScrollView`'s rule).
@MainActor private func single(_ nodes: [ProposalNodeID], pass: inout LayoutPass) -> ProposalNodeID {
    nodes.count == 1 ? nodes[0] : pass.requestNativeLinearStack(children: nodes, axis: .vertical, spacing: nil)
}

/// The element behind `ignoresSafeArea` and `safeAreaPadding`: one layout node over its content (ruling `UK-H`).
struct SafeAreaScope<Content: ProposalElementGroup>: Element {
    enum Kind { case ignoring(Edge.Set), padding(EdgeInsets) }
    var kind: Kind
    var content: Content

    struct Layout {
        var node: LayoutNodeID
        var content: Content.GroupLayout
    }

    mutating func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        let rightToLeft = pass.frame.environmentTop.layoutDirection.isRightToLeft
        let node: ProposalNodeID
        switch kind {
        case .ignoring(let edges):
            // Nothing to ignore without window insets: the node is the content's own.
            if pass.frame.rootEnvironment.safeAreaWindowInsets == nil {
                node = single(children, pass: &pass)
            } else {
                node = pass.requestNativeLayout(IgnoringSafeAreaLayout(edges: edges.physical(rightToLeft: rightToLeft), rightToLeft: rightToLeft),
                                                children: [single(children, pass: &pass)])
            }
        case .padding(let insets):
            let physical = rightToLeft
                ? Edges(top: insets.top, right: insets.leading, bottom: insets.bottom, left: insets.trailing)
                : insets.edges
            node = pass.requestNativeLayout(SafeAreaPaddingLayout(insets: points(physical), rightToLeft: rightToLeft),
                                            children: [single(children, pass: &pass)])
        }
        return (node, Layout(node: node.layoutNodeID, content: contentLayout))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                           pass: inout PrepaintPass) -> Content.GroupPrepaint {
        content.prepaintGroup(layout: &layout.content, pass: &pass)
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                        prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
    }
}

extension SafeAreaScope: ProposalElement {}

/// The element behind `safeAreaInset(edge:)`: the content and the bar under one layout node (ruling `UK-H`).
struct SafeAreaInsetScope<Content: ProposalElementGroup, Bar: ProposalElementGroup>: Element {
    var side: SafeAreaInsetLayout.Side
    var crossFactor: Double
    var spacing: Pixels?
    var content: Content
    var bar: Bar

    struct Layout {
        var node: LayoutNodeID
        var content: Content.GroupLayout
        var bar: Bar.GroupLayout
    }

    mutating func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (contentNodes, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        let (barNodes, barLayout) = bar.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        let rightToLeft = pass.frame.environmentTop.layoutDirection.isRightToLeft
        var resolved = side
        var cross = crossFactor
        if rightToLeft {
            if side == .left { resolved = .right } else if side == .right { resolved = .left }
            if side == .top || side == .bottom { cross = 1 - crossFactor }
        }
        let layout = SafeAreaInsetLayout(side: resolved, crossFactor: cross, spacing: spacing.map { Double($0.value) },
                                       rightToLeft: rightToLeft)
        let node = pass.requestNativeLayout(layout, children: [single(contentNodes, pass: &pass), single(barNodes, pass: &pass)])
        return (node, Layout(node: node.layoutNodeID, content: contentLayout, bar: barLayout))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                           pass: inout PrepaintPass) -> (Content.GroupPrepaint, Bar.GroupPrepaint) {
        (content.prepaintGroup(layout: &layout.content, pass: &pass), bar.prepaintGroup(layout: &layout.bar, pass: &pass))
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                        prepaint: inout (Content.GroupPrepaint, Bar.GroupPrepaint), pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint.0, pass: &pass)
        bar.paintGroup(layout: &layout.bar, prepaint: &prepaint.1, pass: &pass)
    }
}

extension SafeAreaInsetScope: ProposalElement {}

extension ProposalElementGroup {
    /// Lets this view extend into the safe area — SwiftUI's `ignoresSafeArea(_:edges:)` (ruling `UK-H`, probe
    /// `IOS-A2`, `A8`). A view that touches an edge of the safe region is laid out into the part of the window the
    /// system's bars cover on the edges in `edges`: a flexible view fills it, a fixed one is placed against the edge it
    /// grew toward. The parent's layout never sees the growth (a sibling below stays where it was), and a view that
    /// does not touch the edge changes nothing. Without window insets (every desktop window) it does nothing. The
    /// regions other than `.container` are accepted and have no effect until iOS stage 2 (a divergence).
    public func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some ProposalElementGroup {
        SafeAreaScope(kind: .ignoring(regions.contains(.container) ? edges : []), content: self)
    }

    /// Insets the safe area of this view's content by `insets` — SwiftUI's `safeAreaPadding(_:)` (ruling `UK-H`, probe
    /// `IOS-A7`). The view is laid out inside the insets, and a scroller, an `ignoresSafeArea` or a background below
    /// treats them as part of the safe area.
    public func safeAreaPadding(_ insets: EdgeInsets) -> some ProposalElementGroup {
        SafeAreaScope(kind: .padding(insets), content: self)
    }

    /// Insets the safe area by `length` on the edges in `edges` — SwiftUI's `safeAreaPadding(_:_:)` (ruling `UK-H`). A `nil`
    /// length is "the system default spacing amount" in SwiftUI's documentation: 16 points here, the amount an iOS
    /// `padding()` takes.
    public func safeAreaPadding(_ edges: Edge.Set = .all, _ length: Pixels? = nil) -> some ProposalElementGroup {
        let amount = length ?? Pixels(16)
        return safeAreaPadding(EdgeInsets(top: edges.contains(.top) ? amount : 0, leading: edges.contains(.leading) ? amount : 0,
                                          bottom: edges.contains(.bottom) ? amount : 0,
                                          trailing: edges.contains(.trailing) ? amount : 0))
    }

    /// Insets the safe area by `length` on every edge — SwiftUI's `safeAreaPadding(_:)` (ruling `UK-H`).
    public func safeAreaPadding(_ length: Pixels) -> some ProposalElementGroup {
        safeAreaPadding(.all, Optional(length))
    }

    /// Places `content` on `edge` of the safe area and insets the safe area of this view by its size and `spacing` —
    /// SwiftUI's `safeAreaInset(edge:alignment:spacing:content:)` (ruling `UK-H`, probe `IOS-A6`). The bar is placed
    /// against the edge, this view takes the rest; `spacing` is 8 points when `nil`, as SwiftUI's default. A scroller
    /// inside continues to scroll under the bar.
    public func safeAreaInset<Bar: ProposalElementGroup>(
        edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: Pixels? = nil,
        @ProposalContentBuilder content: () -> Bar) -> some ProposalElementGroup {
        let factor: Double = switch alignment { case .leading: 0; case .center: 0.5; case .trailing: 1 }
        return SafeAreaInsetScope(side: edge == .top ? .top : .bottom, crossFactor: factor, spacing: spacing,
                                  content: self, bar: content())
    }

    /// The horizontal form of ``safeAreaInset(edge:alignment:spacing:content:)-(VerticalEdge,_,_,_)`` — SwiftUI's
    /// `safeAreaInset(edge: HorizontalEdge, alignment: VerticalAlignment, ...)` (ruling `UK-H`).
    public func safeAreaInset<Bar: ProposalElementGroup>(
        edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: Pixels? = nil,
        @ProposalContentBuilder content: () -> Bar) -> some ProposalElementGroup {
        let factor: Double = switch alignment { case .top: 0; case .bottom: 1; default: 0.5 }
        return SafeAreaInsetScope(side: edge == .leading ? .left : .right, crossFactor: factor, spacing: spacing,
                                  content: self, bar: content())
    }
}

extension Frame {
    /// Whether moving an occurrence by `shift` could change a depth it read (`UK-H`): its layout origin moves on an axis along which
    /// a **finite** safe line is in force for one of its top nodes. Lines are only ever inherited, shifted by a constant or set to
    /// minus infinity by a scroll viewport, so a line below the top nodes cannot make a depth change that the lines around them do not.
    /// A line on the window's own edge (portrait left 0 and right 420) never gives a depth (it is 0), so it does not count.
    /// **Content under a scroll viewport has no line on the scroll axis** (probe `IOS-A10`), and a scroll step moves the occurrence's
    /// offset, not its layout origin, so a wheel step never refuses. A tree with no table (a desktop frame) never refuses.
    func safeAreaRefusesMove(of topNodes: [LayoutNodeID], by shift: LayoutShift) -> Bool {
        guard let table = tree.safeAreaTable, shift.layoutX != 0 || shift.layoutY != 0 else { return false }
        let window = table.window
        for node in topNodes {
            guard let lines = tree.safeAreaLines(for: node) else { continue }
            if shift.layoutY != 0,
               (lines.top.isFinite && lines.top != window.y) || (lines.bottom.isFinite && lines.bottom != window.y + window.height) { return true }
            if shift.layoutX != 0,
               (lines.left.isFinite && lines.left != window.x) || (lines.right.isFinite && lines.right != window.x + window.width) { return true }
        }
        return false
    }
}

extension Decoration {
    /// Whether this decoration's fill may grow under the bars (ruling `UK-H`): a square, borderless plain fill with no glass and
    /// no hover or focus colour, SwiftUI's `background(_:)` and not `background(_:in:)` or `glassEffect`.
    var growsUnderBars: Bool {
        cornerRadius == Pixels(0) && border == nil && backgroundGlass == nil && hoverBackground == nil && focusBackground == nil
    }
}

extension Frame {
    /// The unsafe depth of `node` on each edge, as the leading/trailing insets SwiftUI reports; `nil` on a tree with
    /// no safe-area table (a desktop frame).
    func safeAreaInsets(of node: LayoutNodeID, rightToLeft: Bool) -> EdgeInsets? {
        let rect = tree.layout(node)
        guard let depths = tree.safeAreaDepths(of: node, bounds: rect) else { return nil }
        func value(_ d: Double) -> Pixels { Pixels(Float(d)) }
        return EdgeInsets(top: value(depths.top), leading: value(rightToLeft ? depths.right : depths.left),
                          bottom: value(depths.bottom), trailing: value(rightToLeft ? depths.left : depths.right))
    }

    /// A scroller's clip: its viewport grown by the unsafe depth on every edge it touches, so content scrolls under the
    /// bars (probe `IOS-A5`, `A6`, `A7b`); the viewport itself on a tree with no table (a desktop frame).
    func scrollClip(_ bounds: Bounds<Pixels>, viewport node: LayoutNodeID) -> Bounds<Pixels> {
        guard tree.safeAreaTable != nil else { return bounds }
        return grownForSafeArea(bounds, node: node)
    }

    /// A background layer's fill rect (probe `IOS-A4a`): `bounds` grown by the unsafe depth of the layer being painted;
    /// `bounds` itself on a tree with no table (one nil test on a desktop frame).
    func backgroundBounds(_ bounds: Bounds<Pixels>) -> Bounds<Pixels> {
        guard let table = tree.safeAreaTable, let node = table.paintNode else { return bounds }
        table.paintNode = nil   // consumed: the next background to ask has set its own
        return grownForSafeArea(bounds, node: node)
    }

    /// `bounds` grown by the unsafe depth of the layer at `node` on every edge (a shape-style `background`, probe
    /// `IOS-A4a`); `bounds` itself on a tree with no table.
    func grownForSafeArea(_ bounds: Bounds<Pixels>, node: LayoutNodeID) -> Bounds<Pixels> {
        let rect = LayoutRect(x: Double(bounds.origin.x.value), y: Double(bounds.origin.y.value),
                              width: Double(bounds.size.width.value), height: Double(bounds.size.height.value))
        guard let d = tree.safeAreaDepths(of: node, bounds: rect, growth: true), d.top + d.right + d.bottom + d.left > 0 else { return bounds }
        return Bounds(origin: Point(x: Pixels(Float(rect.x - d.left)), y: Pixels(Float(rect.y - d.top))),
                      size: Size(width: Pixels(Float(rect.width + d.left + d.right)),
                                 height: Pixels(Float(rect.height + d.top + d.bottom))))
    }
}
