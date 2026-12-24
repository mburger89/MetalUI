import MetalUICore
import MetalUILayout

/// The axis a scroll view scrolls along.
public enum ScrollAxis: Sendable, Equatable { case vertical, horizontal }

/// Whether `ScrollView` and `ProposalScrollView` paint their fading overlay
/// indicator.
///
/// **SwiftUI's four cases, each with SwiftUI's measured macOS answer** (plan
/// task 10, part 1, ruling `DD-H`, probe I0–I5): on overlay scrollers SwiftUI
/// leaves the `NSScrollView` identical under `.automatic` and `.visible`, and
/// removes the scroller under `.hidden`, `.never` and `showsIndicators: false`
/// alike — so `.visible` paints as `.automatic` and `.never` as `.hidden`.
/// This supersedes the `EP-5` note that narrowed the enum to two cases ("a
/// third case would be inert"): the new cases are SwiftUI's spellings with
/// SwiftUI's answers, not stored-but-unread state. Whether the "always show
/// scroll bars" system setting separates them is unmeasured, and MetalUI reads
/// no such setting.
public enum ScrollIndicatorVisibility: Sendable, Equatable {
    /// The thumb appears while scrolling and fades out afterward. The default.
    case automatic
    /// As `.automatic` on macOS's overlay scrollers (probe I1, I2).
    case visible
    /// No indicator is ever painted, and no frame is ever requested to fade
    /// one — `ScrollChrome.paintIndicator` returns before either happens.
    case hidden
    /// As `.hidden` (probe I3–I5).
    case never
}

/// Cross-frame scroll position, in logical points along the scroll axis.
public struct ScrollState: Sendable {
    /// How far the content is scrolled, in points from its start.
    public var offset: Double = 0

    /// What input added to the raw offset that the device-pixel grid did not take (`DSA-J`): `offset + residue` is
    /// the raw position, `offset` the one presented. A slow scroll of repeated sub-pixel deltas accumulates here
    /// until it makes a pixel; any programmatic position (a `scrollTo`, an anchor, the clamp at an end) resets it.
    var residue = 0.0

    /// The most recent scroll's instant, on the same clock as
    /// `PaintPass.timestamp` (both trace to `mach_absolute_time`) but sourced
    /// from the input event itself rather than the display link's last tick.
    /// Drives the overlay indicator's fade in `ScrollView.paint`: opaque while
    /// `timestamp - lastScrollTime` is small, ramping to invisible after.
    /// `Window.applyScroll` is the sole writer, stamping it from
    /// `ScrollEvent.timestamp` at the moment a wheel event lands — not from
    /// the display link's `lastTick`, which holds the *target* presentation
    /// instant for whichever frame is currently being built (spec §4.4) and
    /// goes stale for as long as the link is paused while idle.
    ///
    /// **Defaults to `-.infinity`, meaning "never scrolled" — not `0`.**
    /// `Window.lastTick` is also 0 until the display link first fires, and
    /// `App.openWindow` draws one frame before that happens, so a `0` default
    /// made that frame's `age` exactly 0: every scrollable `ScrollView` painted
    /// its thumb at full strength on the window's first frame and requested
    /// another one. With `-.infinity`, any finite `timestamp` gives
    /// `age == +.infinity`, the ramp gives `max(0, -.infinity) == 0` rather
    /// than NaN, and `ScrollChrome.paintIndicator`'s `guard alpha > 0` returns before
    /// `noteActiveAnimation()` (`HT-Z` item 1). The init's parameter default is the one
    /// `ScrollState()` actually reaches, so it carries the same value.
    /// Pinned by `aNeverScrolledScrollViewPaintsNoIndicatorOnTheWindowsPreTickFirstFrame`.
    public var lastScrollTime: Double = -.infinity

    /// The viewport's extent along the scroll axis, as of the last `prepaint`
    /// — written by `ScrollChrome.resolvedOffset`'s `PrepaintPass` overload from the same
    /// `bounds` it clamps against. `requestLayout` reads this back **next**
    /// frame to publish `LayoutPass.scrollContext`: it is pure layout output,
    /// so the only way to have it during layout is to have stored it a frame
    /// earlier. Zero until the first `prepaint` ever runs for this element.
    public var viewportExtent: Double = 0

    /// An animated `scrollTo` in flight (`SP-F`): `nil` at rest. Evaluated by `ScrollChrome.currentOffset`
    /// in all three phases against the frame's one timestamp, so layout, prepaint and paint agree.
    var glide: ScrollGlide?

    /// What a `defaultScrollAnchor` remembers between frames (`DSA-D`); untouched for a scroller with none.
    var anchor = ScrollAnchorMemory()

