import Foundation
import MetalUICore
import MetalUIPlatform
import MetalUIScene

/// A window's hosted native views, by `(GlobalElementID, occurrence)` (`NV-B`, record 488): **window-owned, one per window,
/// created lazily** as ``SurfaceRegistry/native`` — a window that never hosts a view allocates nothing and checks one optional
/// per frame. It hangs off `SurfaceRegistry`, which `Window` already hands every `Frame`, so no stored property is added to
/// `Frame`, `Hitbox`, `FocusRegistry`, `Scene` or a retained record (the size pins).
///
/// **Identity.** The occurrence counts the hosted elements with that id reached by layout this build, as
/// ``SurfaceRegistry/occurrence(for:)`` counts surfaces, so two siblings sharing one `.id` (divergence 72) get two views. An
/// entry keeps its view, coordinator and token across frames while the element is built; it is dismantled when the **last**
/// build of a presented frame did not reach it. Several builds make one presented frame (the colour-scheme settle, the
/// lifecycle build, a redo), so removal is decided from the last build's alive set, never per build.
///
/// **Abandoned builds** (`RK-M`) keep their entries: ``rollbackBuild()`` forgets the per-build scratch only, so a redo finds
/// the view the abandoned attempt made, makes nothing and dismantles nothing.
///
/// **Alive, painted, visible.** Built this build is alive. Painted (``Frame/noteNativeViewPaint(id:occurrence:bounds:)`` ran)
/// carries a placement; a painted placement with an empty visible rect is culled (`isVisible == false`). Built and not painted
/// (`.hidden()`) is kept and not shown — SwiftUI's `.hidden()` (probe `swiftui-nsviewrepresentable-app.swift` arm R4: made,
/// updated, never in a window, not dismantled).
@MainActor
final class NativeViewRegistry {
    struct Key: Hashable {
        let element: GlobalElementID
        let occurrence: Int
    }

    /// One hosted view and what was last handed to it.
    @MainActor
    final class Entry {
        let key: Key
        let token: NativeViewToken
        let view: AnyObject
        let coordinator: Any
        let dismantle: @MainActor (AnyObject, Any) -> Void
        /// The representable value `update` last ran with, and the environment it saw (`NV-B`).
        var lastValue: Any?
        var lastEnvironment: NativeViewEnvironmentKey?
        var isAttached = false
        /// Whether the view subtree has a key view, computed on make and on each update (`NV-H`): the element then registers as
        /// focusable, so Tab and `@FocusState` reach it.
        var acceptsKeyFocus = false
        /// Whether the view (or a descendant) is the window's first responder now: set by the platform's report and by a
        /// `focusNativeView` that succeeded (`NV-H`). A view that holds focus registers as focusable whatever it accepts.
        var holdsFocus = false

        init(key: Key, token: NativeViewToken, view: AnyObject, coordinator: Any,
             dismantle: @escaping @MainActor (AnyObject, Any) -> Void) {
            self.key = key
            self.token = token
            self.view = view
            self.coordinator = coordinator
            self.dismantle = dismantle
        }
    }

    private(set) var entries: [Key: Entry] = [:]
    private var nextToken: UInt64 = 1

    // The build in progress.
    private var occurrences: [GlobalElementID: Int] = [:]
    private var building: [Key] = []
    private var buildPainted: [(key: Key, placement: NativeViewPlacement)] = []

    // The last build that ended: what `reconcile` decides from.
    private(set) var lastAlive: [Key] = []
    private var lastPainted: [(key: Key, placement: NativeViewPlacement)] = []

    /// The placements last sent to the host: the next list is sent only when it differs.
    private var sentPlacements: [NativeViewPlacement] = []
    /// The list this frame will send, made once by ``attachNewViews(host:scene:scale:)`` (which needs it to decide the frame's sync) and
    /// read by ``finishFrame(host:)``: no build runs between the two.
    private var pendingList: [NativeViewPlacement] = []

    // The overlay cut (`NV-D`): where the lowest hosted view painted, as a position in the scene's draw order. A view painted
    // inside a scope that collects its leaves has its cut **pending** until the outermost such scope closes, so the cut falls
    // after the group's quad. Per build, like the placements.
    private var buildCut: SceneCut?
    private var pendingCuts: [(scopeIndex: Int, layer: Int)] = []
    private var lastCut: SceneCut?
    /// What the platform was last told about the overlay: the cut it holds now (`nil`: not split), for the toggle to be a synced
    /// frame and for a surface-only frame, which re-sends it.
    private var sentCut: SceneCut?
    private var pendingCut: SceneCut?
    /// The hosted views' visible device rects the suffix scan tests (capacity kept: a frame allocates none).
    private var scanRects: [MUIBounds] = []
    /// How many times the overlap scan ran over a scene — test observability (`NV-D`: a window with no hosted view never scans).
    private(set) var overlapScans = 0

