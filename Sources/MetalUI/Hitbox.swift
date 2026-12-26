import MetalUICore
import MetalUILayout

/// A handle to one hitbox registered during **this** frame's prepaint.
///
/// **It is a dense index into `Frame.hitboxes` and it cannot outlive the frame
/// that issued it.** The list is rebuilt from scratch every frame, so the same
/// element's hitbox takes a different index the moment a sibling above it
/// appears or vanishes — the exact hazard ruling C-3 records for
/// `LayoutNodeID`, and the reason `insertHitbox` takes the owning element's
/// `GlobalElementID` as a *parameter* rather than handing this back as a key.
/// Anything that must survive a frame — a pressed button's active state, a
/// scroller's stored offset — keys on that `GlobalElementID`; this type is for
/// "which of the boxes registered a moment ago is under the cursor", and
/// nothing else.
///
/// Deliberately **not** stamped with a frame generation the way `LayoutNodeID`
/// is stamped with a tree's. That guard exists because a `LayoutNodeID` can be
/// stashed in the cross-frame `StateTable` and read back against a tree that no
/// longer knows it; a `HitboxID` has no such carrier today — it is produced and
/// consumed inside one `render` — and a generation would be a mechanism with no
/// reachable failure to prevent. If a `HitboxID` ever becomes storable, stamp
/// it then.
public struct HitboxID: Hashable, Sendable {
    /// The registration index, `0` for the first hitbox inserted this frame.
    public let index: Int

    /// `internal`, so code outside the framework cannot fabricate a handle to a
    /// hitbox it never registered — the same reason `LayoutNodeID.init` is.
    init(index: Int) { self.index = index }
}

/// One registered hitbox: where it is, who owns it, how it sorts, whether it
/// consumes the point, which axis it scrolls on if it is a scroller, and what
/// it should run if it is clicked.
///
/// **A struct rather than the tuple `Frame.scrollRegions` used to be.** That
/// list had four fields and one reader; this one has six and four consumers
/// (hover, active, wheel routing and click dispatch — the last of which arrived
/// with `onClick`), at which point
/// positional access stops being readable at the call site. The tuple was the
/// right shape for a list scoped to scroll; this one is not scoped — scroll
/// regions folded into it in the task that made wheel routing walk this list
/// (design spec §3.1).
struct Hitbox {
    /// Window-space, **translated by the active offset and intersected with the
    /// active clip** at registration time — where the thing actually paints,
    /// not where the engine stored it. See `Frame.insertHitbox`.
    var bounds: Bounds<Pixels>

    /// The owning element. **The key that survives frames**, and therefore the
    /// one anything cross-frame reads: `HitboxID` is a per-frame index and
    /// cannot be one.
    let id: GlobalElementID

    /// `Frame.activeLayer` at registration. Primary sort key, ahead of
    /// registration order, so a `Deferred` subtree receives events above the
    /// siblings it paints over — see `Frame.topmostHitbox(at:)`.
    let layer: Int

    /// Whether this hitbox consumes a point that lands in it.
    ///
    /// **`false` means "transparent to hit testing", not "invisible"** — CSS's
    /// `pointer-events: none`, roughly. A non-opaque hitbox stays in the list
    /// and stays queryable, and `topmostHitbox(at:)` walks straight through it
    /// to whatever is beneath: it is never that query's answer, even when it is
    /// the only thing under the point. Design spec §3.2.
    let opaque: Bool

