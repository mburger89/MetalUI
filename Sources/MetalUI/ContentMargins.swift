import MetalUICore

/// Where a content margin applies — SwiftUI's `ContentMarginPlacement` (`CMG-A`).
///
/// `.scrollContent` insets the scrolled content inside the scroll area (the content still draws and scrolls under the
/// margin region: nothing clips there); `.scrollIndicators` insets only the scroll indicators; `.automatic` is
/// both, which is what a scroll view does with a margin it was not told a placement for (`CMG-A`).
public struct ContentMarginPlacement: Sendable, Hashable {
    enum Kind: Sendable, Hashable { case automatic, scrollContent, scrollIndicators }
    let kind: Kind

    /// The automatic placement: a scroll view applies it to its content and its indicators.
    public static let automatic = ContentMarginPlacement(kind: .automatic)
    /// The scroll content placement: the content is inset, the indicators stay at the edge.
    public static let scrollContent = ContentMarginPlacement(kind: .scrollContent)
    /// The scroll indicators placement: only the indicators are inset.
    public static let scrollIndicators = ContentMarginPlacement(kind: .scrollIndicators)
}

/// The scroller level each edge of the two placements was last written at (`CMG-H`), four bits an edge in one word: the
/// scroll content's top, leading, bottom, trailing in bits 0..15 and the indicators' in 16..31. Level 15 is "pending": a write
/// not yet given the level of the scope that applied it. (A word, not eight bytes: a bigger `ContentMargins` moved
/// `theRedoneWorkFieldsAddNothingToAnIdleFrame`.) Nesting deeper than 14 scrollers reads as 14.
struct EdgeStamps: Equatable, Sendable {
    static let pending: UInt32 = 15
    private var bits: UInt32 = 0

    private static func shift(_ edge: Int, _ placement: Int) -> UInt32 { UInt32(placement * 16 + edge * 4) }

    subscript(edge: Int, placement: Int) -> UInt32 {
        get { (bits >> Self.shift(edge, placement)) & 15 }
        set {
            let shift = Self.shift(edge, placement)
            bits = (bits & ~(15 << shift)) | ((newValue & 15) << shift)
        }
    }

    /// `insets` with each edge not stamped `level` for `placement` zeroed.
    static func keeping(_ insets: EdgeInsets, _ stamps: EdgeStamps, placement: Int, level: UInt32) -> EdgeInsets {
        var kept = insets
        if stamps[0, placement] != level { kept.top = Pixels(0) }
        if stamps[1, placement] != level { kept.leading = Pixels(0) }
        if stamps[2, placement] != level { kept.bottom = Pixels(0) }
        if stamps[3, placement] != level { kept.trailing = Pixels(0) }
        return kept
    }

    /// A nibble of 15 anywhere: a bit trick over the word (no loop, no range: an iterator allocated in a debug build).
    var hasPending: Bool {
        let both = bits & (bits >> 1) & (bits >> 2) & (bits >> 3)   // bit 4k set when nibble k is 15
        return both & 0x1111_1111 != 0
    }

    mutating func settle(at level: UInt32) {
        var slot: UInt32 = 0
        let level = min(level, 14)
        while slot < 32 {
            if (bits >> slot) & 15 == Self.pending { bits = (bits & ~(15 << slot)) | (level << slot) }
            slot += 4
        }
    }
}

/// What `contentMargins` writes into the environment: one inset per edge for each placement (`CMG-A`). Internal.
struct ContentMargins: Equatable, Sendable {
    var scrollContent = EdgeInsets()
    var scrollIndicators = EdgeInsets()
    /// Which scroller level wrote each edge (`CMG-H`): a scroller reads the edges written at its own level only.
    var stamps = EdgeStamps()

    /// Whether every inset of both placements is zero (the unset state: a scroller then does what it always did).
    var isZero: Bool { scrollContent == EdgeInsets() && scrollIndicators == EdgeInsets() }

    /// Writes `insets` on the edges in `edges` for `placement`; the other edges keep what they hold (`CMG-B`).
    mutating func write(_ edges: Edge.Set, _ insets: EdgeInsets, for placement: ContentMarginPlacement) {
        func merged(_ old: EdgeInsets) -> EdgeInsets {
            var new = old
            if edges.contains(.top) { new.top = insets.top }
            if edges.contains(.leading) { new.leading = insets.leading }
            if edges.contains(.bottom) { new.bottom = insets.bottom }
            if edges.contains(.trailing) { new.trailing = insets.trailing }
            return new
        }
        func stamp(_ placement: Int) {
            if edges.contains(.top) { stamps[0, placement] = EdgeStamps.pending }
            if edges.contains(.leading) { stamps[1, placement] = EdgeStamps.pending }
            if edges.contains(.bottom) { stamps[2, placement] = EdgeStamps.pending }
            if edges.contains(.trailing) { stamps[3, placement] = EdgeStamps.pending }
        }
        switch placement.kind {
        case .automatic:
            scrollContent = merged(scrollContent); scrollIndicators = merged(scrollIndicators); stamp(0); stamp(1)
        case .scrollContent: scrollContent = merged(scrollContent); stamp(0)
        case .scrollIndicators: scrollIndicators = merged(scrollIndicators); stamp(1)
        }
    }