    /// The horizontal axis of a two-axis scroller (`XS-C`): its offset, viewport extent, glide and anchor memory. The fields
    /// above are the PRIMARY axis, which is vertical for a two-axis scroller; a one-axis scroller never touches this.
    var cross = ScrollAxisSlot()

    /// What the pointer is doing to this scroller's thumb (record 455, `XS-Y`): written only at input time, on a transition (the
    /// strip entered or left, a press, a release), so a pointer moving inside the strip writes nothing.
    var thumb = ScrollThumbPhase.idle

    /// What a press reads of the indicator's margins and visibility (`XS-Z`): written by prepaint's compared write from the
    /// resolved chrome, so it changes only when a modifier or a margin does.
    var indicator = ScrollIndicatorFacts()

    /// A scroll state; every field defaults to an unscrolled, unmeasured view.
    public init(offset: Double = 0, lastScrollTime: Double = -.infinity, viewportExtent: Double = 0) {
        self.offset = offset
        self.lastScrollTime = lastScrollTime
        self.viewportExtent = viewportExtent
    }
}

/// What a two-axis scroller stores for its horizontal axis (`XS-C`): the four per-axis fields of `ScrollState`
/// (`lastScrollTime` stays shared, one stamp lights both thumbs).
struct ScrollAxisSlot: Sendable, Equatable {
    var offset = 0.0
    var residue = 0.0
    var viewportExtent = 0.0
    var glide: ScrollGlide?
    var anchor = ScrollAnchorMemory()
}

/// A `scrollTo` made under `withAnimation`, running (`SP-F`, `AN-` family): the offset moves from `from` to `to`
/// along `animation` from `start`, on the frame clock (`Frame.timestamp`), with no per-frame state write but
/// the prepaint's compared one.
struct ScrollGlide: Sendable, Equatable {
    var from: Double
    var to: Double
    var start: Double
    var animation: Animation

    /// The offset `elapsed` seconds in, and whether the glide has landed.
    func value(at now: Double) -> (offset: Double, finished: Bool) {
        let result = animation.value(at: max(0, now - start), from: from, to: to, initialVelocity: 0)
        return (result.isFinished ? to : result.value, result.isFinished)
    }
}

/// The ambient value a `ScrollView` publishes to its descendants during
/// `requestLayout`, read back through `LayoutPass.scrollContext`. Named
/// rather than left as the bare tuple it started as — the same shape
/// `clipStack`'s entries have on `Frame`, except that tuple is `private` and
/// never crosses `MetalUI`'s own boundary, where this one is `public` and
/// was showing up spelled out at five call sites across `Frame` and
/// `LayoutPass`.
///
/// **Both fields answer a different question than `ScrollState`'s own.**
/// `offset` here is the CURRENT raw stored value — unclamped, because
/// clamping needs the content node's laid-out size, which does not exist
/// during layout (see `ScrollView.requestLayout`). `viewportExtent` is ONE
/// FRAME STALE, copied from `ScrollState.viewportExtent`, which only
/// `ScrollChrome.resolvedOffset`'s `PrepaintPass` overload ever writes.
public struct ScrollContext: Sendable {
    /// The enclosing scroller's offset this frame.
    public var offset: Double
    /// The scroller's viewport extent along its axis, one frame stale.
    public var viewportExtent: Double

    /// Which axis the two numbers above are measured along — so a reader can
    /// tell an offset it can use from one it cannot.
    ///
    /// **Carried from the start and read by nothing until the whole-branch
    /// review** (ruling MP-M), which is how `List` came to window a column of
    /// rows against a horizontal distance and a viewport *width*. `List` now
    /// declines to window at all unless this is `.vertical`; a publisher must
    /// therefore set it truthfully rather than defaulting it, and there is no
    /// default for exactly that reason.
    public var axis: ScrollAxis

    /// Whether the scroller is pinned to the END of its content this frame (a `defaultScrollAnchor` at the
    /// trailing edge, `DSA-C`): a windowing reader (a lazy container, a `List`) then windows around the end of
    /// its own extent instead of around `offset`, which is the end of LAST frame's content.
    var followsEnd = false

    /// Set in place by a lazy container while it builds its units and absent everywhere else (`LZ-AB`): a lazy container inside a
    /// lazy unit reads that it is nested, and where the viewport's top is in the scroller's content. Part of `==`, so a graft that
    /// read a nested window is not replayed over a moved one (verify mode trapped `writeMissed` with it left out). Stored as a flag and a
    /// `Float` in the padding after `followsEnd`, so the context is no larger than it was (a larger one cost allocations: the
    /// journal's arrays of it grow sooner).
    private var nestedInLazyUnit = false
    /// Whether a windowing reader keeps the row on top even with the scroller at its top (`LZ-AC`): the scroller's
    /// `scrollPosition(id:)` binding holds an id, or it is at an end a `defaultScrollAnchor` anchors. In the same
    /// padding as the nest, so the context is no larger.
    var holdsRowAtTop = false
    private var nestedValue: Float = 0