    /// Whether the window's platform can show a view now; prepaint reads it (`NV-G`).
    var canHost: () -> Bool = { true }
    /// A resize the window drew a synchronous frame for last: the size and scale, so the several `setFrameSize` calls of one
    /// resize step draw once (`NV-E`).
    var lastResizeDrawn: (width: Float, height: Float, scale: Float)?
    /// Set while the window draws a frame from inside a resize: that frame is synced (`NV-E`).
    var drawingFromResize = false

    /// How many views were made and dismantled over the window's life — test observability (`NV-K`).
    private(set) var madeCount = 0
    private(set) var dismantledCount = 0
    /// How many frames reconciled a hosted element on a platform that cannot host one (`NV-J`).
    private(set) var nonHostingFrames = 0

    init() {}

    /// The number of live views.
    var count: Int { entries.count }

    // MARK: Focus (`NV-H`)

    /// The direction of the focus move `dispatchFocusTraversal` made last, until the post-frame reconcile hands it to the
    /// platform (`nil`: a direct focus).
    var pendingDirection: NativeFocusDirection?

    func entry(forToken token: NativeViewToken) -> Entry? { entries.values.first { $0.token == token } }

    /// The attached view whose element is `id`: with two siblings sharing an id the earliest made.
    func attachedEntry(forElement id: GlobalElementID) -> Entry? {
        var best: Entry?
        for entry in entries.values where entry.key.element == id && entry.isAttached {
            if let current = best, current.token.rawValue < entry.token.rawValue { continue }
            best = entry
        }
        return best
    }

    /// The hosted views behind the published nodes (`NV-I`): for each node id whose element is a hosted view the token of the
    /// view the node stands for — with two siblings sharing one id the earliest made, as the one node they share is. Called only
    /// while an accessibility client collects, once per published tree.
    func tokens(for nodes: [AccessibilityNodeID: AccessibilityNode]) -> [AccessibilityNodeID: NativeViewToken] {
        var result: [AccessibilityNodeID: NativeViewToken] = [:]
        for entry in entries.values {
            let node = AccessibilityNodeID(entry.key.element)
            guard nodes[node] != nil else { continue }
            if let current = result[node], current.rawValue < entry.token.rawValue { continue }
            result[node] = entry.token
        }
        return result
    }

    /// Whether any view holds the window's first responder.
    var holdsFocus: Bool { entries.values.contains { $0.holdsFocus } }

    func clearHeldFocus(except token: NativeViewToken? = nil) {
        for entry in entries.values where entry.holdsFocus && entry.token != token { entry.holdsFocus = false }
    }

    // MARK: Build

    /// The occurrence of the next hosted element reached by layout for `element` this build.
    func occurrence(for element: GlobalElementID) -> Int {
        let occurrence = occurrences[element, default: 0]
        occurrences[element] = occurrence + 1
        return occurrence
    }

    func entry(for key: Key) -> Entry? { entries[key] }

    /// Records `key` as built this build.
    func noteBuilt(_ key: Key) { building.append(key) }

    /// Registers the view just made for `key`.
    func insert(_ key: Key, view: AnyObject, coordinator: Any,
                dismantle: @escaping @MainActor (AnyObject, Any) -> Void) -> Entry {
        let entry = Entry(key: key, token: NativeViewToken(rawValue: nextToken), view: view, coordinator: coordinator,
                          dismantle: dismantle)
        nextToken += 1
        entries[key] = entry
        madeCount += 1
        return entry
    }

    /// Records the placement paint computed for `key` this build, in paint order.
    func notePainted(_ key: Key, placement: NativeViewPlacement) {
        buildPainted.append((key, placement))
    }

    /// A hosted view painted outside every collecting scope: the overlay cut falls where the scene stands now (`NV-D`).
    func noteCut(_ cut: SceneCut) {
        if let current = buildCut, !cut.precedes(current) { return }
        buildCut = cut
    }

    /// A hosted view painted inside collecting scopes whose outermost has the index `scopeIndex` in the frame's scope stack:
    /// its cut waits for that scope to close (`NV-D`).
    func notePendingCut(scopeIndex: Int, layer: Int) {
        pendingCuts.append((scopeIndex, layer))
    }

