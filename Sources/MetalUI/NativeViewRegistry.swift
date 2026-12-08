import Foundation
import MetalUICore
import MetalUIPlatform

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
    /// The list this frame will send, made once by ``attachNewViews(host:)`` (which needs it to decide the frame's sync) and
    /// read by ``finishFrame(host:)``: no build runs between the two.
    private var pendingList: [NativeViewPlacement] = []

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

    /// Forgets the build in progress (`RK-M`): the occurrence counts a redo would count twice, what the attempt built and
    /// painted. Entries stay.
    func rollbackBuild() {
        occurrences.removeAll(keepingCapacity: true)
        building.removeAll(keepingCapacity: true)
        buildPainted.removeAll(keepingCapacity: true)
    }

    /// A build ended: it becomes the one `reconcile` reads.
    func endBuild() {
        lastAlive = building
        lastPainted = buildPainted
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
    func attachNewViews(host: (any NativeViewHosting)?) {
        guard let host else { return }
        for entry in entries.values.sorted(by: { $0.token.rawValue < $1.token.rawValue }) where !entry.isAttached {
            host.attachNativeView(entry.view, token: entry.token)
            entry.isAttached = true
        }
        pendingList = makeList()
        host.prepareNativeFrame(overlayFromSequence: nil,
                                synced: drawingFromResize || pendingList != sentPlacements)
    }

    /// After a successful `finishFrame`: sends the placements when they changed, then dismantles and detaches the views the
    /// last build did not reach — the frame without them is presented (`NV-B`, `LC-E`'s place).
    func finishFrame(host: (any NativeViewHosting)?) {
        if let host {
            if pendingList != sentPlacements {
                sentPlacements = pendingList
                host.applyNativePlacements(pendingList)
            }
            pendingList = []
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