    /// Whether a write is waiting for the scope that applied it to give it its scroller level.
    var hasPendingStamp: Bool { stamps.hasPending }

    /// Gives every edge written by the transform just applied the scroller `level` the scope runs at (`CMG-H`).
    mutating func settleStamps(at level: UInt8) { stamps.settle(at: UInt32(level)) }

    /// The margins a scroller at `level` reads: an edge written at another level is zero (`CMG-H`).
    func visible(at level: UInt8) -> ContentMargins {
        let level = min(UInt32(level), 14)
        var out = self
        out.scrollContent = EdgeStamps.keeping(scrollContent, stamps, placement: 0, level: level)
        out.scrollIndicators = EdgeStamps.keeping(scrollIndicators, stamps, placement: 1, level: level)
        return out
    }
}

extension EdgeInsets {
    /// The start and end insets along `axis`, logical (leading-based) along a horizontal one.
    func along(_ axis: ScrollAxis) -> (start: Double, end: Double) {
        axis == .vertical ? (Double(top.value), Double(bottom.value)) : (Double(leading.value), Double(trailing.value))
    }
}

extension EdgeInsets {
    /// The margin on the side a thumb of a scroller along `axis` sits on, across that axis (`CMG-G`): `trailing` for a
    /// vertical scroller's thumb, `bottom` for a horizontal one's.
    func across(_ axis: ScrollAxis) -> Double {
        axis == .vertical ? Double(trailing.value) : Double(bottom.value)
    }
}

extension ElementGroup {
    /// Insets the content of the scrollable views below, and their indicators, by `insets` on `edges` —
    /// SwiftUI's `contentMargins(_:_:for:)` (macOS 14, `CMG-A`). A `ScrollView`, a `ProposalScrollView`, a `List`
    /// (inside its scroller) and a `CodeView` read it: at offset 0 the first content starts at the leading margin, at the
    /// end the last content ends before the trailing one, and the content scrolls and draws **under** the margin
    /// region (a floating bar over a scroller). Margins add to the content's own padding. `scrollTo`, a
    /// `scrollPosition(id:)` anchor and a `defaultScrollAnchor` measure against the viewport minus the margins
    /// (`CMG-D`). A modifier of a placement overrides one above it, per edge (`CMG-B`). A scroller nested in another
    /// scroller's content reads none of the outer's margins, only ones written on it or between the two (`CMG-H`). No safe
    /// area is involved (`PB-A`).
    public func contentMargins(_ edges: Edge.Set = .all, _ insets: EdgeInsets,
                               for placement: ContentMarginPlacement = .automatic) -> EnvironmentScope<Self> {
        transformEnvironment(\.contentMargins) { $0.write(edges, insets, for: placement) }
    }

    /// The same `length` on each edge in `edges` for `placement`, SwiftUI's `contentMargins(_:_:for:)` with a length;
    /// `nil` writes zero there (SwiftUI's "the default": no safe area exists to fall back on, `CMG-B`).
    public func contentMargins(_ edges: Edge.Set = .all, _ length: Pixels?,
                               for placement: ContentMarginPlacement = .automatic) -> EnvironmentScope<Self> {
        let value = length ?? Pixels(0)
        return contentMargins(edges, EdgeInsets(top: value, leading: value, bottom: value, trailing: value), for: placement)
    }

    /// `length` on all four edges for `placement` — SwiftUI's `contentMargins(_:for:)`.
    public func contentMargins(_ length: Pixels, for placement: ContentMarginPlacement = .automatic)
        -> EnvironmentScope<Self> {
        contentMargins(.all, length, for: placement)
    }
}

extension Frame {
    /// `content` wrapped in a native padding node of the environment's scroll-content margins (`CMG-A`), or `content`
    /// itself, no node added, when none is set — so a scroller without margins lays out exactly as it always did.
    /// The scroller's content node IS this one: its origin and size include the margins, so the clamp, the
    /// lazy windows, hit-testing and the anchors all measure the same extent.
    func paddedForContentMargins(_ content: LayoutNodeID) -> LayoutNodeID {
        let margins = contentMarginsInEffect.scrollContent
        guard margins != EdgeInsets() else { return content }
        return requestNativePadding(child: content, insets: Edges(
            top: Double(margins.top.value), right: Double(margins.trailing.value),
            bottom: Double(margins.bottom.value), left: Double(margins.leading.value)))
    }
}