    var nest: ScrollNest? {
        get { nestedInLazyUnit ? ScrollNest(value: Double(nestedValue)) : nil }
        set {
            nestedInLazyUnit = newValue != nil
            nestedValue = Float(newValue?.value ?? 0)
        }
    }

    /// The horizontal axis of a two-axis scroller (`XS-H`); `nil` for a one-axis one. `axis` and the fields above are the
    /// primary axis, which is vertical for a two-axis scroller.
    var cross: ScrollAxisContext?

    /// The context along `axis`, or `nil` when the scroller does not scroll that way (`XS-H`): `self` along its own axis, the
    /// horizontal slot of a two-axis scroller along `.horizontal`. A lazy container windows against `along(its axis)`, so
    /// a `LazyVStack` and a `LazyHStack` inside one two-axis scroller each follow their own axis.
    func along(_ other: ScrollAxis) -> ScrollContext? {
        if other == axis { return self }
        guard other == .horizontal, let cross else { return nil }
        var horizontal = ScrollContext(offset: cross.offset, viewportExtent: cross.viewportExtent, axis: .horizontal)
        horizontal.followsEnd = cross.followsEnd
        horizontal.holdsRowAtTop = cross.holdsRowAtTop
        return horizontal
    }

    /// The offset a windowing reader clamps into its own extent: `offset`, or past every extent when the
    /// scroller follows its end.
    var windowOffset: Double { followsEnd ? Double.greatestFiniteMagnitude : offset }

    /// A scroll context for a scroller along `axis`.
    public init(offset: Double, viewportExtent: Double, axis: ScrollAxis) {
        self.offset = offset
        self.viewportExtent = viewportExtent
        self.axis = axis
    }
}

extension ScrollContext: Equatable {
    /// Equal when the scroller's own numbers and the nest are: a graft that read a nested window replays only while it is the same.
    public static func == (a: ScrollContext, b: ScrollContext) -> Bool {
        a.offset == b.offset && a.viewportExtent == b.viewportExtent && a.axis == b.axis && a.followsEnd == b.followsEnd && a.holdsRowAtTop == b.holdsRowAtTop
            && a.cross == b.cross && a.nest == b.nest
    }
}

/// What a lazy container inside a lazy unit is told by the container around it (`LZ-AB`): where the scroller's viewport top is in
/// that unit, in points from the unit's start (negative when the unit starts below the viewport's top). The enclosing container
/// computes it from its own index, so it is as good as that index's estimates.
struct ScrollNest: Sendable, Equatable {
    var value: Double
}

/// The horizontal slot of a two-axis scroller's `ScrollContext` (`XS-H`).
struct ScrollAxisContext: Sendable, Equatable {
    var offset: Double
    var viewportExtent: Double
    var followsEnd: Bool
    /// `ScrollContext.holdsRowAtTop` for this axis (`LZ-AC`).
    var holdsRowAtTop = false
}

/// A clipped, scrollable viewport over content taller (or wider) than itself.
///
/// **SwiftUI's shape, not CSS's** (ruling EP-5): `ScrollView { … }` rather than
/// `Box.overflow(.scroll)`. (It wrote an inert `Style.overflow` until stage 10
/// deleted the field, `LR-FM` item 1.)
///
/// **Two layout nodes**: a content node — stage 2's container lowering, so its
/// children's stretch, grow, margins, gaps and `justifyContent` lower as under
/// any other container — inside the kernel's scroll viewport, which answers its
/// proposal on the scrolling axis and its content's answer on the other and
/// places the content at its own answer (`CN-M`, `CN-F`, ruling `LR-BC`). See
/// `loweredLayout(_:children:inner:pass:)`.
///
/// **History.** Until stage 9 (`LR-FC`) a legacy branch registered the same two
/// nodes on the CSS flex engine, where the content node overflowed by CSS
/// Sizing §4.5's automatic minimum and needed `flexShrink: 0` to stop the freeze
/// loop shrinking text content from max-content towards min-content (measured:
/// 507.8 against 200 in a 200-point horizontal viewport). The kernel viewport
/// has no freeze loop; `aScrollViewOfTextDoesNotShrinkItsContentToTheViewport`
/// (`ScrollViewTests.swift`) still pins the answer; the measurements are in
/// this doc's git history (before `LR-FC`).
///
/// **Scroll position is `StateTable` state, so it follows the conditional
/// rules** (plan task 8): a `ScrollView` inside an `if` that goes false and
/// comes back returns at offset 0 (`ID-C` resets content an evaluated
/// conditional removes), and no trailing sibling inherits its offset (`ID-B`:
/// an `if` takes one slot whether or not it has content). Until then the offset
/// was handed to the trailing sibling and naming that sibling was the remedy.
public struct ScrollView<Content: ElementGroup>: Element {
    /// The axes the content scrolls along, SwiftUI's `axes` (`XS-A`): `.vertical` unless the initialiser says otherwise.
    public var axes: Axis.Set
    /// The axis the content scrolls along: `.horizontal` for a horizontal-only scroller, `.vertical` otherwise (a two-axis
    /// scroller's primary axis is vertical, `XS-C`). Set it to move a one-axis scroller; `axes` is the full answer.
    public var axis: ScrollAxis {
        get { axes == .horizontal ? .horizontal : .vertical }
        set { axes = newValue == .horizontal ? .horizontal : .vertical }
    }
    public var elementID: ElementID?
    /// The scrolled content.
    public var content: Content