    /// The axis this hitbox scrolls on, or `nil` when it is not a scroller —
    /// the scroll payload design spec §3.1 folds `Frame.scrollRegions` into.
    ///
    /// **A field on the record rather than a side table keyed by `HitboxID`.**
    /// Wheel routing needs it at exactly the moment it already has the record
    /// in hand — one array scan, no second lookup — and `Window` has to carry
    /// the list across a frame boundary (`lastHitboxes`), which a side table
    /// would force it to do twice, in lockstep, from two sources. Two lists
    /// that must be rebuilt together is precisely what this task removed; a
    /// side table would have put one back under a different name.
    ///
    /// **A bare `ScrollAxis?`, not a one-field `ScrollPayload` struct.** Only
    /// the axis cannot be recovered from elsewhere: the scroller's id is
    /// `Hitbox.id` already, and the content and viewport extents are not read
    /// here at all — `Window.applyScroll` deliberately writes unbounded and
    /// leaves the clamp to `ScrollChrome.resolvedOffset`, which has the layout
    /// this list does not. Declaring extents nobody reads would be a row in
    /// CLAUDE.md's declared-but-inert table on the day it landed.
    ///
    /// **`opaque` is independent of this.** A scroller registers `opaque: true`
    /// because it consumes the point; a non-opaque hitbox is skipped by
    /// `topmostOpaqueHitbox(in:at:)` and so could never receive a wheel event
    /// however it were flagged here.
    let scroll: ScrollAxis?

    /// The callbacks the owning element asked for, or an empty set when this
    /// record is a scroller or a bare hit target.
    ///
    /// **On the record, exactly as `scroll` is, and for the reason `scroll`'s
    /// own doc gives**: `Window` has to carry this list across a frame boundary
    /// (`lastHitboxes`) so that a `mouseUp` arriving with no frame in flight
    /// still finds the handler the button was *drawn* with. A side table keyed
    /// by `GlobalElementID` would be a second list to rebuild in lockstep with
    /// this one — "two lists that must be rebuilt together is precisely what
    /// this task removed", says the paragraph above, and a handler dictionary
    /// would have put one back under a different name. It also means there is
    /// no `Window.lastHandlers`: capturing `lastHitboxes` captures the handler
    /// set with it, and the two cannot disagree about which frame they are
    /// from.
    ///
    /// The consequence for identity is worth stating: dispatch compares
    /// `Hitbox.id` against the pressed `GlobalElementID` and then calls
    /// **this** record's closure, so a click always runs the handler belonging
    /// to the hitbox that was hit, not one looked up by name from somewhere
    /// else.
    var handlers: Handlers   // `var` for `Window.testingCorruptPrepaintLedgers` (`RK-AR`); nothing else writes it

    /// The owning element's window-space origin — translated by the active
    /// offset like `bounds`, but **not** clipped or inset — so a drag's values
    /// are local to the element's own box (plan task 12 part 1, `IX-C` item 5).
    /// Written by `Frame.insertHitbox`; read only by the gesture arena.
    var origin: Point<Pixels>

    /// A declared `.contentShape(_:)`'s geometry in window space — translated
    /// like `bounds` and **not** clipped (the clip is `bounds`' job) — or `nil`
    /// for the rect alone (plan task 12 part 1, ruling `IX-L`). Written by
    /// `Frame.insertHitbox` from `Frame.registerHandlers`; a scroll region never
    /// carries one.
    let shape: ShapeGeometry?

    /// The render effects in force where it was registered (ruling `GX-I`), or
    /// `nil` outside every effect — then `bounds`, `origin` and `shape` are in
    /// window points, as before effects existed. With one, they are in the
    /// **local** space the declarer was laid out and emitted in: `bounds`
    /// clipped only by clips pushed inside the effect, the window point mapped
    /// through `transform.inverse` before it is tested, and `transform.outerClip`
    /// (the clip at the effect's entry, window space) tested first.
    var transform: HitboxTransform? = nil

    /// For a contextual region (menus, `MN-Q`): whether its element was enabled
    /// when it registered — a disabled element's menu opens with every item
    /// disabled (C9). `true` for every other hitbox.
    var contextualEnabled = true

    /// The element's rect translated by the active offset **before** the active clip cut it, and the clip depth the cut was read at
    /// (`Frame.clipDepth`): what a translated prepaint ledger recomputes `bounds` from when the occurrence moved (`FS-P`: a rect cut
    /// by the ambient clip is `clip ∩ rect`, so it moves as `clip ∩ (rect + delta)`). `nil` for a hitbox made by hand; read by nothing else.
    var unclipped: Bounds<Pixels>? = nil
    /// `Int32`, not `Int`: narrowed so `scrollContent` (record 455) leaves the hitbox's stride where it was (736 bytes).
    var clipDepth: Int32 = 0