    /// The collecting scope at `closedIndex` closed and inserted its leaves: the cuts waiting for it fall at `emission`, after
    /// the group's quad. One call per scope close, optional-chained (`NV-D`).
    func resolvePendingCuts(closedIndex: Int, emission: Int) {
        guard !pendingCuts.isEmpty else { return }
        var i = 0
        while i < pendingCuts.count {
            if pendingCuts[i].scopeIndex == closedIndex {
                noteCut(SceneCut(layer: pendingCuts[i].layer, sequence: emission))
                pendingCuts.remove(at: i)
            } else {
                i += 1
            }
        }
    }

    /// Forgets the build in progress (`RK-M`): the occurrence counts a redo would count twice, what the attempt built and
    /// painted. Entries stay.
    func rollbackBuild() {
        occurrences.removeAll(keepingCapacity: true)
        building.removeAll(keepingCapacity: true)
        buildPainted.removeAll(keepingCapacity: true)
        buildCut = nil
        pendingCuts.removeAll(keepingCapacity: true)
    }

    /// A build ended: it becomes the one `reconcile` reads.
    func endBuild() {
        lastAlive = building
        lastPainted = buildPainted
        lastCut = buildCut
        buildCut = nil
        pendingCuts.removeAll(keepingCapacity: true)
        occurrences.removeAll(keepingCapacity: true)
        building.removeAll(keepingCapacity: true)
        buildPainted.removeAll(keepingCapacity: true)
    }

    // MARK: Reconcile (`WindowNativeViews`)

    /// Whether any view is attached to the platform now: the window draws a synchronous frame inside a resize only then.
    var hasAttachedViews: Bool { entries.values.contains { $0.isAttached } }

    /// The token of the hosted view whose element owns the topmost opaque hitbox: `owner` is that hitbox's element id. With
    /// two hosted siblings sharing one id (divergence 72) the one whose sent frame holds `point` answers (`NV-G`).
    func token(ownedBy owner: GlobalElementID, at point: Point<Pixels>) -> NativeViewToken? {
        let owned = entries.values.filter { $0.key.element == owner && $0.isAttached }.map(\.token)
        for token in owned {
            if let placement = sentPlacements.first(where: { $0.token == token }), placement.isVisible,
               placement.frame.contains(point) { return token }
        }
        return owned.min { $0.rawValue < $1.rawValue }
    }