    /// The radius the clips this element pushes are rounded to, in points.
    /// Zero — a square clip — unless `cornerRadius(_:)` sets it.
    ///
    /// **`ScrollView` has no `Decoration` and paints no background of its
    /// own** — the caller supplies one, typically a wrapping
    /// `Box(decoration:)`, exactly as `Sources/MetalUIDemoContent/DemoContent.swift` does.
    /// This property is what lets the caller give this element's CLIPS the
    /// same curve as that background: ruling CL-A. Nothing enforces that the
    /// two values agree — this element cannot see its container's
    /// `Decoration` — so a caller that changes one radius owns changing both.
    ///
    /// **It governs the overlay indicator's clip as well as the content's**,
    /// which is not decoration: the thumb is painted outside the content's
    /// clipped block so that it does not scroll, and outside that block it
    /// carried no clip at all — so it painted square across the very corner
    /// this radius exists to curve. `ScrollChrome.paintIndicator` pushes the same bounds
    /// and the same radii with a zero offset.
    ///
    /// **Does NOT animate, silently, where the identical modifier on a `Box`
    /// does (M4 spec 3, Task 4's fix round).** This is a plain stored
    /// `Pixels`, not a `Decoration.cornerRadius` — it never reaches
    /// `animated(_:_:for:pass:)`, which only substitutes the `Style`/
    /// `Decoration` pair each of `requestLayout`'s TWO nodes builds fresh.
    /// A caller who wraps a `cornerRadius(_:)` change in `withAnimation`
    /// here gets an instant snap, with no error and nothing in the type
    /// system to say why — a `Box`'s `.cornerRadius(_:)` right next to it in
    /// the same tree would smoothly interpolate. The `Decoration()` passed
    /// to `animated(_:_:for:)` at both of this type's registering sites is
    /// deliberately fresh and discarded (`ScrollView` has none of its own),
    /// which means each call mints and immediately drops a
    /// `Decoration.cornerRadius` field that nothing here reads — a real,
    /// harmless-but-wasted per-frame `animateField` call for a property this
    /// type does not have.
    public var cornerRadius: Pixels = Pixels(0)

    /// Whether `ScrollChrome.paintIndicator` paints the fading thumb at all. `.automatic`
    /// unless `scrollIndicators(_:)` sets it.
    public var indicatorVisibility: ScrollIndicatorVisibility = .automatic

    /// The `scrollPosition(id:anchor:)` binding, if any (`SP-A`).
    var position: ScrollPositionBinding?

    /// The `onScrollPhaseChange` action, if any (`SP-R`).
    var phaseAction: ScrollPhaseAction?

    /// The `defaultScrollAnchor` declarations, if any (`DSA-A`).
    var defaultAnchors = DefaultScrollAnchors()
    /// The padding written directly on this scroller (`SP-M`): `nil` when none. Folded into its layout as one native padding
    /// node around the viewport, never a wrapper element.
    var inset: Edges<Pixels>?
    /// The identifier written directly on this scroller (`SP-N`): `nil` when none.
    var accessibilityID: String?

    /// A scroller over `content` along `axis`; `elementID` names it for its
    /// scroll state. Its viewport fills its proposal on the scrolling axis
    /// (`LR-BB`).
    public init(_ axis: ScrollAxis = .vertical, elementID: ElementID? = nil,
                @ElementBuilder content: () -> Content) {
        self.axes = axis == .horizontal ? .horizontal : .vertical
        self.elementID = elementID
        self.content = content()
    }