    /// Whether a horizontal scroller lays its content out right-to-left (`LD-E`): its wheel moves the
    /// logical offset the other way (`Window.scroll`). `false` for everything else.
    var scrollMirrored = false

    /// The axes a scroller declares (`XS-E`): the one it scrolls on, as a set. Empty for everything that is not a scroller.
    /// **On the hitbox, not on `Handlers`** (its size pins are 480/488): a scroller's wheel routing reads it where it already
    /// holds the record.
    var scrollAxes: Axis.Set = []

    /// The declared axes whose content exceeds the viewport, computed in prepaint after the offset is resolved (`XS-E`):
    /// a scroller whose content fits does not take a wheel, it passes it on (probe `N6`, `N6b`).
    var scrollTakes: Axis.Set = []

    /// Which way the scroller can still move, from the same prepaint (`XS-E`): at its end in the wheel's direction it passes
    /// the wheel to the scroller above (probe `N8`, `N8b`: a one-axis scroller chains at its edge).
    var scrollRoom: ScrollRoom = []

    /// The content's extent in layout points, set by the built-in scrollers' registration only (record 455, `XS-Z`): what a press on
    /// the thumb or the track maps the pointer through. **Zero means "no thumb"** (the public `registerScrollRegion`, a custom
    /// scroller). On the record, not in a side table, because a retained replay and a `FS-AA` translation copy hitboxes whole;
    /// it is in `fingerprint`, so verify mode compares it.
    var scrollContent = Size<Pixels>(width: Pixels(0), height: Pixels(0))

    /// Whether `point` lands in this hitbox — **the single region test** (ruling
    /// `IX-D` item 1): `topmostOpaqueHitbox(in:at:)`, the gesture arena's
    /// ancestor membership and `Window.applyScroll`'s wheel chain all call it,
    /// so a hit region is tested in one place — which is what makes a content
    /// shape reach a click, the arena, hover, active and wheel routing alike
    /// (`IX-L` item 1). Half-open on the max edges, as `Bounds.contains` is.
    /// The clipped rect first, then the shape, so a content shape can only
    /// shrink a hit region the clip already bounds (divergence 43).
    func contains(_ point: Point<Pixels>) -> Bool {
        guard let transform else { return bounds.contains(point) && (shape?.contains(point) ?? true) }
        // Inside render effects (`GX-I`): the outer clip in window space, then
        // the local rect and shape at the inverse-mapped point; a degenerate
        // map (a zero scale) contains nothing.
        guard transform.outerClip.contains(point), let inverse = transform.inverse else { return false }
        guard let local = inverse.apply(point) else { return false }
        return bounds.contains(local) && (shape?.contains(local) ?? true)
    }

    /// `point` in the space `bounds` and `origin` are in — the window point
    /// itself outside every effect, mapped through the stored inverse inside
    /// one (`GX-P` item 3).
    func localPoint(_ point: Point<Pixels>) -> Point<Pixels> {
        guard let inverse = transform?.inverse else { return point }
        // Behind the eye (`PJ-C`) a point has no local position: nothing is hit there, so the window point stands.
        return inverse.apply(point) ?? point
    }

    /// `point` in the element's own space, origin at its bounds' top-leading corner, as `.local` hover reports it.
    func elementLocalPoint(_ point: Point<Pixels>) -> Point<Pixels> {
        let local = localPoint(point)
        return Point(x: Pixels(local.x.value - origin.x.value), y: Pixels(local.y.value - origin.y.value))
    }
}

/// Which directions a scroller can still move in, per axis (`XS-E`): a bit for "the offset can fall" and one for "can
/// grow", on each axis. Set in prepaint from the resolved offset and the content and viewport extents; read by the wheel chain.
struct ScrollRoom: OptionSet, Hashable {
    let rawValue: UInt8
    static let decreaseX = ScrollRoom(rawValue: 1 << 0)
    static let increaseX = ScrollRoom(rawValue: 1 << 1)
    static let decreaseY = ScrollRoom(rawValue: 1 << 2)
    static let increaseY = ScrollRoom(rawValue: 1 << 3)
    /// Both directions on `axis`: what a scroller that does not report its room (the public `registerScrollRegion`) declares.
    static func both(on axis: ScrollAxis) -> ScrollRoom {
        axis == .horizontal ? [.decreaseX, .increaseX] : [.decreaseY, .increaseY]
    }
    /// Whether the scroller can move its offset in the direction (`grows`: the offset increases) on `axis`.
    func allows(growing grows: Bool, on axis: ScrollAxis) -> Bool {
        switch (axis, grows) {
        case (.horizontal, true): return contains(.increaseX)
        case (.horizontal, false): return contains(.decreaseX)
        case (.vertical, true): return contains(.increaseY)
        case (.vertical, false): return contains(.decreaseY)
        }
    }
}