    /// The placement list the last build produced, in paint order, unpainted views last and invisible.
    private func makeList() -> [NativeViewPlacement] {
        let alive = Set(lastAlive)
        var list: [NativeViewPlacement] = []
        var seen: Set<Key> = []
        for (key, placement) in lastPainted where alive.contains(key) && seen.insert(key).inserted {
            list.append(placement)
        }
        let none = Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0)))
        for key in lastAlive where !seen.contains(key) {
            guard let entry = entries[key], seen.insert(key).inserted else { continue }
            list.append(NativeViewPlacement(token: entry.token, frame: none, clip: none, clipRadii: Corners(all: Pixels(0)),
                                            opacity: 1, isVisible: false))
        }
        return list
    }

    /// **Before `finishFrame`:** attaches the views made since the last frame (hidden until placed) and tells the platform
    /// whether this frame presents with the Core Animation transaction (`NV-E`): when the list of placements differs from
    /// the one sent (a view attached, a frame, clip, radii, opacity, visibility or order changed, or a view is about to leave),
    /// or the frame is drawn from a resize. An unchanged frame presents async.
    func attachNewViews(host: (any NativeViewHosting)?, scene: Scene, scale: Float) {
        guard let host else { return }
        for entry in entries.values.sorted(by: { $0.token.rawValue < $1.token.rawValue }) where !entry.isAttached {
            host.attachNativeView(entry.view, token: entry.token)
            entry.isAttached = true
        }
        pendingList = makeList()
        pendingCut = overlayCut(in: scene, scale: scale)
        // A frame that toggles the overlay on or off is synced too: the layer is shown or hidden in the transaction the pixels
        // arrive in, so a stale overlay is never seen (`NV-D`).
        host.prepareNativeFrame(overlay: pendingCut,
                                synced: drawingFromResize || pendingList != sentPlacements || (pendingCut != nil) != (sentCut != nil))
    }

    /// The cut of this frame's overlay, or `nil` when nothing painted after a hosted view overlaps a visible one (`NV-D`): the
    /// suffix of the finalized `scene` from the lowest hosted view's cut is tested against the views' visible device rects
    /// (placed rect cut by its clip, scaled), allocation-free. A window whose views are all hidden or culled has no cut, and
    /// is not scanned.
    private func overlayCut(in scene: Scene, scale: Float) -> SceneCut? {
        guard let cut = lastCut else { return nil }
        scanRects.removeAll(keepingCapacity: true)
        var i = 0
        while i < pendingList.count {
            let placement = pendingList[i]
            i += 1
            guard placement.isVisible else { continue }
            let x0 = max(placement.frame.origin.x.value, placement.clip.origin.x.value)
            let y0 = max(placement.frame.origin.y.value, placement.clip.origin.y.value)
            let x1 = min(placement.frame.origin.x.value + placement.frame.size.width.value,
                         placement.clip.origin.x.value + placement.clip.size.width.value)
            let y1 = min(placement.frame.origin.y.value + placement.frame.size.height.value,
                         placement.clip.origin.y.value + placement.clip.size.height.value)
            guard x1 > x0, y1 > y0 else { continue }
            scanRects.append(MUIBounds(origin: MUIPoint(x: x0 * scale, y: y0 * scale),
                                       size: MUISize(width: (x1 - x0) * scale, height: (y1 - y0) * scale)))
        }
        guard !scanRects.isEmpty else { return nil }
        overlapScans += 1
        return scene.paints(over: scanRects, fromSequence: cut.sequence, layer: cut.layer) ? cut : nil
    }

    /// A surface-only frame draws the last scene again: it keeps the split the last full frame made (`NV-D`).
    func resendOverlay(host: (any NativeViewHosting)?) {
        guard let host, let sentCut else { return }
        host.prepareNativeFrame(overlay: sentCut, synced: false)
    }

    /// After a successful `finishFrame`: sends the placements when they changed, then dismantles and detaches the views the
    /// last build did not reach — the frame without them is presented (`NV-B`, `LC-E`'s place).
    func finishFrame(host: (any NativeViewHosting)?) {
        if let host {
            if pendingList != sentPlacements {
                sentPlacements = pendingList
                host.applyNativePlacements(pendingList)
            }
            if (pendingCut != nil) != (sentCut != nil) { host.applyNativeOverlay(visible: pendingCut != nil) }
            sentCut = pendingCut
            pendingList = []
            pendingCut = nil
        } else if !entries.isEmpty {
            nonHostingFrames += 1
        }
        // Every built key has an entry, so the counts differ only when an entry was not built this time.
        guard entries.count != lastAlive.count else { return }
        let alive = Set(lastAlive)
        for entry in entries.values.sorted(by: { $0.token.rawValue < $1.token.rawValue }) where !alive.contains(entry.key) {
            remove(entry, host: host)
        }
    }

    /// The window closed: every view is dismantled, as SwiftUI does when the hosting view is released (probe R0).
    func dismantleAll(host: (any NativeViewHosting)?) {
        for entry in entries.values.sorted(by: { $0.token.rawValue < $1.token.rawValue }) { remove(entry, host: host) }
        sentPlacements = []
        sentCut = nil
    }

    /// `dismantleNSView` first, with the view still in its window (probe R3: SwiftUI dismantles before the view leaves its
    /// superview), inside the dispatch of the element's own id so a write it makes is that element's; then the platform
    /// detaches it; then the references go.
    private func remove(_ entry: Entry, host: (any NativeViewHosting)?) {
        StateDispatch.dispatching(to: entry.key.element) {
            entry.dismantle(entry.view, entry.coordinator)
        }
        if entry.isAttached, let host { host.detachNativeView(token: entry.token) }
        entry.isAttached = false
        entries[entry.key] = nil
        dismantledCount += 1
        if entries.isEmpty { sentPlacements = [] }
    }
}

/// The environment fields an `update` is re-run for (`NV-B`): SwiftUI re-runs `updateNSView` when an `@Environment` the
/// representable declares changes (probe R1, arm V); MetalUI cannot see the declaration, so it re-runs for the fields a
/// representable usually reads. A window resize is not one (probe R1: no update).
struct NativeViewEnvironmentKey: Equatable {
    var isEnabled: Bool
    var colorScheme: ColorScheme
    var layoutDirection: LayoutDirection
    var locale: Locale
    var dynamicTypeSize: DynamicTypeSize
    var displayScale: Double
    var controlSize: ControlSize

    init(_ environment: EnvironmentValues) {
        isEnabled = environment.isEnabled
        colorScheme = environment.colorScheme
        layoutDirection = environment.layoutDirection
        locale = environment.locale
        dynamicTypeSize = environment.dynamicTypeSize
        displayScale = environment.displayScale
        controlSize = environment.controlSize
    }
}