    /// A scroller over `content` along `axes`, SwiftUI's `ScrollView(_ axes:)` (`XS-A`): `[.horizontal, .vertical]` scrolls both
    /// ways. `@_disfavoredOverload`, so `ScrollView(.horizontal)` keeps meaning ``ScrollAxis``; an array literal or an
    /// `Axis.Set` value picks this one. `[]` scrolls nothing and sizes its content to the viewport (probe `L3`).
    @_disfavoredOverload
    public init(_ axes: Axis.Set, elementID: ElementID? = nil, @ElementBuilder content: () -> Content) {
        self.axes = axes
        self.elementID = elementID
        self.content = content()
    }

    /// Rounds the corners of both clips this element pushes — the one around
    /// its scrolling content and the one around its overlay indicator, which
    /// take the same bounds and the same radii and differ only in that the
    /// indicator's carries no scroll translation. See `cornerRadius`'s doc
    /// comment for what this does and does not do.
    public func cornerRadius(_ points: Pixels) -> Self {
        var copy = self
        copy.cornerRadius = points
        return copy
    }

    /// Sets whether the fading overlay indicator is ever painted.
    /// `.hidden` and `.never` suppress it entirely, including the frame
    /// requests it makes while fading — see `ScrollChrome.paintIndicator`'s
    /// guard; `.visible` paints as `.automatic` (ruling `DD-H`).
    public func scrollIndicators(_ visibility: ScrollIndicatorVisibility) -> Self {
        var copy = self
        copy.indicatorVisibility = visibility
        return copy
    }

    public struct Layout {
        /// The viewport's layout node.
        public var node: LayoutNodeID       // viewport, or the padding node around it (`SP-M`)
        /// The viewport itself; `node` when the scroller has no padding.
        var viewportNode: LayoutNodeID
        /// The content's layout node inside the viewport.
        public var contentNode: LayoutNodeID
        var inner: Content.GroupLayout
    }

    /// The clamp, the offset resolution and the fading overlay indicator, all
    /// of which this element shares with ``ProposalScrollView`` (ruling
    /// `LR-BD`). **Computed, not stored** — see `ScrollChrome`'s own doc for
    /// why, and for what the fold deliberately left alone.
    var chrome: ScrollChrome {
        ScrollChrome(axis: axis, cornerRadius: cornerRadius, indicatorVisibility: indicatorVisibility,
                     anchors: defaultAnchors, crossAxis: axes == [.horizontal, .vertical])
    }

    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        // The raw stored offset, unclamped — a scroll that landed before this
        // frame (`Window.applyScroll` writes it, then dirties the window) is
        // visible here, exactly as it will be to prepaint's own read a few
        // lines later in the frame. `viewportExtent` is last frame's, because
        // this frame's viewport does not exist until layout runs. See
        // `ScrollState.viewportExtent`'s doc for why neither is resolved or
        // clamped here — that is `ScrollChrome.resolvedOffset`'s job, once bounds exist.
        var rawOffset: Double = 0
        var lastViewportExtent: Double = 0
        // A read, not a write (`RW-H`): the version moves only when an input or the prepaint clamp changes the entry.
        let scrollState = pass.readState(id, initial: ScrollState())
        rawOffset = ScrollChrome.layoutOffset(scrollState, now: pass.frame.timestamp, scale: pass.frame.scaleFactor)   // `DSA-J`
        lastViewportExtent = scrollState.viewportExtent

        var cursor = 0
        let holdsID = position?.beginLayout(id, pass: &pass) ?? false   // `SP-A`: injects a write's `scrollTo`, opens target tracking
        defer { position?.endLayout(pass: &pass) }
        // Pushed before the subtree is built and popped after, via `defer`
        // inside `withScrollContext` — the same shape as `clipped(to:offsetBy:)`,
        // so a sibling declared after this `ScrollView` (rather than inside
        // it) sees none of it. `withScrollContext` is generic over its
        // closure's result, so the subtree's own return value threads
        // straight out with no local IUO to hoist it through.
        var context = ScrollContext(offset: rawOffset, viewportExtent: lastViewportExtent, axis: axis)
        context.followsEnd = chrome.layoutFollowsEnd(scrollState, raw: rawOffset)   // `DSA-C`
        context.holdsRowAtTop = holdsID || defaultAnchors.holdsEnd(axis, memory: scrollState.anchor, raw: rawOffset)   // `LZ-AC`
        if chrome.crossAxis {
            context.cross = chrome.crossContext(scrollState, holdsID: holdsID, now: pass.frame.timestamp, scale: pass.frame.scaleFactor)   // `XS-H`
        }
        let (children, inner) = pass.withScrollContext(context) {
            pass.frame.inScrollerContent { content.requestGroupLayout(under: id, at: &cursor, pass: &pass) }   // `CMG-H`
        }