/// What a hitbox registered inside render effects stores (ruling `GX-I`): the
/// inverse of the composed map (window points → the declarer's local points),
/// `nil` when the map is degenerate (a zero scale — the hitbox then contains
/// nothing), and the clip in force at the outermost effect's entry, in window
/// points.
struct HitboxTransform {
    let inverse: Homography2D?
    let outerClip: Bounds<Pixels>

    init(inverse: Homography2D?, outerClip: Bounds<Pixels>) {
        self.inverse = inverse
        self.outerClip = outerClip
    }

    /// An affine inverse (`PJ-A`): every pre-3D call site.
    init(inverse: Affine2D?, outerClip: Bounds<Pixels>) {
        self.init(inverse: inverse.map(Homography2D.init), outerClip: outerClip)
    }
}

/// A declared `.contentShape(_:)`'s shape, boxed so `Handlers` carries one
/// reference (ruling `IX-L`; `IX-N`'s Windows stack budget) — never a `Shape`
/// existential stored inline.
final class ContentShape {
    typealias Geometry = @MainActor (Bounds<Pixels>) -> ShapeGeometry
    /// The `.interaction` shape (`IX-L`), which shapes the hitbox.
    private let hit: Geometry?
    /// The `.focusEffect` shape (`IX-AK`), which shapes a button's focus ring and nothing else.
    private let focus: Geometry?
    /// Whether the interaction shape was declared without naming a kind, and so shapes the ring too (`IX-AK`).
    private let hitShapesRing: Bool
    /// Whether `focus` is set. Stored: a debug build allocates to test an optional closure for nil.
    private let hasFocus: Bool

    private init(hit: Geometry?, focus: Geometry?, hitShapesRing: Bool, hasFocus: Bool) {
        self.hit = hit
        self.focus = focus
        self.hitShapesRing = hitShapesRing
        self.hasFocus = hasFocus
    }

    /// `shape` declared by the one-argument spelling.
    convenience init<S: Shape>(_ shape: S) {
        self.init(hit: { shape.geometry(in: $0) }, focus: nil, hitShapesRing: true, hasFocus: false)
    }

    /// `previous` with `shape` declared for `kinds`; `nil` kinds is the one-argument spelling.
    static func declaring<S: Shape>(_ shape: S, for kinds: ContentShapeKinds?, over previous: ContentShape?) -> ContentShape {
        let geometry: Geometry = { shape.geometry(in: $0) }
        guard let kinds else {
            return ContentShape(hit: geometry, focus: previous?.focus, hitShapesRing: true,
                                hasFocus: previous?.hasFocus ?? false)
        }
        let interaction = kinds.contains(.interaction), effect = kinds.contains(.focusEffect)
        return ContentShape(hit: interaction ? geometry : previous?.hit, focus: effect ? geometry : previous?.focus,
                            hitShapesRing: interaction ? false : previous?.hitShapesRing ?? false,
                            hasFocus: effect || previous?.hasFocus == true)
    }

    /// The hit region's geometry in `bounds`, or `nil` for the rectangle.
    @MainActor func geometry(in bounds: Bounds<Pixels>) -> ShapeGeometry? { hit?(bounds) }

    /// Whether this declaration shapes a focus ring.
    var shapesRing: Bool { hasFocus || hitShapesRing }

    /// The focus ring's geometry in `bounds`.
    @MainActor func ringGeometry(in bounds: Bounds<Pixels>) -> ShapeGeometry? {
        if let focus { return focus(bounds) }
        return hitShapesRing ? hit?(bounds) : nil
    }
}

