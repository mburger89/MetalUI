import MetalUICore
import MetalUIScene

/// A window's map from a painted app-owned surface to its `SurfaceID`
/// (MetalView, rulings `MV-E` item 6 and `MV-L` item 1): **window-owned, one per
/// window** beside `AnimationStore` (a fresh one per headless `renderFrame` and
/// per test-built `Frame`), handed to each `Frame`.
///
/// **Not a `StateTable` entry**: a render target is GPU state the renderer owns,
/// keyed by a window-minted `SurfaceID`, and the state table's identity rules
/// (`TB-AH`'s two generations) are wrong for it — a surface that is not painted
/// does no work and should not hold GPU memory. The seven reserved slot names
/// do not move (`theSevenRetentionSlotsAreMutuallyDistinct`).
///
/// **The key is (`GlobalElementID`, occurrence)**, the occurrence counting
/// surfaces with that id already reached by paint this frame, whether or not
/// they passed the no-GPU-work guards (`MV-M` item 5) — so two siblings sharing
/// one `.id` (divergence 72) get two targets rather than two requests for one,
/// which a renderer's `SurfaceTargetTable` traps on (`MV-L` item 1). Each keeps
/// its target across frames while the paint order holds.
///
/// A surface minted on first sight keeps its id while it is painted every
/// frame; one not painted in a frame is dropped at ``endFrame()``, so coming
/// back is a new id — a new target, which redraws (`MV-G` item 4). Ids are
/// never reused within a window, so a transition ghost still holding an old
/// id never aliases a new surface.
@MainActor
final class SurfaceRegistry {
    private struct Key: Hashable {
        let element: GlobalElementID
        let occurrence: Int
    }

    private var ids: [Key: SurfaceID] = [:]
    private var occurrences: [GlobalElementID: Int] = [:]
    private var painted: Set<Key> = []
    private var nextID: UInt64 = 1

    /// The window's hosted native views (`NV-B`, record 488), created by the first hosted element: one optional per window,
    /// `nil` and unread by anything but a frame's end for a window that never hosts one.
    var native: NativeViewRegistry?
    /// Whether the window's platform can show a native view now (`NV-J`): answered by `Window`, read by a hosted element's
    /// prepaint so a window that cannot host registers no hitbox for a view nothing shows (`NV-G`).
    var nativeHostAvailable: () -> Bool = { true }

    init() {}

    /// The hosted-view registry, made on first use.
    func nativeViews() -> NativeViewRegistry {
        if let native { return native }
        let made = NativeViewRegistry()
        made.canHost = nativeHostAvailable
        native = made
        return made
    }

    /// How many surfaces hold an id — test observability.
    var count: Int { ids.count }

    /// The occurrence of the next surface reached by paint for `element` this
    /// frame, counted **before** `Frame.drawSurface`'s no-GPU-work guards —
    /// so a sibling sharing one `.id` that is skipped (zero-sized, clipped
    /// out, transparent) still holds its place and does not shift the next one
    /// onto its target (`MV-M` item 5).
    func occurrence(for element: GlobalElementID) -> Int {
        let occurrence = occurrences[element, default: 0]
        occurrences[element] = occurrence + 1
        return occurrence
    }

    /// The id of the surface painted for `element` at `occurrence` this frame,
    /// minted on first sight. Only a surface that reaches this call is
    /// painted, so only it keeps its id past ``endFrame()``.
    func id(for element: GlobalElementID, occurrence: Int) -> SurfaceID {
        let key = Key(element: element, occurrence: occurrence)
        painted.insert(key)
        if let id = ids[key] { return id }
        let id = SurfaceID(rawValue: nextID)
        nextID += 1
        ids[key] = id
        return id
    }

    /// Whether a retained record's surface calls would get, replayed now, the occurrences and ids they were recorded
    /// with (`TRM-BB`): the record's scene holds each surface's quad by `SurfaceID`, so a replay that minted another id
    /// (the surface went unpainted for a frame and was dropped, or an earlier same-`.id` sibling moved its occurrence)
    /// would draw a target no request names. Such a record is a miss, and the fresh paint records the new ids.
    func replays(_ notes: [RetainLog.SurfaceNote]) -> Bool {
        if notes.isEmpty { return true }
        var counted: [GlobalElementID: Int] = [:]
        for note in notes {
            let occurrence = counted[note.element] ?? occurrences[note.element, default: 0]
            counted[note.element] = occurrence + 1
            guard occurrence == note.occurrence else { return false }
            if let request = note.request, ids[Key(element: note.element, occurrence: occurrence)] != request.target.id {
                return false
            }
        }
        return true
    }

    /// Forgets the build in progress (`RK-M`): the occurrence counts a redo would count twice; the ids stay.
    /// Surface occurrences reached by the build in progress (`RK-F`).
    var buildActivity: Int { occurrences.count }

    func rollbackBuild() {
        painted.removeAll(keepingCapacity: true)
        occurrences.removeAll(keepingCapacity: true)
        native?.rollbackBuild()
    }

    /// Drops every id, as a frame that painted no surface would: a test's way to make a surface come back as a new one.
    func forgetIDs() { ids.removeAll() }

    /// Drops every surface this frame did not paint and starts the next
    /// frame's occurrence count.
    func endFrame() {
        ids = ids.filter { painted.contains($0.key) }
        painted.removeAll(keepingCapacity: true)
        occurrences.removeAll(keepingCapacity: true)
        native?.endBuild()
    }
}