        // Plan task 7, stage 3, ruling LR-BB: two nodes in a fixed order under
        // fixed ids, registered on the kernel — see
        // `loweredLayout(_:children:inner:pass:)`.
        return loweredLayout(id, children: children, inner: inner, pass: &pass)
    }

    /// `requestLayout`'s registration (plan task 7, stage 3, ruling `LR-BB`),
    /// split out only for length. `children` are the content's already
    /// registered nodes and `inner` its group layout; both come from the
    /// `withScrollContext` build above, so the ids, the `@State` slots and the
    /// published `ScrollContext` are the ones the legacy branch had until stage
    /// 9 (`LR-BF`).
    ///
    /// **The content node is stage 2's container lowering, entire.** It goes
    /// through `lowerLegacyNode` at site `scrollView` rather than straight to
    /// `requestNativeLinearStack` (which is what `ProposalScrollView` does)
    /// because the legacy content node is an ordinary flex container: its
    /// children's stretch, grow, margins, gaps and `justifyContent` are already
    /// implemented and already pinned there, and a bare stack would drop all of
    /// it silently. Passing `site:` is also what keeps `LoweringSite.scrollView`
    /// reachable — `lowerLegacyNode` hands it to `planLegacyItems` as
    /// `parentSite:`, so scroller children with unequal grow factors report
    /// `scrollView.flexGrow.weights` (ruling `LR-BM`).
    ///
    /// **`flexShrink: 0` is deliberately NOT carried.** Under the legacy engine
    /// (until stage 9) that line stopped the freeze loop shrinking the content
    /// node from its max-content flex base towards its min-content floor (the
    /// type doc's history: 200 against 508). The kernel viewport has no freeze loop — it
    /// measures its content with the scrolling axis unspecified and places it at
    /// its own answer — so the line has no counterpart here. It is not merely
    /// pointless: with the content record left unconsumed (below), carrying it
    /// would **report** `scrollView.flexShrink.unconsumed`, which is what makes
    /// the omission observable at all.
    ///
    /// **The content node's record is left unconsumed, and that is the truthful
    /// state.** The viewport lowers no item field of its content. Today that
    /// style carries only `flexDirection`, every item field is at its default and
    /// `reportUnconsumedLoweredItems` names nothing; a field a later stage puts
    /// on the **declared** style (`declaredContent`) reports rather than
    /// vanishing. Which of the two styles carries it decides whether there is a
    /// diagnostic at all: `reportUnconsumedLoweredItems` reads `item.declared`
    /// only, never `item.animated`, so a field added to `contentStyle` alone is
    /// dropped silently — which is also why mutation M2d has to be applied to
    /// `declaredContent` to be observable. `LR-AS` puts structural item fields on
    /// the declared style, so the case is narrow; it is not closed by anything
    /// but that convention (verification round, record §12).
    ///
    /// **The viewport is recorded as this element's own `LoweredItem`** —
    /// declared `Style()` (this element has no modifier surface), the animated
    /// viewport style for its values, `kind: .leaf`, content alignment
    /// `.topLeading` — so a lowered container above it stretches or grows it
    /// exactly as the legacy flex line did until stage 9, through the item frame stage 2
    /// registers and the rect alias that reports it.
    private mutating func loweredLayout(_ id: GlobalElementID, children: [LayoutNodeID],
                                        inner: Content.GroupLayout,
                                        pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        var declaredContent = Style()
        declaredContent.flexDirection = axes == .horizontal ? .row : .column   // SC3: a VStack whatever the axes
        // Structure from the declared style, lengths from the animated one
        // (ruling LR-AS). Neither `flexDirection` nor anything else on this style
        // is animatable, so the two are equal today; the split is kept because
        // `lowerLegacyNode`'s checks must never be tripped by an interpolation.
        var contentStyle = declaredContent
        (contentStyle, _) = animated(contentStyle, Decoration(), for: scrollViewContentAnimID(for: id),
                                     pass: &pass)
        var contentNode = pass.lowerLegacyNode(contentStyle, declared: declaredContent,
                                               children: children, site: .scrollView)
        contentNode = pass.frame.paddedForContentMargins(contentNode)   // `CMG-A`: a node only when a margin is set

        var viewportStyle = Style()
        viewportStyle.flexDirection = axes == .horizontal ? .row : .column
        (viewportStyle, _) = animated(viewportStyle, Decoration(), for: scrollViewViewportAnimID(for: id),
                                      pass: &pass)
        let node = axes.isOneAxis
            ? pass.frame.requestNativeScrollViewport(child: contentNode, axis: axis == .vertical ? .vertical : .horizontal)
            : pass.frame.requestNativeScrollViewport(child: contentNode, horizontal: axes.contains(.horizontal),
                                                     vertical: axes.contains(.vertical))   // `XS-B`
        // `SP-M`: the padding node, when one is written, is what a lowered container above stretches and grows.
        var placed = node
        if let inset {
            placed = pass.frame.requestNativePadding(child: node, insets: Edges(
                top: Double(inset.top.value), right: Double(inset.right.value),
                bottom: Double(inset.bottom.value), left: Double(inset.left.value)))
        }
        _ = pass.recordLoweredItem(placed, animated: viewportStyle, declared: Style(), site: .scrollView,
                                   contentAlignment: .topLeading, kind: .leaf)
        return (placed, Layout(node: placed, viewportNode: node, contentNode: contentNode, inner: inner))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout,
                                  pass: inout PrepaintPass) -> Content.GroupPrepaint {
        let bounds = layout.node == layout.viewportNode ? bounds : pass.bounds(of: layout.viewportNode)   // `SP-M`
        var chrome = self.chrome
        chrome.resolveLayoutDirection(rightToLeft: pass.frame.environmentTop.layoutDirection == .rightToLeft)   // `LD-E`
        chrome.resolveMargins(pass.frame.contentMarginsInEffect)   // `CMG-A`
        let unscrolled = position?.unscrolledOffset(id, anchors: defaultAnchors, pass: pass)   // `SP-S`
        let (offset, crossOffset) = chrome.resolvedOffsets(id, bounds: bounds, contentNode: layout.contentNode,
                                                           pass: pass)
        // Registered OUTSIDE `clipped(to:offsetBy:)`, using the bounds handed
        // in rather than anything computed inside the block: `bounds` here is
        // this viewport's rect in its PARENT's space, and being outside the
        // block is what keeps this scroller's OWN offset out of its own
        // registered rect — a viewport does not scroll away from itself.
        //
        // Being outside its own block does NOT zero the ambient offset: an
        // ANCESTOR scroller's `clipped(to:offsetBy:)` is still in effect here,
        // because this element's whole `prepaint` runs inside it. That is
        // exactly right, and it is what `Frame.insertHitbox` translates by —
        // a nested `ScrollView` receives wheel events where it paints. It was
        // wrong until scroll regions folded into the hitbox list (ruling IN-F):
        // the old `registerScrollRegion` dropped the translation, so a nested
        // scroller inside a scrolled one was registered at a rect that has
        // moved out from under it — it kept whatever part of its hit area the
        // stale rect still overlaps and lost the rest to whatever is beneath.
        // NOT all of it: measured on
        // `aNestedScrollViewInsideAScrolledOneReceivesTheWheelWhereItPaints`
        // with the fix reverted, a wheel at (100, 120) reached the OUTER
        // scroller and one at (100, 170) still reached the inner one.
        if !axes.isEmpty {   // `ScrollView([])` scrolls nothing and registers nothing (probe `L3`)
            pass.registerScrollRegion(bounds, id: id, axis: axis, chrome: chrome, offset: offset, cross: crossOffset,
                                      contentSize: pass.bounds(of: layout.contentNode).size)
        }
        if let accessibilityID {   // `SP-N`: the scroller's own node, a group that contains its content
            var handlers = Handlers()
            handlers.axNode.declarations.identifier = accessibilityID
            handlers.axNode.declarations.childBehavior = .contain
            pass.registerHandlers(handlers, at: bounds, id: id, accessibleText: nil, synthesizesAccessibility: true)
        }
        // `DD-F` item 2: the content prepaints inside this scroller's frame.
        let scroller = ScrollerFrame(scrollerID: id, axis: axis,
                                     contentOrigin: pass.bounds(of: layout.contentNode).origin,
                                     viewport: bounds, offset: offset,
                                     contentExtent: chrome.extent(pass.bounds(of: layout.contentNode).size),
                                     tracksPosition: position != nil, mirrored: chrome.mirrored,
                                     cross: chrome.crossAxis ? chrome.crossFrame(offset: crossOffset, bounds: bounds, contentSize: pass.bounds(of: layout.contentNode).size) : nil,
                                     inset: chrome.contentInset)
        var result: Content.GroupPrepaint?
        let noteMark = pass.frame.scrollTargetNoteCount
        pass.clipped(to: bounds, offsetBy: chrome.translation(offset: offset, cross: crossOffset),
                    cornerRadii: Corners(all: cornerRadius)) {
            pass.inScroller(scroller) {
                result = pass.frame.inScrollerContent { content.prepaintGroup(layout: &layout.inner, pass: &pass) }   // `CMG-H`
            }
        }
        position?.finishPrepaint(id, scroller: scroller, since: noteMark, unscrolled: unscrolled, pass: pass)   // `SP-C`
        if let phaseAction { ScrollPhaseRegistry.finishPrepaint(id, action: phaseAction, pass: pass) }   // `SP-R`
        return scopeResult(result)
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout Layout, prepaint: inout Content.GroupPrepaint,
                               pass: inout PaintPass) {
        let bounds = layout.node == layout.viewportNode ? bounds : pass.bounds(of: layout.viewportNode)   // `SP-M`
        var chrome = self.chrome
        chrome.resolveLayoutDirection(rightToLeft: pass.frame.environmentTop.layoutDirection == .rightToLeft)   // `LD-E`
        chrome.resolveMargins(pass.frame.contentMarginsInEffect)   // `CMG-C`: the indicator's track
        let (offset, crossOffset) = chrome.resolvedOffsets(id, bounds: bounds, contentNode: layout.contentNode,
                                                           pass: pass)
        // The clip is rounded to `cornerRadius` — the same curve the caller's
        // wrapping background (typically a `Box(decoration:)`) paints, so a
        // row scrolled to the very top or bottom is cut by the same curve
        // rather than painting square into a corner the background left
        // transparent. Ruling CL-A.
        pass.clipped(to: bounds, offsetBy: chrome.translation(offset: offset, cross: crossOffset),
                    cornerRadii: Corners(all: cornerRadius)) {
            pass.frame.inScrollerContent { content.paintGroup(layout: &layout.inner, prepaint: &prepaint, pass: &pass) }   // `CMG-H`
        }
        // Deliberately OUTSIDE the block above and emitted AFTER it — the one
        // composition Task 1's draw list exists for. Inside the block, this
        // fill would inherit the same `-offset` translation as the content
        // above it and scroll away with it; before the draw list existed, a
        // rect emitted here would still have drawn BENEATH any glyphs the
        // content just emitted regardless of order, so an overlay indicator
        // over a list of text was not expressible at all.
        //
        // **Outside this block, not unclipped**: `ScrollChrome.paintIndicator` pushes its
        // own clip at the same bounds and radii with a ZERO offset, which is
        // what leaves the thumb inside the rounded corner without leaving it
        // subject to the scroll. Being outside here and clipped by nothing at
        // all was a reported defect — see `ScrollChrome.paintIndicator`.
        chrome.paintIndicator(id, bounds: bounds, offset: offset, cross: crossOffset,
                              contentNode: layout.contentNode, pass: &pass)
    }
}