/// The index of the topmost **opaque** hitbox containing `point`, or `nil` when
/// nothing opaque is under it.
///
/// **The single copy of the `(layer, registration index)` ranking.** There were
/// three — `Frame.topmostHitbox(at:)`, `Window.topmostHitboxOwner(at:)` and
/// `Window.applyScroll`, which was itself the scroll-region picker — and two
/// lists for them to disagree about. There is now one of each: this function,
/// over a `[Hitbox]` that either a live `Frame` or the `Window`'s captured copy
/// of the last one can supply. A free function rather
/// than a method on `Frame` because the window's copy outlives the frame that
/// built it, and rather than a method on `Array` because it is not general —
/// it is this framework's dispatch rule.
///
/// Layer first, because a hoisted `Deferred` subtree is still *emitted* where
/// it was declared and can therefore register before something it paints over;
/// registration order alone would hand the point to the covered element.
///
/// **A non-opaque hitbox does not stop the walk** (design spec §3.2), which is
/// why `opaque` is a *filter* here rather than a test applied to the winner: an
/// ineligible record must not be able to shadow an eligible one beneath it.
/// Written the other way round — take the topmost hit, then check whether it is
/// opaque — this would return `nil` wherever a decorative overlay covers a real
/// target, which is the whole failure §3.2's sentence exists to prevent.
///
/// This function has **no reverse walk to get wrong** because the filter makes
/// every candidate eligible; "topmost" is then just the maximum. The index is
/// unique, so no two candidates can compare equal.
///
/// **Design spec §3.2 says dispatch "walks in reverse", and this is what that
/// sentence became.** The behaviour it specifies is unchanged — the record a
/// reverse walk would have stopped at is the maximum of the same ordering — but
/// the wording no longer describes the code, and it also predates the `layer`
/// term, which a reverse walk over registration order cannot express at all.
/// The spec carries a note pointing back here. Do not "restore" a reverse walk
/// to match the prose, and do not add a fourth copy of this rule.
///
/// Half-open on the max edges, because `Bounds.contains` is: two hitboxes
/// sharing an edge cannot both claim it.
func topmostOpaqueHitbox(in hitboxes: [Hitbox], at point: Point<Pixels>) -> Int? {
    topmostHitbox(in: hitboxes, at: point, where: \.opaque)
}

/// The topmost hitbox containing `point` among those `eligible` admits — the
/// one `(layer, registration index)` ranking, with the eligibility as a
/// parameter (drag and drop, ruling `DN-F` item 1). ``topmostOpaqueHitbox(in:at:)``
/// is this with the opaque filter; a drop target is this with "carries a drop
/// destination"; the arena's draggable member is this with "carries a
/// draggable". **The ordering exists here and nowhere else** — the rule above,
/// unchanged, so do not add a second copy of it for a new eligibility.
func topmostHitbox(in hitboxes: [Hitbox], at point: Point<Pixels>, where eligible: (Hitbox) -> Bool) -> Int? {
    hitboxes.enumerated()
        .filter { $0.element.contains(point) && eligible($0.element) }
        .max { ($0.element.layer, $0.offset) < ($1.element.layer, $1.offset) }
        .map(\.offset)
}

extension Hitbox {
    /// Every field of the hitbox that is not a closure, and which handler members were present, as one string
    /// (`RK-N`, `RK-E`): what verify mode and the differentials compare two frames' hitbox lists by.
    var fingerprint: String {
        var members: [String] = []
        for child in Mirror(reflecting: handlers).children {
            guard let label = child.label else { continue }
            let value = Mirror(reflecting: child.value)
            if value.displayStyle == .optional, value.children.isEmpty { continue }
            members.append(label)
        }
        return "\(id)|\(bounds)|\(layer)|\(opaque)|\(String(describing: scroll))|\(scrollMirrored)|\(scrollAxes.rawValue)|\(scrollTakes.rawValue)|\(scrollRoom.rawValue)|\(scrollContent)|\(origin)|"
            + "\(String(describing: shape))|\(String(describing: transform))|\(contextualEnabled)|"
            + members.joined(separator: ",")
    }
}