extension Axis.Set {
    /// Exactly `.horizontal` or exactly `.vertical`: the sets whose scroller takes today's one-axis path (`XS-A`).
    var isOneAxis: Bool { self == .horizontal || self == .vertical }
}

// MARK: - Layout and accessibility modifiers folded into the scroller (`SP-M`, `SP-N`)

extension ScrollView {
    /// The same padding on every edge, SwiftUI's `padding(_:)`: the viewport is inset inside its parent by `length`
    /// (`SP-M`). Folded into the scroller's own layout as one native padding node, so it costs no element request over the
    /// unpadded scroller. Written again, it adds to what is there.
    public func padding(_ length: Pixels) -> Self {
        padding(Edges(all: length))
    }

    /// Padding on the edges in `edges` only, SwiftUI's `padding(_:_:)` (divergence 208), folded as ``padding(_:)-(Pixels)`` is.
    public func padding(_ edges: Edge.Set, _ length: Pixels) -> Self {
        padding(edges.insets(length))
    }

    /// Padding of `insets`, SwiftUI's `padding(_: EdgeInsets)`, folded as ``padding(_:)-(Pixels)`` is.
    public func padding(_ insets: EdgeInsets) -> Self {
        padding(insets.edges)
    }

    /// Per-edge padding in points, folded as ``padding(_:)-(Pixels)`` is.
    public func padding(_ insets: Edges<Pixels>) -> Self {
        var copy = self
        let held = inset ?? Edges(all: Pixels(0))
        copy.inset = Edges(top: held.top + insets.top, right: held.right + insets.right,
                           bottom: held.bottom + insets.bottom, left: held.left + insets.left)
        return copy
    }

    /// This scroller's own accessibility identifier, SwiftUI's `accessibilityIdentifier(_:)` on a `ScrollView` (`SP-N`): the
    /// scroller publishes a node that contains its content, so no identifier reaches the leaves and the rows keep their own,
    /// at no element request. Published as a group (divergence 250).
    public func accessibilityIdentifier(_ identifier: String) -> Self {
        var copy = self
        copy.accessibilityID = identifier
        return copy
    }
}
