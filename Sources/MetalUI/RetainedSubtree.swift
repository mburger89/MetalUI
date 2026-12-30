import Foundation
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUIScene
import Observation

// C14b (`SB-A`…`SB-AA`): retained subtrees. One record per `.equatable()` occurrence, hung off its
// content-memo entry: the scene operations its **paint** produced and the cache touches that paint made,
// replayed instead of run while its replay key is equal. The build recursion still runs, so a miss is always
// safe: every element's layout record exists. C14b-2 adds the **prepaint** half beside it
// (`RetainedPrepaint.swift`, `RK-C`…`RK-E`): a ledger of what the occurrence's prepaint registered, replayed
// while the prepaint key is equal, with a redo of the frame when a replayed prepaint meets a paint-only
// ambient (an opacity, a shadow or blur scope — pushed by an ancestor's paint, after every prepaint) that
// differs from the record's (`SB-AA` is why the decision cannot be taken at prepaint alone).
// Spec `docs/superpowers/specs/2026-10-13-retained-subtrees-design.md` and
// `2026-10-13-retained-build-skip-design.md`, rulings `docs/superpowers/2026-10-13-retained-subtrees-decisions.md`
// and `2026-10-13-retained-build-skip-decisions.md`.

/// The work counters of retained subtrees for one build (`SB-`): work, never time.
package struct RetainedCounters: Sendable, Equatable {
    /// Occurrences whose paint was replayed from a record.
    package var hits = 0
    /// Occurrences that ran paint and left a record (first sight, or a key, version or observation that
    /// no longer matched), or ran because the pointer, a press or focus is inside them.
    package var misses = 0
    /// Occurrences that ran paint and left no record: a channel a record cannot replay moved
    /// (`SB-J`), or a context the key cannot hold was open.
    package var ineligible = 0
    /// Element prepaints a prepaint replay stood for (`RK-E`): the work of the ledgers replayed.
    package var skippedPrepaints = 0
    /// Element paints a hit stood for (the conservation law of test 1.1).
    package var skippedPaints = 0
    /// Ledger snapshots taken (two per recorded occurrence: before and after its paint).
    package var ledgerSnapshots = 0
    /// Recorded scene operations replayed.
    package var replayedOps = 0
    /// Occurrences whose prepaint was replayed from a record (`RK-E`).
    package var prepaintHits = 0
    /// Occurrences whose prepaint ran and left no prepaint record: a channel a record cannot replay
    /// moved, or a context the prepaint key cannot hold was open (`RK-E`, by name in the trace).
    package var prepaintIneligible = 0
    /// Frames redone because a replayed prepaint met a paint-only ambient that differed (`RK-D`, `RK-M`).
    package var redos = 0
    /// Redos that asked for a redo again, so the frame was built a third time with every replay off and the window backed off (`RK-AM`): 0 across the suite.
    package var redoEscalations = 0
    /// Builds that ran with prepaint replay suspended after a redo (`RK-D` item 3).
    package var backoffFrames = 0
    /// Occurrences replayed at a translated position (`RK-G`).
    package var translated = 0
    /// Occurrences whose move by a translation failed the gate and missed (`RK-G`).
    package var translationRefused = 0
    /// ``translationRefused`` by the name of the gate that refused (`FS-F`).
    package var translationRefusedReasons: [String: Int] = [:]
    /// Occurrences whose build recursion did not run: their layout rows were copied and the build journal applied again
    /// (`RK-B`, `RK-F`).
    package var grafts = 0
    /// Occurrences that built and could leave no graft record, by channel in the trace (`RK-F`).
    package var graftIneligible = 0
    /// Element requests the grafts stood for: `elementRequests + skippedRequests` is a graft-off frame's count.
    package var skippedRequests = 0
    /// Layout nodes the grafts appended instead of registering.
    package var graftedNodes = 0
    /// Graft records the end of the frame copied rows for, and the occurrences it left without one because their paint or prepaint
    /// left no record a later frame could graft with (`RK-AG`).
    package var graftCaptures = 0
    package var graftCapturesSkipped = 0
    /// The three ineligible counters summed by the name of the channel that refused (`RW-M`): a paint taint or entry
    /// refusal, a prepaint refusal or taint, a graft refusal. Filled only on the ineligible path.
    package var ineligibleReasons: [String: Int] = [:]

    /// Geometry notes a prepaint replay made again (`RG-A`): work a build's own note would have been.
    package var replayedGeometryNotes = 0

    /// The one funnel a refused translation goes through (`FS-F`).
    package mutating func noteTranslationRefused(reason: String) {
        translationRefused += 1
        translationRefusedReasons[reason, default: 0] += 1
    }

    package enum IneligibleKind: Sendable { case paint, prepaint, graft }

    /// The one funnel the three ineligible counters go through (`RW-M`).
    package mutating func noteIneligible(_ kind: IneligibleKind, reason: String) {
        switch kind {
        case .paint: ineligible += 1
        case .prepaint: prepaintIneligible += 1
        case .graft: graftIneligible += 1
        }
        ineligibleReasons[reason, default: 0] += 1
    }
    package init() {}
}

/// Whether `METALUI_TRACE_RETAINED=1` (read once): every miss prints why its record did not match, and
/// every ineligible occurrence the channel that moved. A diagnostic, never read by a test.
let retainedTraces: Bool = ProcessInfo.processInfo.environment["METALUI_TRACE_RETAINED"] == "1"

/// Whether `METALUI_VERIFY_RETAINED=1` (read once, `SB-W`): a hit also runs the fresh paint and traps if
/// its products differ from the record's.
let retainedVerifiesFromEnvironment: Bool =
    ProcessInfo.processInfo.environment["METALUI_VERIFY_RETAINED"] == "1"

// MARK: - The log

/// What every open recorder shares (`SB-D`): the calls the frame's few paint funnels make while a recorder
/// is open, in order. A recorder remembers the log's lengths where its window opened and closed and keeps
/// the slice. **`Frame.retainLog` is `nil` unless a recorder is open**, so every hook is one nil check on a
/// frame that retains nothing.
@MainActor
final class RetainLog {
    enum Touch {
        case touch(GlobalElementID)
        case set(GlobalElementID, Any)
    }

    /// The leaves as they stand where a recorder's own paint scopes end (`boundary` scopes still to
    /// process, counting from the outermost), and the clip depth they were emitted at (`SB-T`).
    struct SceneOp {
        let boundary: Int
        var leaves: [([CapturedPrimitive], [Int]?)]
        let depth: Int
    }

    /// One `Frame.drawSurface` call (`TRM-BB`): the element and the occurrence it counted, the draw request it made
    /// (`nil` when a no-GPU-work guard skipped it, which still holds its occurrence) and its trigger.
    struct SurfaceNote {
        let element: GlobalElementID
        let occurrence: Int
        let request: SurfaceDrawRequest?
        let trigger: SurfaceRedrawTrigger?
    }

    struct Marks: Equatable {
        var scene = 0, marks = 0, touches = 0, lives = 0, surfaces = 0
    }

    /// The tags of the two ops a seen-through crossing scope adds to the log (`FS-Z`): a leaf that enters the scope belongs to the recorders' scenes only, and
    /// the merged leaf that leaves it to their final streams only. A record keeps neither tag: both are made boundary 0 when the op is copied into it.
    static let seenOnlyTag = -2, finalOnlyTag = -1
    /// The most elements either scratch array keeps between frames.
    static let scratchLimit = 4096

    /// The crossing mask scope the recorders at paint height 0 are seeing through now (`FS-Z`), `nil` otherwise.
    var seenScope: PaintScope?
    /// Whether the virtual emission sequence is maintained (`FS-Z`): from the first seen-through scope of the log on. Until then it is the true one and costs nothing.
    var virtualActive = false
    /// What the true sequence is short of the sequence with no scope around the leaves, summed over the scopes seen through and closed: each adds its captured
    /// primitives and loses what its close emitted.
    var virtualDelta = 0
    /// The unit ranges noted since the virtual sequence became active, parallel to `AnimationStore.transitions.ranges` from index `virtualFirst`.
    var virtualRanges: [UnitRange] = []
    var virtualFirst = 0
    /// `animationStore.matched.noted.count` where the open seen-through scope began.
    var matchedAtSeen = 0

    var recorders: [SubtreeRecorder] = []
    var scene: [SceneOp] = []
    var marks: [GlobalElementID] = []
    var touches: [Touch] = []
    /// Entries a read-only access kept live (`RW-E`): replayed through `StateTable.touchLive`.
    var lives: [GlobalElementID] = []
    /// The surface calls of paint (`TRM-BB`).
    var surfaces: [SurfaceNote] = []

    var current: Marks {
        Marks(scene: scene.count, marks: marks.count, touches: touches.count, lives: lives.count, surfaces: surfaces.count)
    }

    /// Whether any open recorder can still leave a record: one that is already tainted wants nothing
    /// from a nested replay, which may then skip the scopes (`SB-AB`).
    var needsLeaves: Bool { recorders.contains { $0.taint == nil } }

    /// Marks every open recorder as having culled something by the clip in force (`FS-AB`): its record is not re-masked for a changed entry clip.
    func noteClipRead() {
        for recorder in recorders { recorder.readClipForVisibility = true }
    }

    /// Marks every open recorder (or, with `scopeIndex`, every one whose own scopes include that index)
    /// as unable to leave a record, naming the first reason.
    ///
    /// `transient` (`RK-AS`): the frame is mid-animation or wrote state, which ends without input (`requestAnotherFrame`, `activeAnimation`, `interpolation`,
    /// `stateWrite`); every other reason is **standing**, a read of something no record keys or a structure no record holds, and repeats on every painted frame.
    /// The recorder keeps the first standing one for `ContentMemoStore.FocusBackoff`.
    func taint(_ reason: String, scopeIndex: Int? = nil, transient: Bool = false) {
        for recorder in recorders {
            if let scopeIndex, recorder.entryHeight > scopeIndex { continue }
            recorder.noteTaint(reason, transient: transient)
        }
    }

    /// Notes the leaves at `boundary` when an open recorder's own scopes end there, and at boundary 0
    /// (the scene itself) for the final-primitive stream a plain-effect replay uses (`SB-AB`). **A crossing mask scope seen
    /// through** (`FS-Z`) is not one of the recorders' own scopes: a recorder at paint height 0 notes the leaves as they enter it,
    /// and the merged leaf that leaves it (`closing`) only in its final stream.
    func noteBoundary(_ boundary: Int, _ leaves: [([CapturedPrimitive], [Int]?)], _ depth: Int, closing: Bool = false) {
        if closing {
            scene.append(SceneOp(boundary: Self.finalOnlyTag, leaves: leaves, depth: depth))
            return
        }
        if boundary == 1, let seen = seenScope {
            noteSeen(leaves, depth, scope: seen)
        } else {
            // Leaves that stand above a recorder's own scope height have passed a scope opened inside its occurrence: its
            // record cannot be moved by an add (`FS-D`).
            for recorder in recorders where recorder.entryHeight < boundary { recorder.passedInnerScope = true }
        }
        for recorder in recorders where recorder.entryHeight == boundary || boundary == 0 {
            scene.append(SceneOp(boundary: boundary, leaves: leaves, depth: depth))
            // The op's index in each recorder's own scene (`FS-V`): the ops at the recorder's entry height.
            var owner = 0
            while owner < recorders.count {   // indexed: a `for` over the array allocates on this path
                if recorders[owner].entryHeight == boundary { recorders[owner].opCount += 1 }
                owner += 1
            }
            return
        }
    }

    /// The leaves that enter a seen-through scope, noted as the ops of the recorders at paint height 0 (`FS-Z`): what a fresh paint with no scope around them notes.
    /// A text draw's glyphs, one leaf because a scope was open, are one op a primitive again; a leaf the record could not count (a marked primitive, a kind that is
    /// not a rect, a glyph or an image, more than one group) marks the scope inexact.
    private func noteSeen(_ leaves: [([CapturedPrimitive], [Int]?)], _ depth: Int, scope: PaintScope) {
        var added = 0
        if leaves.count == 1, leaves[0].1 == nil {
            // One op for the leaf as it came: a record that can count it splits it into one op a primitive when it is made (`finishRetainedPaint`), so a
            // record that cannot (`fallback`) pays nothing for the split.
            for primitive in leaves[0].0 where !Self.isCountable(primitive) { scope.inexact = true; break }
            scene.append(SceneOp(boundary: Self.seenOnlyTag, leaves: leaves, depth: depth))
            added = leaves[0].0.count
        } else {
            scope.inexact = true
            scene.append(SceneOp(boundary: Self.seenOnlyTag, leaves: leaves, depth: depth))
            added = 1
        }
        var owner = 0
        while owner < recorders.count {
            if recorders[owner].entryHeight == 0 { recorders[owner].opCount += added }
            owner += 1
        }
    }

    /// Whether a primitive that reaches the scene directly is exactly one emission: a rect, a glyph or an image with no group around it (`FS-Z`).
    static func isCountable(_ primitive: CapturedPrimitive) -> Bool {
        guard primitive.groups.isEmpty else { return false }
        switch primitive.kind {
        case .rect, .glyph, .image: return true
        default: return false
        }
    }

    /// Whether a recorder at paint height 0 that can still leave a record is open: a crossing scope opened now is seen through (`FS-Z`).
    var seesThroughAtZero: Bool {
        var index = 0
        while index < recorders.count {   // indexed: a `for` over the array allocates on this path
            if recorders[index].taint == nil, recorders[index].entryHeight == 0 { return true }
            index += 1
        }
        return false
    }

    /// The emission sequence with no seen-through scope around the leaves (`FS-Z`): the true one, plus what the scopes closed so far collected and did not emit, plus
    /// what the open one has collected so far.
    func virtualSequence(_ trueSequence: Int) -> Int {
        guard virtualActive else { return trueSequence }
        return trueSequence + virtualDelta + (seenScope?.captures.count ?? 0)
    }

    /// A unit range the virtual sequence noted, at the index of the true range just appended (`FS-Z`).
    func noteVirtualRange(_ unit: GlobalElementID, start: Int, end: Int) {
        virtualRanges.append(UnitRange(unit: unit, start: start, end: end))
    }

    /// A seen-through scope opens (`FS-Z`).
    func noteSeenOpen(_ scope: PaintScope, rangeCount: Int, matchedCount: Int) {
        if !virtualActive { virtualActive = true; virtualFirst = rangeCount }   // one allocation, not a doubling run
        seenScope = scope
        matchedAtSeen = matchedCount
    }

    /// A seen-through scope closes having collected `captured` primitives and emitted `emitted` (`FS-Z`).
    func noteSeenClose(_ scope: PaintScope, captured: Int, emitted: Int, matchedCount: Int) {
        virtualDelta += captured - emitted
        seenScope = nil
        // A scope that collected what is not exactly one emission a primitive (a path, a gradient, an inner group, a nested record's ranges) leaves its recorders
        // the record master made: no canonical form, so no move across a crossing change, but it still replays unmoved (`FS-Z`).
        if scope.inexact {
            var index = 0
            while index < recorders.count {
                if recorders[index].entryHeight == 0 { recorders[index].fallback = true }
                index += 1
            }
        }
        if matchedCount != matchedAtSeen { taint("crossingMatchedGroup") }
    }

    /// A matched-geometry group noted its sequences (`FS-Z`): the true ones are not the sequences a record made with no scope holds for a recorder whose
    /// distance between the true and the virtual sequence is not what it was when it opened (a scope closed inside its window, or is open now). A recorder
    /// opened after the scope closed keeps one distance throughout and is consistent.
    func noteMatchedGroup() {
        guard virtualActive else { return }
        let distance = virtualDelta + (seenScope?.captures.count ?? 0)
        var index = 0
        while index < recorders.count {
            let recorder = recorders[index]
            index += 1
            if recorder.entryHeight == 0, recorder.taint == nil, recorder.virtualFrom - recorder.sequenceFrom != distance { recorder.noteTaint("crossingMatchedGroup") }
        }
    }

    /// The virtual range at index `index` of the true ranges, `nil` while the virtual sequence was not yet active (`FS-Z`).
    func virtualRange(at index: Int) -> UnitRange? {
        guard virtualActive, index >= virtualFirst, index - virtualFirst < virtualRanges.count else { return nil }
        return virtualRanges[index - virtualFirst]
    }

    /// A clip pushed while the recorders are open (`FS-V`): each notes it, deeper than its entry, with the ops its scene held
    /// when it opened. `bounds` and `offset` are `pushClip`'s own arguments, before `activeOffset` is added.
    func notePush(bounds: Bounds<Pixels>, offset: Point<Pixels>, radii: Corners<Pixels>, crosses: Bool, atFlatteningEntry: Bool,
                  depth: Int, root: Bool = false, painted: Bool = false, seenThrough: Bool = false, rangeCount: Int = 0) {
        var flags: UInt8 = 0
        if crosses { flags |= InnerClip.crossesFlag }
        if atFlatteningEntry { flags |= InnerClip.flatteningEntryFlag }
        if root { flags |= InnerClip.rootFlag }
        if painted { flags |= InnerClip.paintedFlag }
        if seenThrough { flags |= InnerClip.scopeFlag }
        var index = 0
        while index < recorders.count {   // indexed, as in `noteBoundary`
            let recorder = recorders[index]
            index += 1
            var clipFlags = flags
            var before: UInt8 = 0
            if painted {
                let noted = rangeCount - recorder.rangesFrom
                if noted > Int(UInt8.max) { clipFlags |= InnerClip.uncountedFlag } else { before = UInt8(noted) }
            }
            recorder.clips.append(InnerClip(
                x: bounds.origin.x.value, y: bounds.origin.y.value, width: bounds.size.width.value, height: bounds.size.height.value,
                offsetX: offset.x.value, offsetY: offset.y.value,
                topLeft: radii.topLeft.value, topRight: radii.topRight.value,
                bottomRight: radii.bottomRight.value, bottomLeft: radii.bottomLeft.value,
                parent: recorder.openClips.last ?? -1, depth: Int32(depth),
                lo: Int32(recorder.opCount), hi: Int32(recorder.opCount), flags: clipFlags, rangesBefore: before))
            recorder.openClips.append(Int32(recorder.clips.count - 1))
        }
    }

    /// A clip of a replayed record (`FS-V`), with its bounds already at the position it stands at. `rangeBase` is the unit-range count where the replay
    /// began: the record's ranges are noted after its ops, so a recorder's count before the clip is `rangeBase` plus the clip's own (`FS-Z`).
    func notePush(clip: InnerClip, rangeBase: Int = 0) {
        var index = 0
        while index < recorders.count {
            let recorder = recorders[index]
            index += 1
            var copy = clip
            copy.parent = recorder.openClips.last ?? -1
            copy.lo = Int32(recorder.opCount); copy.hi = copy.lo
            if copy.isPainted, !copy.isUncounted {
                let noted = rangeBase - recorder.rangesFrom + Int(clip.rangesBefore)
                if noted > Int(UInt8.max) { copy.flags |= InnerClip.uncountedFlag } else { copy.rangesBefore = UInt8(noted) }
            }
            recorder.clips.append(copy)
            recorder.openClips.append(Int32(recorder.clips.count - 1))
        }
    }

    /// The clip on top of the open ones is popped: every recorder closes its range here. `rangeCount` is the unit-range count now.
    func notePop(rangeCount: Int = 0) {
        var index = 0
        while index < recorders.count {
            let recorder = recorders[index]
            index += 1
            if let top = recorder.openClips.popLast() {
                recorder.clips[Int(top)].hi = Int32(recorder.opCount)
                if recorder.clips[Int(top)].isPainted, !recorder.clips[Int(top)].isUncounted {
                    let inside = rangeCount - recorder.rangesFrom - Int(recorder.clips[Int(top)].rangesBefore)
                    if inside < 0 || inside > Int(UInt16.max) { recorder.clips[Int(top)].flags |= InnerClip.uncountedFlag } else { recorder.clips[Int(top)].insideCount = UInt16(inside) }
                }
            }
        }
    }

    /// The clip on top is popped at the end of a replayed record's range: its ranges are noted after the ops, so it takes the count the record holds (`FS-Z`).
    func notePop(insideCount: UInt16) {
        var index = 0
        while index < recorders.count {
            let recorder = recorders[index]
            index += 1
            if let top = recorder.openClips.popLast() {
                recorder.clips[Int(top)].hi = Int32(recorder.opCount)
                if recorder.clips[Int(top)].isPainted, !recorder.clips[Int(top)].isUncounted { recorder.clips[Int(top)].insideCount = insideCount }
            }
        }
    }

    /// An occurrence is returning from paint without emitting, the frame being abandoned for a redo (`RK-AF`): every open
    /// recorder encloses the hole.
    func noteRedoHole() {
        for recorder in recorders { recorder.redoHole = true }
    }

    func noteDirect(_ primitive: CapturedPrimitive, depth: Int) {
        noteBoundary(0, [([primitive], nil)], depth)
    }
}

/// One occurrence's recording of its paint.
@MainActor
final class SubtreeRecorder {
    var taint: String?
    /// The first standing reason (`RK-AS`): `taint` names the first of any kind, which a transient one (a glide's `activeAnimation`) may be while a blink's `taintRetention` is
    /// the one that repeats. `nil` while every taint so far was transient.
    var standingTaint: String?
    /// Marks the recorder unable to leave a record, naming the first reason, and the first standing one apart.
    func noteTaint(_ reason: String, transient: Bool = false) {
        if taint == nil { taint = reason }
        if !transient, standingTaint == nil { standingTaint = reason }
    }
    /// `StateTable.readJournal.count` where the paint window opened (`RW-D`).
    var readLow = 0
    /// The paint scopes open where the paint window opened: the height the scene is recorded at.
    var entryHeight = 0
    /// Whether any leaf of this occurrence passed a paint scope opened inside it (`FS-D`).
    var passedInnerScope = false
    /// Whether the paint culled something by the clip in force (`FS-AB`): a spinner not visibly painted, a surface off the clip.
    var readClipForVisibility = false
    /// Whether an occurrence nested in this one returned from paint without emitting (`RK-AF`): the record would hold a hole.
    var redoHole = false
    /// A scope this recorder saw through could not be counted (`FS-Z`): its record is made as master made it, the true stream as the scene, `innerScopes` set.
    var fallback = false
    var from = RetainLog.Marks()
    var before = LedgerSnapshot()
    /// `TransitionStore.ranges.count` and the scene's emission sequence where the paint window opened (`XF-H` item 8).
    var rangesFrom = 0
    var sequenceFrom = 0
    /// `sequenceFrom` in the virtual emission sequence (`FS-Z`): the origin a record at paint height 0 keeps its emitted count and unit ranges against.
    var virtualFrom = 0
    var matchedFrom = 0
    /// The clips pushed inside the occurrence, in push order, with absolute layout bounds (`FS-V`); the record keeps them
    /// relative to its first node. Empty for an occurrence that pushes none, which then allocates nothing.
    var clips: [InnerClip] = []
    /// The indices in `clips` of the pushes not yet popped, innermost last.
    var openClips: [Int32] = []
    /// The ops this recorder's scene holds so far (those at its entry height): what a push's range counts.
    var opCount = 0
    /// The occurrence this recorder covers (`RK-AR`), set where its window opens; what `isHovered` asked about outside it is `hoverOutside`.
    var occurrence: GlobalElementID?
    /// The distinct ids the paint asked `isHovered` about (at most `HoverReads.readerLimit`, empty and so allocating nothing when none), whether it asked about more,
    /// whether it asked by `HitboxID`, and whether it asked about an element outside the occurrence.
    var hoverReaders: [GlobalElementID] = []
    var hoverOverflow = false
    var hoverByHitbox = false
    var hoverOutside = false
}

/// One clip pushed inside a recorded occurrence, as `Frame.pushClip` was given it (`FS-V`): what a moved record folds again from the
/// clip in force where the occurrence now stands, so a leaf's mask is the one a fresh paint computes and not a moved copy of the old
/// cut. In a record the bounds are relative to the first top node's layout origin (they move with the occurrence); while recording
/// and in a replay's merge they are absolute.
struct InnerClip: Equatable {
    static let crossesFlag: UInt8 = 1, flatteningEntryFlag: UInt8 = 2, rootFlag: UInt8 = 4, inexactFlag: UInt8 = 8
    /// The clip was pushed by `paintClipped` (`FS-Z`): the push that may open a crossing mask scope. It notes the ranges before it and inside it.
    static let paintedFlag: UInt8 = 16
    /// The clip opened a crossing mask scope the record saw through (`FS-Z`): the leaves it covers are the ones before the mask, and replay opens the scope
    /// again. Set only on a record made at paint height 0.
    static let scopeFlag: UInt8 = 32
    /// The counts of `rangesBefore` and `insideCount` saturated: the record cannot convert its unit ranges across a crossing change (`FS-Z`).
    static let uncountedFlag: UInt8 = 128
    /// `pushClip`'s `bounds` (layout points, before the offset is added).
    var x: Float, y: Float, width: Float, height: Float
    /// `pushClip`'s `offset` argument.
    var offsetX: Float, offsetY: Float
    var topLeft: Float, topRight: Float, bottomRight: Float, bottomLeft: Float
    /// The index of the clip this one was pushed inside (an earlier one), or -1 for a push at the entry depth.
    var parent: Int32
    /// The clip depth after the push: what a leaf's emission depth names.
    var depth: Int32
    /// The ops of the record's scene emitted while the push was open, `lo..<hi` (those of the clips pushed inside it included).
    var lo: Int32, hi: Int32
    var flags: UInt8
    /// For a painted clip: the unit ranges the record had noted when it was pushed, and how many it noted while it was open (`FS-Z`), which a replay
    /// across a crossing change reads to know which of the record's ranges the scope's capture collapsed. Both sit in the struct's padding.
    var rangesBefore: UInt8 = 0
    var insideCount: UInt16 = 0

    var crosses: Bool { flags & Self.crossesFlag != 0 }
    var atFlatteningEntry: Bool { flags & Self.flatteningEntryFlag != 0 }
    var isRoot: Bool { flags & Self.rootFlag != 0 }
    var isPainted: Bool { flags & Self.paintedFlag != 0 }
    /// Whether the record's leaves under this clip are the ones before its crossing mask scope (`FS-Z`).
    var hasScope: Bool { flags & Self.scopeFlag != 0 }
    var isUncounted: Bool { flags & Self.uncountedFlag != 0 }

    /// Whether any of `clips` opens a crossing scope (`FS-Z`). A loop: a record that never crosses asks this on every replay.
    static func anyScope(in clips: [InnerClip]?) -> Bool {
        guard let clips else { return false }
        var index = 0
        while index < clips.count {
            if clips[index].hasScope { return true }
            index += 1
        }
        return false
    }

    /// Whether a clip that opens a scope saturated its range counts: its record cannot convert ranges across a crossing (`FS-Z`).
    static func anyUncountedScope(in clips: [InnerClip]) -> Bool {
        var index = 0
        while index < clips.count {
            if clips[index].hasScope, clips[index].isUncounted { return true }
            index += 1
        }
        return false
    }

    /// Whether any of `clips` saturated its range counts (`FS-Z`).
    static func anyUncounted(in clips: [InnerClip]?) -> Bool {
        guard let clips else { return false }
        var index = 0
        while index < clips.count {
            if clips[index].isUncounted { return true }
            index += 1
        }
        return false
    }
    /// Whether the relative bounds do not add back to the layout bounds they were made from (not a multiple of 1/16).
    var isInexact: Bool { flags & Self.inexactFlag != 0 }

    /// The same clip with its bounds moved by (`dx`, `dy`) points, flagged inexact when the move does not undo exactly.
    func moved(byX dx: Float, y dy: Float) -> InnerClip {
        var copy = self
        copy.x += dx; copy.y += dy
        if copy.x - dx != x || copy.y - dy != y { copy.flags |= Self.inexactFlag }
        return copy
    }
}

// MARK: - The ledger

/// The counts a recorder reads before and after a paint (`SB-E`).
struct LedgerSnapshot {
    var timeNotes = 0, interpolations = 0
    /// Work a replay stands for: element paints run, plus those nested hits stood for.
    var work = 0

    /// The first pinned channel that moved from `self` to `other`, or `nil`.
    func movedChannel(to other: LedgerSnapshot) -> String? {
        if timeNotes != other.timeNotes { return "timeNotes" }
        if interpolations != other.interpolations { return "interpolations" }
        return nil
    }
}

// MARK: - The replay key

/// Everything paint reads that is not in the subtree (`SB-F`, spec §4.2), as flat `Equatable` parts.
/// **Every part has a separating arm in `everyKeyComponentSeparates` or is covered twice** (the scale factor and the window
/// size by the environment fingerprint, the rects and the interior by each other; record 109 §5).
struct AmbientKey: Equatable {
    /// The kind word of an effect scope in `scopes` (`retainedAmbientKey`), index 0 of its vector.
    static let effectKind = Double(PaintScope.Kind.effect.hashValue)
    /// A projective effect scope's word 3 (a flattening one is 1, a non-flattening affine one 0, `PJ-K`).
    static let projectiveFlag = 2.0

    var clip: [Float]
    var offset: [Float]
    var layerOpacityScale: [Float]
    var depths: [Int]
    var scopes: [[Double]]
    /// The environment, shared by reference between the keys of one frame and of the frames that follow it (`G47`).
    var shared: SharedFingerprint
    var snappingTransaction: Bool
    var disablesAnimations: Bool
    /// `GlyphAtlas.layoutGeneration` the frame paints against (`GL-D`): a record holds glyph sprites by atlas
    /// rect, and a rebuilt atlas names other glyphs at those rects. Part of `==` and of nothing else - no
    /// relation (`effectRelation`, translation) normalises it away.
    var atlasGeneration = 0

    init(clip: [Float], offset: [Float], layerOpacityScale: [Float], depths: [Int], scopes: [[Double]],
         shared: SharedFingerprint, snappingTransaction: Bool, disablesAnimations: Bool, atlasGeneration: Int = 0) {
        self.clip = clip; self.offset = offset; self.layerOpacityScale = layerOpacityScale; self.depths = depths
        self.scopes = scopes; self.shared = shared; self.snappingTransaction = snappingTransaction
        self.disablesAnimations = disablesAnimations; self.atlasGeneration = atlasGeneration
    }

    init(clip: [Float], offset: [Float], layerOpacityScale: [Float], depths: [Int], scopes: [[Double]],
         environment: EnvironmentFingerprint, snappingTransaction: Bool, disablesAnimations: Bool, atlasGeneration: Int = 0) {
        self.init(clip: clip, offset: offset, layerOpacityScale: layerOpacityScale, depths: depths, scopes: scopes,
                  shared: SharedFingerprint(environment), snappingTransaction: snappingTransaction,
                  disablesAnimations: disablesAnimations, atlasGeneration: atlasGeneration)
    }

    /// The environment fingerprint by value (a write makes a new box).
    var environment: EnvironmentFingerprint {
        get { shared.value }
        set { shared = SharedFingerprint(newValue) }
    }

    /// `self == other` with `offset` set aside, with no copy of the key: the test `ReplayKey.shift(from:)` and
    /// `PrepaintKey.shift(to:)` made by copying, replacing the offset and comparing (`G47`). **Every stored field but `offset` is
    /// here** (`everyAmbientFieldButTheOffsetSeparates`).
    func equalsIgnoringOffset(_ other: AmbientKey) -> Bool {
        snappingTransaction == other.snappingTransaction && disablesAnimations == other.disablesAnimations
            && atlasGeneration == other.atlasGeneration && clip == other.clip && layerOpacityScale == other.layerOpacityScale
            && depths == other.depths && scopes == other.scopes && shared == other.shared
    }

    /// `self == other` with `offset` and `clip` set aside, the clips having the same count (`FS-Y`): the relation of an occurrence that moved
    /// **and** whose entry clip changed. **Every stored field but `offset` and `clip` is here** (`everyAmbientFieldButTheOffsetAndClipSeparates`).
    func equalsIgnoringOffsetAndClip(_ other: AmbientKey) -> Bool {
        clip.count == other.clip.count && snappingTransaction == other.snappingTransaction
            && disablesAnimations == other.disablesAnimations && atlasGeneration == other.atlasGeneration
            && layerOpacityScale == other.layerOpacityScale && depths == other.depths && scopes == other.scopes
            && shared == other.shared
    }
}

extension AmbientKey {
    /// The outer render-effect scopes of this ambient against `old`'s, with every differing effect scope replaced by `old`'s (`EL-C`:
    /// the one place that knows which parts of a scope an affine re-entry reproduces, read by `ReplayKey.effectRelation(from:)` and
    /// by the combined relation). `nil` when a scope that is not an effect differs or the counts differ (unrelated).
    ///
    /// `allowingClip` (`FS-AB`): the outer mask's bounds and radii (words 11 through 18 of a scope that has one) may differ, the flag (10) and the depth
    /// (19) not; `clipChanged` says one did. The compare loops over the words and builds no array.
    func effectScopeDiff(against old: AmbientKey, allowingClip: Bool = false)
        -> (normalized: AmbientKey, moved: Bool, refusal: String?, clipChanged: Bool)? {
        guard scopes.count == old.scopes.count else { return nil }
        var refusal: String?
        var moved = false
        var clipChanged = false
        var normalized = self
        for index in scopes.indices where scopes[index] != old.scopes[index] {
            let new = scopes[index], was = old.scopes[index]
            guard new.count >= 10, was.count >= 10, new[0] == Self.effectKind, was[0] == Self.effectKind else { return nil }
            moved = true
            normalized.scopes[index] = was
            // A projective scope (flattens word 2) compares its numbers here, before the outer-clip words, so a change in
            // one is named for what it is and an outer pan composed onto it refuses too (`PJ-K`).
            if new[3] == Self.projectiveFlag || was[3] == Self.projectiveFlag {
                refusal = refusal ?? "effectProjective"; continue
            }
            if new.count != was.count { refusal = refusal ?? "effectScopeChanged"; continue }
            // Indices 0...3: kind, alpha, entry clip depth, flattens; 4...9 the six affine numbers; 10... the outer clip.
            if new[3] != was[3] { refusal = refusal ?? "effectFlatteningChanged"; continue }
            if new[1] != was[1] || new[2] != was[2] { refusal = refusal ?? "effectScopeChanged"; continue }
            var word = 10
            var same = true
            while word < new.count {
                if new[word] != was[word] {
                    // Words 11...18 are the bounds and radii of an outer mask the flag at 10 says is there; the flag, the depth and
                    // whatever follows (a shadow, a blur) must be equal (`FS-AB`).
                    if allowingClip, new[10] == 1, was[10] == 1, word >= 11 && word <= 18 { clipChanged = true } else { same = false; break }
                }
                word += 1
            }
            if !same { refusal = refusal ?? "effectClipChanged"; clipChanged = false; continue }
        }
        return (normalized, moved, refusal, clipChanged)
    }

    /// Whether the scopes differ from `old`'s only in the translation words (8, 9) of effect scopes.
    func scopesDifferOnlyByTranslation(from old: AmbientKey) -> Bool {
        guard scopes.count == old.scopes.count else { return false }
        var moved = false
        var normalized = self
        for index in scopes.indices where scopes[index] != old.scopes[index] {
            let new = scopes[index], was = old.scopes[index]
            guard new.count == was.count, new.count >= 10, new[0] == Self.effectKind,
                  new[3] != Self.projectiveFlag, was[3] != Self.projectiveFlag else { return false }
            var a = new, b = was
            a[8] = 0; a[9] = 0; b[8] = 0; b[9] = 0
            guard a == b else { return false }
            moved = true
            normalized.scopes[index] = was
        }
        return moved && normalized == old
    }

    /// `ReplayKey.effectRelation(from:)` on the ambient alone (`RZ-B`).
    func effectRelation(from old: AmbientKey) -> EffectRelation {
        guard let diff = effectScopeDiff(against: old, allowingClip: true), diff.moved, diff.normalized == old else { return .unrelated }
        if let refusal = diff.refusal { return .refused(refusal) }
        return scopesDifferOnlyByTranslation(from: old) ? .translation : .affine
    }
}

struct ReplayKey: Equatable {
    var rects: [Float]
    var interior: Int
    /// The subtree's signature relative to the first top node's origin (`FS-D`): `interior` without the position.
    var shapeInterior: Int
    var nodeCount: Int
    var ambient: AmbientKey

    /// Whether this (the new) key is `old` with only the translation of outer render-effect scopes moved (`RK-G`,
    /// `RK-S`): the recorded leaves are those before any outer scope applies, so replaying them through the live
    /// scopes is arithmetic-for-arithmetic what a fresh paint does at the new translation.
    func differsOnlyByEffectTranslation(from old: ReplayKey) -> Bool {
        guard rects == old.rects, interior == old.interior, nodeCount == old.nodeCount else { return false }
        return ambient.scopesDifferOnlyByTranslation(from: old.ambient)
    }

    /// How this (the new) key's outer render-effect scopes stand against `old`'s (`RZ-B`): a pure translation (`RK-G`), an affine
    /// change of the scopes' six numbers with every other part equal (a zoom or a rotation: the recorded leaves are those before any
    /// outer scope applies, so replaying them through the live scopes is arithmetic-for-arithmetic what a fresh paint does,
    /// `RZ-A`), a named refusal (the scopes differ only in effect scopes, but in a part a re-entry cannot reproduce), or unrelated
    /// (anything else differs: an ordinary miss, never counted here).
    func effectRelation(from old: ReplayKey) -> EffectRelation {
        guard rects == old.rects, interior == old.interior, nodeCount == old.nodeCount else { return .unrelated }
        return ambient.effectRelation(from: old.ambient)
    }

    /// Whether this key is `old` with only the affine numbers of outer render-effect scopes changed (`RZ-B`), a pure translation
    /// included.
    func differsOnlyByEffectAffine(from old: ReplayKey) -> Bool {
        switch effectRelation(from: old) {
        case .translation, .affine: true
        case .unrelated, .refused: false
        }
    }
}

/// `ReplayKey.effectRelation(from:)` (`RZ-B`).
enum EffectRelation: Equatable {
    case unrelated, translation, affine
    case refused(String)
}

// MARK: - The record

/// One occurrence's paint products (`SB-B`), replayed in the order a fresh paint makes them.
@MainActor
final class RetainedRecord {
    /// Whether every glyph the record replays names a slot `isPacked` knows (`GL-K`): a record made in an attempt that packed a glyph
    /// the rollback forgot would draw an empty sprite.
    func glyphSlotsAre(packed isPacked: (MUIBounds) -> Bool) -> Bool {
        for ops in [scene, finalScene ?? []] {
            for op in ops {
                for (primitives, _) in op.leaves {
                    for primitive in primitives {
                        if case .glyph(let glyph) = primitive.kind, glyph.atlasBounds.size.width > 0, !isPacked(glyph.atlasBounds) { return false }
                    }
                }
            }
        }
        return true
    }

    var key: ReplayKey
    /// `ContentMemoStore.Entry.serial` of the getter evaluation the record was made under.
    var contentSerial = 0
    /// The `@State` slots bound under the component and their versions (`SB-K`).
    var versions: [(GlobalElementID, UInt64)] = []
    /// The leaves where the occurrence's own paint scopes end, for a replay inside another recording or
    /// under an outer scope that captures, shadows, blurs or composites.
    var scene: [RetainLog.SceneOp] = []
    /// The primitives as they reached the scene, for a replay with no other recorder open when every
    /// outer scope is a plain effect (a pure map the key holds): the scopes are not processed again
    /// (`SB-AB`). `nil` when an outer scope is not a plain effect.
    var finalScene: [RetainLog.SceneOp]?
    /// Whether `finalScene` is `scene` itself: a record made with no paint scope open around it (`entryHeight == 0`) has the
    /// same ops in both, so one array stands for both and a translation moves it once (`SB-AG`).
    var finalIsScene = false
    var marks: [GlobalElementID] = []
    var touches: [RetainLog.Touch] = []
    /// The entries read-only accesses kept live under the paint (`RW-E`).
    var lives: [GlobalElementID] = []
    /// The surface calls the paint made (`TRM-BB`), replayed by `Frame.replaySurfaces`.
    var surfaces: [RetainLog.SurfaceNote] = []
    var paintWork = 0
    /// The default-fade unit ranges the occurrence's paint noted, relative to the sequence its window opened at, and how
    /// many primitives it emitted (`XF-H` item 8): a replay re-notes them at the current sequence, and drops them when it
    /// emits another count.
    var ranges: [UnitRange] = []
    var emitted = 0
    var matched: [(key: GlobalElementID, range: Range<Int>)] = []
    /// Whether a leaf of the occurrence passed a paint scope opened inside it: such a record is not moved by an add (`FS-D`).
    var innerScopes = false
    /// Made as master made it, a scope seen through having been uncountable (`FS-Z`): the merged leaf, the true count and ranges, no clip list.
    var fallback = false
    /// Whether the paint culled something by the clip it read (`FS-AB`): a larger clip would have emitted what the record never held, so a record
    /// with this set is not re-masked for a changed entry clip (`RetainLog.noteClipRead`).
    var readsClipForVisibility = false
    /// The clips the occurrence pushed, relative to its first top node (`FS-V`); `nil` when it pushed none.
    var innerClips: [InnerClip]?
    /// Whether a clip of the record opens a crossing mask scope at the position it stands at (`FS-Z`): its leaves are those before the mask.
    var opensCrossingScope: Bool { InnerClip.anyScope(in: innerClips) }
    /// Whether the build, prepaint and paint windows were all observed when the record was made
    /// (`SB-V`). A record made on a frame that skipped the build and prepaint sessions (the frame a
    /// valid record missed on) covers only its paint, so it is not replayed: the next frame observes
    /// all three and records again.
    var coverageComplete: Bool { coverageBuild && coveragePrepaint }
    /// The two halves of `coverageComplete`, kept apart so a trace names the one that failed (`DM-F`).
    var coverageBuild = true
    var coveragePrepaint = true
    /// What the occurrence's prepaint registered (`RK-E`), or `nil` when it could not be recorded.
    var prepaint: PrepaintLedger?

    init(key: ReplayKey) { self.key = key }
}

// MARK: - Observation sessions

/// One observation window of an occurrence (`SB-V`): the build recursion, prepaint or paint.
final class RetainedSession {
    let token = ContentMemoToken()
    /// Locked (`MO-A`): the handler compares it on any thread.
    let serialFlags = MemoFlags()
    var serial: Int {
        get { serialFlags.serial }
        set { serialFlags.serial = newValue }
    }
    let label: String
    /// This window's bit in the entry's consumed set (`RK-AX`).
    let bit: UInt8
    init(_ label: String, bit: UInt8) {
        self.label = label
        self.bit = bit
    }
    /// The thread that is retiring a session right now (`RK-AQ`): Observation runs `onChange` inline on the writing thread, so a fire that finds its own
    /// thread here was raised by that retirement, whichever thread the frame is built on (off Darwin a test's main actor is a pool thread).
    nonisolated(unsafe) static var retiringThread: Thread?

    /// Runs `body` inside a fresh session; the previous one is retired first (the serial moves on,
    /// then the token write fires it, and its handler finds a stale serial — `IV-L` item 5).
    @MainActor
    func run<R>(entry: ContentMemoStore.Entry, store: ContentMemoStore, _ body: () -> R) -> R {
        serial &+= 1
        entry.flags.rearm(bit)   // `RK-AX`
        Self.retiringThread = Thread.current
        token.tick &+= 1
        Self.retiringThread = nil
        let handle = RetainedHandle(entry: entry, store: store, session: self, serial: serial,
                                    consumedBit: store.consumesFiredSessions ? bit : 0)
        return withObservationTracking({
            _ = token.tick
            return body()
        }, onChange: {
            handle.fire()
        })
    }
}

private final class RetainedHandle: @unchecked Sendable {
    // Weak (`IV-S`): the closure lives in the observed model's registrar; see `ContentMemoHandle`.
    weak var entry: ContentMemoStore.Entry?
    weak var store: ContentMemoStore?
    weak var session: RetainedSession?
    let entryFlags: MemoFlags
    let sessionFlags: MemoFlags
    let serial: Int
    let sessionLabel: String
    let sessionBit: UInt8

    init(entry: ContentMemoStore.Entry, store: ContentMemoStore, session: RetainedSession, serial: Int, consumedBit: UInt8) {
        self.sessionLabel = session.label
        self.sessionBit = consumedBit
        self.entry = entry
        self.store = store
        self.session = session
        self.entryFlags = entry.flags
        self.sessionFlags = session.serialFlags
        self.serial = serial
    }

    func fire() {
        // Flag first, any thread, under the locks (`MO-A`, `MO-G`); a retired session's fire changes nothing.
        let live = sessionFlags.serial == serial
        let retired = RetainedSession.retiringThread === Thread.current
        if live {
            if RetainedTrace.active { entryFlags.lastFireCause = "\(sessionLabel): " + RetainedTrace.writerCause() }
            // `RK-AX`: a live session fired by a retirement was fired by a descendant's (its own serial moves first): nested
            // `withObservationTracking` merged that descendant's token read into this one, and a session fires once.
            if retired { entryFlags.consume(sessionBit) }
            entryFlags.fireRetained()
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { self.bookkeep(live, retired: retired) }
        } else {
            Task { @MainActor in self.bookkeep(live, retired: retired) }
        }
    }

    @MainActor private func bookkeep(_ live: Bool, retired: Bool) {
        guard live, let session, let store else { return }
        if let entry { store.noteRetainedFire(entry) }   // `SB-AF`
        RetainedTrace.emit("retained session fired: \(session.label)\(RetainedTrace.causeSuffix(of: entry))")
        // A fire raised by a session being retired inside this very build (`RK-AQ`): the enclosing occurrences are flagged above and miss in this frame,
        // so it asks for no frame of its own (it was the extra frame of the first change under a record a focus left armed).
        if !retired { store.markDirty?() }
    }
}

// MARK: - The build window

/// What the build recursion of one occurrence leaves for its paint (`SB-K`): kept in the component's
/// layout box.
@MainActor
final class RetainedBuild {
    let key: ContentMemoStore.Key
    let topNodes: [LayoutNodeID]
    /// The range of `StateTable.markJournal` the build covered: the slots bound under the component,
    /// read only when a record is made.
    let journal: Range<Int>
    /// The range of `StateTable.readJournal` the build covered (`RW-D`).
    let reads: Range<Int>
    let timeVarying: Bool
    /// Whether the build ran inside an observation window (`SB-V`).
    let observed: Bool
    /// Whether the build window was closed *because* the standing record was complete and clean (`AM-B`): no certain miss was known, so
    /// the record's own still-armed build session covers what a rebuild of an equal value reads. Set by `EquatableComponent` after `finish`.
    var closedOnRecord = false

    init(key: ContentMemoStore.Key, topNodes: [LayoutNodeID], journal: Range<Int>, reads: Range<Int> = 0..<0, timeVarying: Bool, observed: Bool) {
        self.key = key
        self.topNodes = topNodes
        self.journal = journal
        self.reads = reads
        self.timeVarying = timeVarying
        self.observed = observed
    }
}

/// The open build window of one occurrence.
@MainActor
struct RetainedBuildWindow {
    let journalLow: Int
    let readLow: Int
    let notes: Int

    init(frame: Frame) {
        journalLow = frame.stateTable.markJournal.count
        readLow = frame.stateTable.readJournal.count
        notes = frame.timeVaryingNotes &+ frame.animationStore.interpolationsSoFar
    }

    func finish(frame: Frame, key: ContentMemoStore.Key, nodes: [LayoutNodeID], observed: Bool) -> RetainedBuild {
        let now = frame.timeVaryingNotes &+ frame.animationStore.interpolationsSoFar
        return RetainedBuild(key: key, topNodes: nodes, journal: journalLow..<frame.stateTable.markJournal.count,
                             reads: readLow..<frame.stateTable.readJournal.count,
                             timeVarying: now != notes, observed: observed)
    }
}

/// A test seam (`MO-F`): runs on the main actor between a record being stored and its `observedChange` clear, the
/// one point where a fire can land after the sessions were armed. `nil` outside tests; `package`, so an app cannot spell it.
package enum RetainedTestingHooks {
    nonisolated(unsafe) package static var beforeRecordClear: (@MainActor () -> Void)?
    /// Closes every prepaint observation window (`DM-M`): a record made then is honest, `coveragePrepaint == false` with the build half
    /// still observed, the one state the two halves differ in. Without it no window reaches that state (the prepaint window opens
    /// whenever the build's did), so a swapped half was an equivalent mutant.
    nonisolated(unsafe) package static var closesPrepaintWindow = false
    /// Observation windows opened by `.equatable()` occurrences (`AM-A`): a steady hit frame opens none, so a predictor that says
    /// "moved" in a frame that did not move shows here. Counts work, never read outside tests.
    nonisolated(unsafe) package static var buildWindowsOpened = 0
    nonisolated(unsafe) package static var prepaintWindowsOpened = 0
}

// MARK: - The phase object

/// What prepaint hands to paint (`SB-`): carried in `ComponentPrepaint`'s box.
@MainActor
final class RetainedPhase {
    let build: RetainedBuild
    let entry: ContentMemoStore.Entry
    /// Whether prepaint ran inside an observation window, as the build did; also true when the geometry just read differs from the
    /// standing record's (`AM-A`: the paint key will differ, so the record that miss makes must cover this prepaint).
    var prepaintObserved: Bool
    /// The paint decision found a miss confined to the occurrence's geometry with every other conjunct held and the build window closed
    /// on a clean record: the record made keeps the build half (`AM-B`).
    var inheritsBuildCoverage = false
    /// The paint decision held this occurrence plain for a `FocusBackoff` (`RK-AS`): a state write its paint makes is a transient taint the missing recorder cannot see.
    var heldByBackoff = false
    /// `MemoFlags.changes` when the phase opened, before the paint session is armed (`MO-F`).
    let changesAtStart: Int
    /// The occurrence's rects and layout signature, read once at prepaint and shared by both keys.
    var rects: [Float] = []
    var interior = 0
    var shapeInterior = 0
    var nodeCount = 0
    /// The prepaint key this frame computed, and the ledger this frame's prepaint made (`nil` when it was
    /// refused or tainted) or replayed (`RK-E`).
    var prepaintKey: PrepaintKey?
    /// The focused element under the occurrence as the prepaint decision read it and as the paint decision reads it (`RK-AQ`): the ledger's and the record's
    /// `focusedUnder`. They differ in a frame whose focus moved at the prepaint/paint boundary.
    var prepaintFocus: GlobalElementID?
    var paintFocus: GlobalElementID?
    var ledger: PrepaintLedger?
    var replayed: PrepaintLedger?
    /// The range of `StateTable.readJournal` this frame's own prepaint covered (`RW-D`); empty when replayed.
    var prepaintReads: Range<Int> = 0..<0
    /// Whether the paint decision replayed the record at a translated position (`RK-G`, `RK-S`).
    var translatedPaint = false
    /// The paint record moved to this frame's position (its leaves and the clips with the flags of the position, `FS-D`, `FS-Z`), when verify mode replays a copy
    /// and keeps the record. One reference, so a phase, made for every occurrence every frame, holds one word for both.
    var translatedCopy: MovedPaintCopy?
    /// The attempt to move the record, kept between prepaint and paint (`FS-D`).
    var paintTranslationMemo: PaintTranslationMemo?
    /// Whether this occurrence's prepaint already counted the refusal of a combined layout and effect move (`EL-C`), so the paint does not.
    var effectRefusalCounted = false
    /// Whether the occurrence was grafted (`RK-B`): no element layout, so prepaint and paint can only replay.
    var grafted = false
    /// Whether its prepaint asked for the frame to be redone: paint then does nothing.
    var abandoned = false
    /// The prepaint decision's guard names and the reason a passing guard still ran (`DM-F`), set only while `RetainedTrace.active`.
    var prepaintInvalidation: [String] = []
    var prepaintNote: String?
    /// What the paint decision found (refusal, miss reasons, a translation refusal), set only while `RetainedTrace.active`: the cause a redo line names (`RK-AP`).
    var paintNote: String?

    init(build: RetainedBuild, entry: ContentMemoStore.Entry, prepaintObserved: Bool) {
        self.build = build
        self.entry = entry
        self.prepaintObserved = prepaintObserved
        self.changesAtStart = entry.flags.changes
    }
}

/// A moved copy of a record for verify mode (`FS-D`, `FS-Z`).
final class MovedPaintCopy {
    let scene: [RetainLog.SceneOp]
    let clips: [InnerClip]?
    init(scene: [RetainLog.SceneOp], clips: [InnerClip]?) { self.scene = scene; self.clips = clips }
}

/// What paint does with an occurrence (`SB-AA`).
enum RetainedPaintMode {
    /// Replay the record.
    case hit(RetainedRecord)
    /// Run paint under a recorder; `old` is the record verify mode compares against.
    case record(SubtreeRecorder, ReplayKey, old: RetainedRecord?)
    /// Run paint, record nothing (ineligible now).
    case plain
}

// MARK: - Frame: the key, the ledger, windows, replay

extension Frame {
    /// A snapshot of the ledger channels (`SB-E`).
    func ledgerSnapshot() -> LedgerSnapshot {
        var s = LedgerSnapshot()
        s.timeNotes = timeVaryingNotes
        s.interpolations = animationStore.interpolationsSoFar
        let retained = stateTable.contentMemos.retained
        s.work = elementPaints &+ retained.skippedPaints
        return s
    }

    /// Why this occurrence cannot be keyed now, or `nil` (`SB-J`): contexts the key cannot hold.
    func retainedEntryRefusal(build: RetainedBuild) -> String? {
        if build.timeVarying { return "timeVarying" }
        if leafGroup != nil { return "leafGroup" }
        if environmentTop.uncomparableCustomCount > 0 { return "uncomparableEnvironmentKey" }
        if transactionTop.animation != nil { return "transaction" }
        return nil
    }

    private func flat(_ b: Bounds<Pixels>) -> [Float] {
        [b.origin.x.value, b.origin.y.value, b.size.width.value, b.size.height.value]
    }

    /// An affine map is its six numbers, as it always was; a projective one appends `g`, `h`, `i` (`PJ-K`).
    private func flat(_ a: Homography2D) -> [Double] {
        a.isAffine ? [a.a, a.b, a.c, a.d, a.tx, a.ty] : [a.a, a.b, a.c, a.d, a.tx, a.ty, a.g, a.h, a.i]
    }

    private func flat(_ m: MUIBounds) -> [Double] {
        [Double(m.origin.x), Double(m.origin.y), Double(m.size.width), Double(m.size.height)]
    }

    private func flat(_ c: MUICorners) -> [Double] {
        [Double(c.topLeft), Double(c.topRight), Double(c.bottomRight), Double(c.bottomLeft)]
    }

    /// The ambient half of the replay key (spec §4.2), read **at paint**: the paint-only stacks (opacity,
    /// scopes) exist only there.
    func retainedAmbientKey() -> AmbientKey {
        let radii = activeClipRadii
        var scopeVectors: [[Double]] = []
        scopeVectors.reserveCapacity(paintScopes.count)
        for scope in paintScopes {
            var v: [Double] = []
            v.reserveCapacity(64)  // `PA-I`: one buffer for the `+=` chain below
            v += [Double(scope.kind.hashValue), Double(scope.effect.alpha), Double(scope.entryClipDepth),
                               scope.effect.homography.isAffine ? (scope.flattens ? 1 : 0) : AmbientKey.projectiveFlag]
            v += flat(scope.effect.homography)
            if let outer = scope.outer {
                v += [1] + flat(outer.bounds) + flat(outer.radii) + [Double(outer.depth)]
            } else {
                v += [0]
            }
            if let shadow = scope.shadow {
                v += [1, Double(shadow.color.h), Double(shadow.color.s), Double(shadow.color.l), Double(shadow.color.a),
                      shadow.radius, shadow.dx, shadow.dy] + flat(shadow.mask) + flat(shadow.radii)
            } else {
                v += [0]
            }
            if let blur = scope.blur { v += [1, blur.radius] + flat(blur.mask) + flat(blur.radii) } else { v += [0] }
            scopeVectors.append(v)
        }
        return AmbientKey(
            clip: flat(activeClip) + [radii.topLeft.value, radii.topRight.value, radii.bottomRight.value,
                                      radii.bottomLeft.value],
            offset: [activeOffset.x.value, activeOffset.y.value],
            layerOpacityScale: [Float(activeLayer), activeOpacity, scaleFactor,
                                contentSize.width.value, contentSize.height.value],
            depths: [clipDepth, clipBase, flatteningClipBase ?? -1, paintScopes.count],
            scopes: scopeVectors,
            shared: sharedEnvironmentFingerprint(),
            snappingTransaction: transactionTop.animation == nil,
            disablesAnimations: transactionTop.disablesAnimations,
            atlasGeneration: glyphAtlas.layoutGeneration)
    }

    func retainedKey(_ phase: RetainedPhase) -> ReplayKey {
        ReplayKey(rects: phase.rects, interior: phase.interior, shapeInterior: phase.shapeInterior,
                  nodeCount: phase.nodeCount, ambient: retainedAmbientKey())
    }

    /// Reads the occurrence's rects and layout signature into `phase` (once per occurrence per frame).
    func readRetainedGeometry(into phase: RetainedPhase) {
        var rects: [Float] = []
        rects.reserveCapacity(phase.build.topNodes.count * 4)
        for node in phase.build.topNodes { rects += flat(bounds(of: node)) }
        var origin = (x: 0.0, y: 0.0)
        if let first = phase.build.topNodes.first { let r = tree.layout(lowering.alias(first)); origin = (r.x, r.y) }
        let signatures = tree.subtreeSignatures(of: phase.build.topNodes, relativeTo: origin)
        phase.rects = rects; phase.interior = signatures.absolute; phase.shapeInterior = signatures.relative
        phase.nodeCount = signatures.count
    }

    /// The focused element when it is `id` or under it (`RK-AQ`): the one id every focus read inside the occurrence is a function of, since only
    /// the focused element reads focus. Stored in the ledger (prepaint time) and the record (paint time) and compared as a decision input.
    func retainedFocus(under id: GlobalElementID) -> GlobalElementID? {
        guard let focused = focusedElement, focused.isOrDescends(from: id) else { return nil }
        return focused
    }

    // MARK: Windows

    func openRecorderWindow(_ recorder: SubtreeRecorder) {
        if retainLog == nil {
            // The log's two arrays are the store's, kept between frames with their capacity (`FS-Z`): a log is made every frame and its arrays grow by doubling.
            let log = RetainLog(), memos = stateTable.contentMemos
            log.scene = memos.logSceneScratch; memos.logSceneScratch = []
            log.virtualRanges = memos.logRangesScratch; memos.logRangesScratch = []
            retainLog = log
        }
        guard let log = retainLog else { preconditionFailure("the log was made above when absent") }
        recorder.entryHeight = paintScopes.count
        recorder.readLow = stateTable.readJournal.count
        recorder.from = log.current
        recorder.before = ledgerSnapshot()
        recorder.rangesFrom = animationStore.transitions.ranges.count
        recorder.sequenceFrom = scene.nextEmissionSequence
        recorder.virtualFrom = log.virtualSequence(recorder.sequenceFrom)
        recorder.matchedFrom = animationStore.matched.noted.count
        stateTable.contentMemos.retained.ledgerSnapshots += 1
        log.recorders.append(recorder)
    }

    /// The last recorder closed: the log goes, its arrays back to the store emptied with their capacity, unless they grew past what a frame needs (`FS-Z`).
    func releaseRetainLog(_ log: RetainLog) {
        retainLog = nil
        let memos = stateTable.contentMemos
        if log.scene.capacity <= RetainLog.scratchLimit {
            log.scene.removeAll(keepingCapacity: true)
            memos.logSceneScratch = log.scene
        }
        if log.virtualRanges.capacity <= RetainLog.scratchLimit {
            log.virtualRanges.removeAll(keepingCapacity: true)
            memos.logRangesScratch = log.virtualRanges
        }
    }

    /// Closes the recorder's window and returns what it covered.
    func closeRecorderWindow(_ recorder: SubtreeRecorder) -> (to: RetainLog.Marks, after: LedgerSnapshot) {
        guard let log = retainLog else { preconditionFailure("a recorder window closed with none open") }
        let to = log.current
        let after = ledgerSnapshot()
        stateTable.contentMemos.retained.ledgerSnapshots += 1
        if let reason = recorder.before.movedChannel(to: after), recorder.taint == nil { recorder.noteTaint(reason) }
        return (to, after)
    }

    // MARK: Replay

    /// Whether every state entry a record read still has the version it read (`PA-H`: a loop, not `allSatisfy`).
    func retainedVersionsUnchanged(_ versions: [(GlobalElementID, UInt64)]) -> Bool {
        for (id, version) in versions where stateTable.entryVersion(id) != version { return false }
        return true
    }

    func replayPaint(_ r: RetainedRecord, translated: Bool = false, scene movedScene: [RetainLog.SceneOp]? = nil,
                     clips movedClips: [InnerClip]? = nil, layoutOrigin: (x: Float, y: Float)? = nil) {
        let sequenceBase = scene.nextEmissionSequence
        let rangeBase = animationStore.transitions.ranges.count
        let virtualBase = retainLog?.virtualSequence(sequenceBase)
        let clips = movedClips ?? r.innerClips
        let flagged = InnerClip.anyScope(in: clips)   // `FS-Z`: a clip that opens a crossing mask scope at this position
        // A nested record's unit ranges re-noted under a scope seen through are collapsed where a record with no scope holds them whole (`FS-Z`).
        if !r.ranges.isEmpty, let seen = retainLog?.seenScope { seen.inexact = true }
        var crossings: [CrossingMeasure] = []
        // A record replayed at a translated position goes through the live scopes (`RK-S`): the final stream holds
        // the old translation in its coordinates.
        if !translated, retainLog?.needsLeaves != true, let final = r.finalScene {
            // No other live recorder wants the leaves where an outer scope would pass them: straight in.
            // `insertLeaves`, not `insertIntoScene`: a replayed opacity group composites again (`GO-G`).
            // One group per op is the common case (a glyph, a rect): it goes in as it stands, with no flattened copy (`SB-AG`).
            if flagged, let clips {
                crossings = insertFinalStream(final, clips: clips)
            } else {
                for op in final {
                    if op.leaves.count == 1 { insertLeaves(op.leaves[0].0) } else { insertLeaves(op.leaves.flatMap(\.0)) }
                }
            }
        } else {
            let ops = movedScene ?? r.scene
            if let clips, let origin = layoutOrigin, retainLog != nil || flagged {
                // A record whose clip opens a scope here and has no final stream yet takes the stream this replay makes (once per move, `FS-Z`).
                let captures = flagged && r.finalScene == nil && movedScene == nil && movedClips == nil && paintScopes.isEmpty
                if captures { stateTable.contentMemos.finalTap = [] }
                crossings = replayOps(ops, clips: clips, origin: origin, log: retainLog, rangeBase: rangeBase)
                if captures, let tapped = stateTable.contentMemos.finalTap { r.finalScene = tapped; r.finalIsScene = false }
                stateTable.contentMemos.finalTap = nil
            } else {
                for op in ops { processScopes(op.leaves, from: op.boundary, depth: op.depth) }
            }
        }
        for id in r.marks { stateTable.mark(id) }
        for id in r.lives { stateTable.touchLive(id); retainLog?.lives.append(id); prepaintLog?.lives.append(id) }
        if !r.surfaces.isEmpty { replaySurfaces(r.surfaces) }
        if r.readsClipForVisibility { retainLog?.noteClipRead() }   // `FS-AB`: a record nested in another one carries what it read
        for (id, _) in r.versions { stateTable.noteRead(id) }
        for touch in r.touches { animationStore.replay(touch) }
        // A replay re-notes the unit ranges its paint stood for, at the sequence it started at (`XF-H` item 8); another
        // emitted count drops them, and the ghost of a removal then draws nothing but still parks. A record that crossed holds its count and ranges as a paint
        // with no scope counts them: the scope seen through collected what it emitted otherwise, which the true ranges are converted by (`FS-Z`).
        let emittedNow = scene.nextEmissionSequence - sequenceBase
        var shrink = 0
        for crossing in crossings { shrink += crossing.captured - crossing.emitted }
        if !r.ranges.isEmpty, emittedNow == r.emitted - shrink, !Self.crossingsUncounted(crossings, in: clips) {
            if crossings.isEmpty {
                animationStore.transitions.renoteRanges(r.ranges, base: sequenceBase)
            } else if let clips {
                for range in Self.trueRanges(of: r.ranges, clips: clips, crossings: crossings, base: sequenceBase) {
                    animationStore.transitions.noteRange(range.unit, start: range.start, end: range.end)
                }
            }
            if let log = retainLog, log.virtualActive, let virtualBase {
                for range in r.ranges { log.noteVirtualRange(range.unit, start: range.start + virtualBase, end: range.end + virtualBase) }
            }
        }
        if !r.matched.isEmpty {
            retainLog?.noteMatchedGroup()
            animationStore.matched.renote(r.matched, base: emittedNow == r.emitted - shrink ? sequenceBase : nil)
        }
        stateTable.contentMemos.retained.skippedPaints += r.paintWork
        stateTable.contentMemos.retained.replayedOps += r.scene.count
    }

    /// Whether a scope the replay crossed has clip counts that saturated: the ranges cannot be converted (`FS-Z`). Clips that open no scope are not read.
    static func crossingsUncounted(_ crossings: [CrossingMeasure], in clips: [InnerClip]?) -> Bool {
        guard let clips else { return false }
        for crossing in crossings where clips[crossing.clip].isUncounted { return true }
        return false
    }

    /// What one replayed crossing scope collected (`captured`), what its close emitted, and the true sequence it opened at (`FS-Z`), for the clip at `clip`.
    struct CrossingMeasure {
        var clip: Int
        var open: Int
        var captured: Int
        var emitted: Int
    }

    /// `final` (a record's final stream) into the scene, measuring each crossing scope the clips open: the merged leaf of a clip is the op at the index of its first
    /// scene op less what the scopes before it collapsed (`FS-Z`).
    private func insertFinalStream(_ final: [RetainLog.SceneOp], clips: [InnerClip]) -> [CrossingMeasure] {
        var shrink = 0
        var at: [(clip: Int, index: Int, captured: Int)] = []
        for (index, clip) in clips.enumerated() where clip.hasScope {
            let captured = Int(clip.hi - clip.lo)
            at.append((index, Int(clip.lo) - shrink, captured))
            shrink += max(captured - 1, 0)
        }
        var out: [CrossingMeasure] = []
        var next = 0
        for index in 0...final.count {
            var merged: Int?
            while next < at.count, at[next].index == index {
                out.append(CrossingMeasure(clip: at[next].clip, open: scene.nextEmissionSequence, captured: at[next].captured, emitted: 0))
                if at[next].captured > 0 { merged = out.count - 1 }
                next += 1
            }
            guard index < final.count else { break }
            let before = scene.nextEmissionSequence
            let op = final[index]
            if op.leaves.count == 1 { insertLeaves(op.leaves[0].0) } else { insertLeaves(op.leaves.flatMap(\.0)) }
            if let merged { out[merged].emitted = scene.nextEmissionSequence - before }
        }
        return out
    }

    /// The record's unit ranges as the true sequence has them where it stands now (`FS-Z`): a range noted inside a crossing scope is collapsed where the scope
    /// opened, every other endpoint is moved back by what the scopes closed before it collected and did not emit. `base` is the true sequence the replay began at.
    static func trueRanges(of ranges: [UnitRange], clips: [InnerClip], crossings: [CrossingMeasure], base: Int) -> [UnitRange] {
        // Each crossing's span in the record's own (virtual) offsets: where it opened and where it closed.
        var spans: [(open: Int, close: Int, shrink: Int)] = []
        var shift = 0
        for crossing in crossings {
            let open = crossing.open - base + shift
            spans.append((open, open + crossing.captured, crossing.captured - crossing.emitted))
            shift += crossing.captured - crossing.emitted
        }
        func moved(_ x: Int) -> Int {
            var back = 0
            for span in spans where x >= span.close { back += span.shrink }
            return base + x - back
        }
        var out: [UnitRange] = []
        out.reserveCapacity(ranges.count)
        for (index, range) in ranges.enumerated() {
            var collapsed: Int?
            for crossing in crossings {
                let clip = clips[crossing.clip]
                if index >= Int(clip.rangesBefore), index < Int(clip.rangesBefore) + Int(clip.insideCount) { collapsed = crossing.open }
            }
            if let collapsed {
                out.append(UnitRange(unit: range.unit, start: collapsed, end: collapsed))
            } else {
                out.append(UnitRange(unit: range.unit, start: moved(range.start), end: moved(range.end)))
            }
        }
        return out
    }

    /// `ops` into the open recorders, with the clips the record pushed noted between them as a fresh paint would (`FS-V`): an
    /// outer record that holds this occurrence's leaves holds the clips their masks came from. The clips are made absolute at
    /// `origin`, where the occurrence stands now; each push opens before the first op it covers and pops after the last. **A clip that opens a crossing
    /// scope** (`hasScope`, `FS-Z`) opens it again here, after its push and before the ops it covers, and closes it after them: the ops are the leaves before
    /// the mask, and the scope is the one a fresh paint opens. Answers what each such scope collected and emitted.
    private func replayOps(_ ops: [RetainLog.SceneOp], clips: [InnerClip], origin: (x: Float, y: Float), log: RetainLog?,
                           rangeBase: Int) -> [CrossingMeasure] {
        var cursor = 0
        var open: [Int] = []
        var scopes: [(clip: Int, scope: PaintScope, ordinal: Int, open: Int)] = []   // allocates only for a record that crosses
        var measured: [CrossingMeasure] = []
        func advance(to target: Int) {
            while cursor < target && cursor < ops.count {
                // The ops a scope opened here covers enter it: it is one more scope to process than the record's own (`FS-Z`).
                processScopes(ops[cursor].leaves, from: ops[cursor].boundary + scopes.count, depth: ops[cursor].depth)
                cursor += 1
            }
        }
        func close(_ index: Int) {
            advance(to: Int(clips[index].hi))
            if let top = scopes.last, top.clip == index {
                scopes.removeLast()
                let result = closeMaskScope(top.scope, ordinal: top.ordinal, maskDepth: Int(clips[index].depth) - 1, emittedAt: Int(clips[index].depth))
                measured.append(CrossingMeasure(clip: index, open: top.open, captured: result.captured, emitted: result.emitted))
            }
            log?.notePop(insideCount: clips[index].insideCount)
        }
        for index in clips.indices {
            let clip = clips[index]
            while let top = open.last, Int32(top) != clip.parent {
                close(top)
                open.removeLast()
            }
            advance(to: Int(clip.lo))
            let at = clip.moved(byX: origin.x, y: origin.y)
            log?.notePush(clip: at, rangeBase: rangeBase)
            open.append(index)
            if clip.hasScope {
                let parent = Self.parentState(of: index, in: clips, entryClip: activeClip, entryRadii: activeClipRadii, entryOffset: activeOffset, origin: origin)
                let bounds = Bounds(origin: Point(x: Pixels(at.x), y: Pixels(at.y)), size: Size(width: Pixels(at.width), height: Pixels(at.height)))
                let radii = Corners(topLeft: Pixels(clip.topLeft), topRight: Pixels(clip.topRight), bottomRight: Pixels(clip.bottomRight), bottomLeft: Pixels(clip.bottomLeft))
                let mask = Self.crossingMask(bounds, radii: radii, activeClip: parent.clip, activeRadii: parent.radii, activeOffset: parent.offset,
                                             scale: scaleFactor, layer: activeLayer)
                let openedAt = scene.nextEmissionSequence
                let (scope, ordinal) = openMaskScope(mask, seenThrough: opensSeenThrough, entryDepth: Int(clip.depth))
                scopes.append((index, scope, ordinal, openedAt))
            }
        }
        while let top = open.popLast() { close(top) }
        advance(to: ops.count)
        return measured
    }

    /// The clip in force where the clip at `index` was pushed: the state its parent left, or the entry state when it was pushed at the entry depth, folded with
    /// `pushClip`'s own arithmetic (`pushedClip`) from the first top node's layout origin `origin` (`FS-Z`). Allocates nothing.
    static func parentState(of index: Int, in clips: [InnerClip], entryClip: Bounds<Pixels>, entryRadii: Corners<Pixels>, entryOffset: Point<Pixels>,
                            origin: (x: Float, y: Float)) -> (clip: Bounds<Pixels>, radii: Corners<Pixels>, offset: Point<Pixels>) {
        let parent = Int(clips[index].parent)
        guard parent >= 0 else { return (entryClip, entryRadii, entryOffset) }
        let above = parentState(of: parent, in: clips, entryClip: entryClip, entryRadii: entryRadii, entryOffset: entryOffset, origin: origin)
        let c = clips[parent]
        let pushed = pushedClip(Bounds(origin: Point(x: Pixels(c.x + origin.x), y: Pixels(c.y + origin.y)),
                                       size: Size(width: Pixels(c.width), height: Pixels(c.height))),
                                offset: Point(x: Pixels(c.offsetX), y: Pixels(c.offsetY)),
                                radii: Corners(topLeft: Pixels(c.topLeft), topRight: Pixels(c.topRight),
                                               bottomRight: Pixels(c.bottomRight), bottomLeft: Pixels(c.bottomLeft)),
                                activeClip: above.clip, activeRadii: above.radii, activeOffset: above.offset,
                                atFlatteningEntry: c.atFlatteningEntry)
        return (pushed.clip, pushed.radii, pushed.offset)
    }

    // MARK: Decision and recording

    /// What prepaint hands to paint: the phase of an occurrence that retains, or `nil` (retention off,
    /// or no memo entry).
    func retainedPrepaintPhase(build: RetainedBuild) -> RetainedPhase? {
        let memos = stateTable.contentMemos
        guard let entry = memos.entry(for: build.key) else { return nil }
        guard memos.retainsSubtrees else {
            entry.record = nil
            return nil
        }
        let phase = RetainedPhase(build: build, entry: entry, prepaintObserved: entry.needsObservation && !RetainedTestingHooks.closesPrepaintWindow)
        readRetainedGeometry(into: phase)
        // `AM-A`: a standing record whose geometry differs from what was just read will miss on its key at paint, where it is too late
        // to open this window. Over-observing is sound; an unpredicted miss falls back to the second miss.
        if !phase.prepaintObserved, !RetainedTestingHooks.closesPrepaintWindow, let record = entry.record,
           record.key.rects != phase.rects || record.key.interior != phase.interior || record.key.shapeInterior != phase.shapeInterior {
            phase.prepaintObserved = true
        }
        // Counted where the window is decided, not where it runs: a steady frame whose prepaint replays never runs it, and a predictor
        // that wrongly said "moved" there would otherwise be invisible (mutation m4).
        if phase.prepaintObserved { RetainedTestingHooks.prepaintWindowsOpened += 1 }
        return phase
    }

    /// The decision of `EquatableComponent.paintGroup` (spec §3.1, `SB-AA`): replay, record, or run plain.
    func retainedPaintDecision(_ phase: RetainedPhase) -> RetainedPaintMode {
        let build = phase.build, entry = phase.entry
        let memos = stateTable.contentMemos
        phase.paintFocus = retainedFocus(under: build.key.id)   // `RK-AQ`
        if let reason = retainedEntryRefusal(build: build) {
            RetainedTrace.emit("retained paint refused \(RetainedTrace.path(build.key.id)) because \(reason)\(phaseFlags(phase))")
            if RetainedTrace.active { phase.paintNote = "paint refused: \(reason)" }
            entry.record = nil
            memos.retained.noteIneligible(.paint, reason: reason)
            return .plain
        }
        // `AM-D`, `AM-L`: the transaction's two members are not part of a retained key.
        let key = retainedKey(phase).transactionNormalised
        // `RK-AQ`: a focus path whose record could not be stored is left plain for a while, as it was before focus was a key.
        if let focus = phase.paintFocus, let backoff = memos.focusBackoff(for: build.key.id, focus: focus) {
            RetainedTrace.emit("retained paint focusBackoff \(RetainedTrace.path(build.key.id)) because \(backoff.reason)\(phaseFlags(phase))")
            if RetainedTrace.active { phase.paintNote = "paint focusBackoff: \(backoff.reason)" }
            phase.heldByBackoff = true
            entry.record = nil
            memos.retained.noteIneligible(.paint, reason: backoff.reason)
            return .plain
        }
        let underPress = retainedSubtreeHasPressOrSelection(under: build.key.id)
        if let old = entry.record {
            var inputs = PaintInvalidation.Inputs()
            inputs.observedChange = entry.observedChange
            inputs.coverageBuild = old.coverageBuild
            inputs.coveragePrepaint = old.coveragePrepaint
            inputs.serialMatches = old.contentSerial == entry.serial
            inputs.versionsUnchanged = retainedVersionsUnchanged(old.versions)
            inputs.underPress = underPress
            if let reads = entry.recordHover { inputs.hoverMoved = reads.answer(hovered: hoveredElement, under: build.key.id) != reads.hovered }   // `RK-AR`
            inputs.focusMoved = entry.recordFocus != phase.paintFocus
            inputs.ledgerIdentityDiffers = phase.replayed != nil && old.prepaint !== phase.replayed
            inputs.ledgerGain = old.prepaint == nil && phase.ledger != nil   // `RW-S`: a record made while the prepaint could leave no ledger takes this frame's
            let invalidation = PaintInvalidation(inputs)
            let valid = invalidation.isValid
            var effectTranslated = false
            // The entry clip changed with the effect's own outer mask and nothing moved (`FS-AB`): the leaves read at the entry depth are made over.
            var moved: PaintTranslation?
            if valid, old.key != key, memos.replaysPrepaint {
                if key.differsOnlyByEffectAffine(from: old.key) {
                    effectTranslated = true
                } else if memos.relatesChangedClip, let reclip = key.reclippedEffects(from: old.key) {
                    var reason: String?
                    switch reclip {
                    case .refused(let named): reason = named
                    case .related:
                        switch reclippedPaintRecord(old, to: key) {
                        case .moved(let translation): moved = translation
                        case .refused(let named): reason = named
                        }
                    }
                    // The same rule as the arm above: the paint names what a replayed prepaint did not (`RZ-B`).
                    if let reason, phase.replayed != nil { memos.retained.noteTranslationRefused(reason: reason) }
                } else if phase.replayed != nil, case .refused(let reason) = key.effectRelation(from: old.key) {
                    // A prepaint that replayed has already counted its own refusals; one that ran counted what it saw. A refusal
                    // only the paint sees, after a replayed prepaint, is the paint's to name (`RZ-B`).
                    memos.retained.noteTranslationRefused(reason: reason)
                }
            }
            // The occurrence's origin or scroll offset moved and nothing else did (`FS-D`): replay at the new position when the
            // add is exact, else refused by name and a miss.
            if valid, !effectTranslated, moved == nil, old.key != key, memos.replaysPrepaint, memos.translatesLayout,
               let combined = key.shiftAndEffects(from: old.key, relatingClip: memos.relatesChangedClip) {
                // `EL-B`: the delta is added in the occurrence's own space (the record's leaves are before every outer scope) and the
                // live scopes then apply the effect, so a layout move with equal effects (`effect == nil`, the old arm) and one with
                // an effect change are the same add; the effect numbers never enter it.
                if case .refused(let reason)? = combined.effect {
                    // A prepaint that ran counted what it saw (`phase.effectRefusalCounted`); one that replayed or saw nothing here
                    // leaves the name to the paint (`EL-C`).
                    if !phase.effectRefusalCounted { memos.retained.noteTranslationRefused(reason: reason) }
                } else {
                    switch paintTranslation(of: old, shift: combined.shift, key: key, phase: phase) {
                    case .moved(let translation): moved = translation
                    case .refused: break
                    }
                }
            }
            let translated = effectTranslated || moved != nil
            if valid && (old.key == key || translated) && surfaceRegistry.replays(old.surfaces) {
                refreshLedger(of: old, from: phase)
                memos.retained.hits += 1
                if translated { memos.retained.translated += 1; phase.translatedPaint = true }
                if phase.replayed != nil { entry.redoExponent = 0 }
                if let moved {
                    if retainedVerifiesFromEnvironment {
                        // Verify mode keeps the record it compares against and compares the fresh run with the record as moved (`SB-W`).
                        let (ops, clips) = copiedPaintTranslation(moved, of: old)
                        phase.translatedCopy = MovedPaintCopy(scene: ops, clips: clips)
                        if phase.replayed == nil { return .record(SubtreeRecorder(), key, old: old.moved(to: ops, clips: clips)) }
                    } else {
                        // The record is made over at the new position, in place (`FS-V`: nothing is copied), so the frames that follow replay
                        // it as an exact hit.
                        applyPaintTranslation(moved, to: old, key: key)
                    }
                    return .hit(old)
                }
                // A prepaint-replayed occurrence has no element prepaint state to paint from: verify mode checks
                // it at the window, by building the frame again with replay off (`RK-N`).
                if retainedVerifiesFromEnvironment, phase.replayed == nil { return .record(SubtreeRecorder(), key, old: old) }
                return .hit(old)
            }
            // `AM-B`: only the geometry differs and every other conjunct held: the build session the record kept armed covers the rebuild.
            if valid, phase.build.closedOnRecord, old.key.ambient == key.ambient, old.key.nodeCount == key.nodeCount {
                phase.inheritsBuildCoverage = true
            }
            RetainedTrace.emit(missLine(old, key: key, invalidation: invalidation, phase: phase))
        } else {
            RetainedTrace.emit("retained paint first-or-dropped \(RetainedTrace.path(build.key.id))\(phaseFlags(phase))")
            if RetainedTrace.active { phase.paintNote = "paint first-or-dropped" }
        }
        entry.record = nil
        return .record(SubtreeRecorder(), key, old: nil)
    }

    /// `FS-N`: a record that still stands keeps the prepaint ledger it was made with, so a ledger made under a prepaint
    /// context that has since changed (a `List` frame whose window was not yet bounded, with a client collecting, records
    /// the rows under the list's suppression exception, `AB-X`) would never be replaced while the paint record keeps
    /// hitting: its key then differs from every later frame's, in one part only, and no prepaint replays and no
    /// graft stands (F4). The prepaint that ran this frame made an exact ledger for the same, still valid, occurrence:
    /// it takes the old one's place when its key differs and every entry it read is one the record already versions.
    private func refreshLedger(of old: RetainedRecord, from phase: RetainedPhase) {
        guard phase.replayed == nil, let fresh = phase.ledger, let current = old.prepaint, current !== fresh,
              current.key != fresh.key || current.focusedUnder != fresh.focusedUnder else { return }
        for id in fresh.reads where !old.versions.contains(where: { $0.0 == id }) { return }
        old.prepaint = fresh
    }

    /// The flags of the frame a line was printed in: whether the prepaint replayed, the occurrence was grafted, the frame is a redo.
    private func phaseFlags(_ phase: RetainedPhase) -> String {
        guard RetainedTrace.active else { return "" }
        return " frame: replayed=\(phase.replayed != nil) grafted=\(phase.grafted) replayAllowed=\(stateTable.contentMemos.prepaintReplayAllowed)"
    }

    /// The miss line (`DM-F`): every conjunct of the decision that failed, then every key field that differs (a record that is
    /// valid but for its key misses on the key). An empty list prints `unclassified` and counts (a test asserts zero).
    private func missLine(_ old: RetainedRecord, key: ReplayKey, invalidation: PaintInvalidation, phase: RetainedPhase) -> String {
        guard RetainedTrace.active else { return "" }
        var why = invalidation.names
        why += old.key.describeDifference(from: key)
        if why.isEmpty {
            why = ["unclassified"]
            RetainedTrace.unclassified += 1
        }
        let cause = (invalidation.inputs.observedChange || !invalidation.inputs.serialMatches) ? RetainedTrace.causeSuffix(of: phase.entry) : ""
        phase.paintNote = (phase.paintNote.map { $0 + "; " } ?? "") + "paint miss [\(why.joined(separator: ", "))]"
        return "retained paint miss \(RetainedTrace.path(phase.build.key.id)) reasons=[\(why.joined(separator: ", "))]\(cause)\(phaseFlags(phase))"
    }

    /// Closes the paint window; stores the record, or counts why not.
    func finishRetainedPaint(_ phase: RetainedPhase, recorder: SubtreeRecorder, key: ReplayKey, old: RetainedRecord?) {
        let (to, after) = closeRecorderWindow(recorder)
        guard let log = retainLog else { preconditionFailure("a recorder window closed with none open") }
        log.recorders.removeAll { $0 === recorder }
        // `RK-AF`: an occurrence nested in this one returned from its paint without emitting its leaves because the frame is
        // abandoned for a redo (`noteRedoHole`). What this recorder holds is a hole, not the occurrence's paint: storing it
        // would replay the hole in the redo and every later frame, and verify mode would compare it with a complete fresh
        // run. Nothing is stored or compared (a standing record stays); the redo records the occurrence whole.
        if recorder.redoHole {
            if log.recorders.isEmpty { releaseRetainLog(log) }
            return
        }
        let from = recorder.from, before = recorder.before
        let record = RetainedRecord(key: key)
        // `RK-AR`: what the paint read of hover, nested replays included. An element asked about outside the occurrence is a read this record cannot be keyed on.
        let hover = closedHoverReads(recorder, occurrence: phase.build.key.id)
        if hover.outside, recorder.taint == nil { recorder.noteTaint("hoverReadOutside") }
        var seen = Set<GlobalElementID>()
        for id in stateTable.markJournal[phase.build.journal] where seen.insert(id).inserted {
            record.versions.append((id, stateTable.entryVersion(id)))
        }
        // The entries read-only accesses and peeks touched in the three windows (`RW-D`): build, prepaint (this frame's
        // own, or the replayed ledger's), paint.
        func addReads(_ range: Range<Int>) {
            for index in range {
                let id = stateTable.readJournal[index]
                if seen.insert(id).inserted { record.versions.append((id, stateTable.entryVersion(id))) }
            }
        }
        addReads(phase.build.reads)
        addReads(phase.prepaintReads)
        addReads(recorder.readLow..<stateTable.readJournal.count)
        if let ledger = phase.replayed {
            for id in ledger.reads where seen.insert(id).inserted { record.versions.append((id, stateTable.entryVersion(id))) }
        }
        record.coverageBuild = phase.build.observed || phase.inheritsBuildCoverage
        record.coveragePrepaint = phase.prepaintObserved
        record.prepaint = phase.ledger
        record.contentSerial = phase.entry.serial
        let ops = log.scene[from.scene..<to.scene]
        // `PA-H`: loops, not closures through stdlib generics (a dynamic isolation check each), into reserved arrays.
        record.scene.reserveCapacity(steadyCapacity(ops.count))   // `G52`
        // At paint height 0 the ops a crossing mask scope seen through added (`FS-Z`) are the scene's leaves before the mask and its merged leaf the final
        // stream's: the record keeps both as boundary 0 ops, the record a paint with no scope around it makes.
        let atZero = recorder.entryHeight == 0
        // A recorder that saw through a scope it could not count keeps master's record (`FS-Z`): the merged leaf as an op of the scene, the true count and ranges.
        let fallback = atZero && (recorder.fallback || InnerClip.anyUncountedScope(in: recorder.clips))
        if fallback { recorder.passedInnerScope = true }
        var sawScope = false
        for op in ops {
            if fallback {
                if op.boundary == 0 || op.boundary == RetainLog.finalOnlyTag {
                    record.scene.append(RetainLog.SceneOp(boundary: 0, leaves: op.leaves, depth: op.depth))
                }
            } else if op.boundary == recorder.entryHeight {
                record.scene.append(op)
            } else if atZero, op.boundary == RetainLog.seenOnlyTag {
                if op.leaves.count == 1, op.leaves[0].1 == nil, op.leaves[0].0.count > 1 {
                    // A text draw's glyphs, one leaf because a scope was open, are one op a glyph again (`FS-Z`).
                    for primitive in op.leaves[0].0 { record.scene.append(RetainLog.SceneOp(boundary: 0, leaves: [([primitive], nil)], depth: op.depth)) }
                } else {
                    record.scene.append(RetainLog.SceneOp(boundary: 0, leaves: op.leaves, depth: op.depth))
                }
                sawScope = true
            }
        }
        // The final stream is valid only when every outer scope is a plain effect: a pure map of the leaf
        // by parameters the key holds. A shadow, blur, composite, capture or barrier outside needs the
        // leaves handed to it.
        var allEffects = true
        for scope in paintScopes where scope.kind != .effect { allEffects = false; break }
        if allEffects, recorder.entryHeight == 0, !sawScope {
            // No scope around the occurrence: the ops of boundary 0 are the ops of the entry height, one array for both.
            record.finalScene = record.scene
            record.finalIsScene = true
        } else if allEffects {
            var final: [RetainLog.SceneOp] = []
            final.reserveCapacity(steadyCapacity(ops.count))   // `G52`
            for op in ops {
                if op.boundary == 0 {
                    final.append(op)
                } else if atZero, op.boundary == RetainLog.finalOnlyTag {
                    final.append(RetainLog.SceneOp(boundary: 0, leaves: op.leaves, depth: op.depth))
                }
            }
            record.finalScene = final
        }
        record.marks = Array(log.marks[from.marks..<to.marks])
        record.lives = Array(log.lives[from.lives..<to.lives])
        record.surfaces = Array(log.surfaces[from.surfaces..<to.surfaces])
        record.touches = Array(log.touches[from.touches..<to.touches])
        record.paintWork = after.work - before.work
        // A record at paint height 0 keeps its count and ranges on the virtual sequence (`FS-Z`): what a paint with no crossing scope around it counts.
        let virtual = atZero && !fallback
        let base = virtual ? recorder.virtualFrom : recorder.sequenceFrom
        record.emitted = (virtual ? log.virtualSequence(scene.nextEmissionSequence) : scene.nextEmissionSequence) - base
        let noted = animationStore.transitions.ranges
        if recorder.rangesFrom < noted.count {
            var ranges: [UnitRange] = []
            ranges.reserveCapacity(noted.count - recorder.rangesFrom)
            for index in recorder.rangesFrom..<noted.count {
                let range = virtual ? log.virtualRange(at: index) ?? noted[index] : noted[index]
                ranges.append(UnitRange(unit: range.unit, start: range.start - base, end: range.end - base))
            }
            record.ranges = ranges
        }
        let notedGroups = animationStore.matched.noted
        if recorder.matchedFrom < notedGroups.count {
            record.matched = notedGroups[recorder.matchedFrom...].map {
                (key: $0.key, range: ($0.range.lowerBound - recorder.sequenceFrom)..<($0.range.upperBound - recorder.sequenceFrom))
            }
        }
        record.innerScopes = recorder.passedInnerScope
        record.fallback = fallback
        record.readsClipForVisibility = recorder.readClipForVisibility
        if !recorder.clips.isEmpty, key.rects.count >= 2, !fallback {
            // Relative to the first top node: a moved record's clips move with it and the record keeps its clips as it moves.
            var relative = recorder.clips
            for index in relative.indices { relative[index] = relative[index].moved(byX: -key.rects[0], y: -key.rects[1]) }
            record.innerClips = relative
        }
        if log.recorders.isEmpty { releaseRetainLog(log) }
        let memos = stateTable.contentMemos
        if let old {
            // Verify mode: the record made now must equal the one a replay would have used.
            if let reason = recorder.taint {
                preconditionFailure("METALUI_VERIFY_RETAINED: a replayed subtree is ineligible now (\(reason))")
            }
            if phase.entry.recordFocus != phase.paintFocus {
                preconditionFailure("METALUI_VERIFY_RETAINED: replay differs from a fresh run at \(sbPath(phase.build.key.id).suffix(80)): focusedUnder \(String(describing: phase.entry.recordFocus)) vs \(String(describing: phase.paintFocus))")
            }
            if phase.entry.recordHover != hover.reads {
                preconditionFailure("METALUI_VERIFY_RETAINED: replay differs from a fresh run at \(sbPath(phase.build.key.id).suffix(80)): hoverReads \(String(describing: phase.entry.recordHover)) vs \(String(describing: hover.reads))")
            }
            if let difference = old.differences(from: record, ignoringFinalStream: phase.translatedPaint) {
                preconditionFailure("METALUI_VERIFY_RETAINED: replay differs from a fresh run at \(sbPath(phase.build.key.id).suffix(80)) (observed \(phase.entry.observedChange), serial \(phase.entry.serial)): \(difference)")
            }
            // The old record stays: it is equal, and it covers the build and prepaint this frame did not observe.
            return
        }
        if let reason = recorder.taint {
            RetainedTrace.emit("retained paint ineligible \(RetainedTrace.path(phase.build.key.id)) because \(reason)\(phaseFlags(phase))")
            phase.entry.record = nil
            memos.retained.noteIneligible(.paint, reason: reason)
            if let focus = phase.paintFocus {
                memos.noteFocusedIneligible(phase.build.key.id, focus: focus, reason: recorder.standingTaint ?? reason, standing: recorder.standingTaint != nil)
            }
            return
        }
        memos.retained.misses += 1
        // `RK-AR`: a record that read hover by `HitboxID` is not stored while the hovered element is under the occurrence (master's rule: an index does not say which hitbox).
        if retainedSubtreeHasPressOrSelection(under: phase.build.key.id) || (hover.reads?.byHitbox == true && hover.reads?.hovered != nil) {
            phase.entry.record = nil
        } else {
            phase.entry.record = record
            phase.entry.recordFocus = phase.paintFocus
            phase.entry.recordStoredAt = memos.buildSerial
            phase.entry.recordHover = hover.reads
            if phase.paintFocus != nil { memos.clearFocusBackoff(phase.build.key.id) }
            if memos.recordsAttempt { memos.attemptRecorded.append(phase.entry) }   // `GL-K`
            RetainedTestingHooks.beforeRecordClear?()
            phase.entry.flags.clearObservedChange(ifChangesEqual: phase.changesAtStart)   // `MO-F`
        }
    }
}

// MARK: - Verify mode

extension RetainedRecord {
    /// A copy whose leaves are `scene` and whose clips are `clips` (the flags of the position it moved to, `FS-Z`), for verify mode to compare a moved replay
    /// with a fresh run (`FS-D`): the final stream is left out, as for any translated replay.
    func moved(to scene: [RetainLog.SceneOp]) -> RetainedRecord { moved(to: scene, clips: innerClips) }

    func moved(to scene: [RetainLog.SceneOp], clips: [InnerClip]?) -> RetainedRecord {
        let copy = RetainedRecord(key: key)
        copy.contentSerial = contentSerial; copy.versions = versions
        copy.scene = scene; copy.finalScene = nil
        copy.marks = marks; copy.touches = touches; copy.lives = lives; copy.surfaces = surfaces
        copy.paintWork = paintWork; copy.coverageBuild = coverageBuild; copy.coveragePrepaint = coveragePrepaint; copy.prepaint = prepaint
        copy.innerScopes = innerScopes
        copy.fallback = fallback
        copy.readsClipForVisibility = readsClipForVisibility
        copy.innerClips = clips
        copy.ranges = ranges; copy.emitted = emitted; copy.matched = matched
        return copy
    }

    /// How `other` (a fresh run's record) differs from this one, or `nil` (`SB-W`): every scene
    /// operation (kind, layer, masks, texture identity, raster key), the marks and touches, and the
    /// element work the record stands for.
    func differences(from other: RetainedRecord, ignoringFinalStream: Bool = false) -> String? {
        // A fallback record beside a canonical one (record 545): the same paint made while a nested occurrence replayed and while it painted
        // keeps its stream, clips and counts in two forms. Only what both hold is compared: the final stream's primitives and what follows it.
        let mixed = fallback != other.fallback
        if !mixed, scene.count != other.scene.count { return "scene.count \(scene.count) vs \(other.scene.count)" }
        if !mixed, innerClips != other.innerClips {
            return "innerClips \(String(describing: innerClips)) vs \(String(describing: other.innerClips))"
        }
        func kindDescription(_ kind: CapturedPrimitive.Kind) -> String {
            switch kind {
            case .image(let i, let t): return "image \(i) \(ObjectIdentifier(t))"
            case .surface: return "surface"
            case .path(let p):
                return "path \(p.geometry.hashValue) \(p.mode) \(p.local) \(p.color) \(p.contentMask) \(p.maskCornerRadii)"
            case .shadow(let sh):
                return "shadow \(sh.leaf.map { kindDescription($0.kind) }) \(sh.color) \(sh.radius) \(sh.dx) \(sh.dy) \(sh.local) \(sh.contentMask) \(sh.entryDepth)"
            default: return "\(kind)"
            }
        }
        func describe(_ op: RetainLog.SceneOp) -> String {
            var s = "\(op.boundary)|\(op.depth)|"
            for (group, depths) in op.leaves {
                s += "[\(String(describing: depths))"
                for p in group {
                    s += "{\(p.layer)|\(p.innerMask)|\(p.outerMaskInner)|\(String(describing: p.transform?.record))|"
                    s += kindDescription(p.kind)
                    s += "}"
                }
                s += "]"
            }
            return s
        }
        for (a, b) in zip(scene, other.scene) where !mixed && describe(a) != describe(b) {
            return "scene op \(describe(a)) vs \(describe(b))"
        }
        if mixed, !ignoringFinalStream, let x = finalScene, let y = other.finalScene {
            // One line a primitive: the two forms group the same primitives into different ops.
            func primitives(_ ops: [RetainLog.SceneOp]) -> [String] {
                ops.flatMap { op in
                    op.leaves.flatMap { group, depths in
                        group.enumerated().map { index, p in
                            "\(depths?[index] ?? op.depth)|\(p.layer)|\(p.innerMask)|\(p.outerMaskInner)|\(String(describing: p.transform?.record))|"
                                + kindDescription(p.kind)
                        }
                    }
                }
            }
            let a = primitives(x), b = primitives(y)
            if a.count != b.count { return "final primitives \(a.count) vs \(b.count)" }
            for (p, q) in zip(a, b) where p != q { return "final primitive \(p) vs \(q)" }
        }
        if !mixed, !ignoringFinalStream, (finalScene == nil) != (other.finalScene == nil) { return "finalScene presence" }
        if !mixed, !ignoringFinalStream, let x = finalScene, let y = other.finalScene {
            if x.count != y.count { return "finalScene.count \(x.count) vs \(y.count)" }
            for (a, b) in zip(x, y) where describe(a) != describe(b) { return "final op \(describe(a)) vs \(describe(b))" }
        }
        if marks != other.marks { return "marks" }
        if !surfaces.elementsEqual(other.surfaces, by: {
            $0.element == $1.element && $0.occurrence == $1.occurrence && $0.trigger === $1.trigger
                && $0.request?.target == $1.request?.target && $0.request?.policy == $1.request?.policy
                && $0.request?.value == $1.request?.value && $0.request?.scaleFactor == $1.request?.scaleFactor
        }) { return "surfaces \(surfaces.count) vs \(other.surfaces.count)" }
        if !mixed, emitted != other.emitted { return "emitted \(emitted) vs \(other.emitted)" }
        if !mixed, ranges != other.ranges { return "unit ranges \(ranges.count) vs \(other.ranges.count)" }
        if !matched.elementsEqual(other.matched, by: { $0.key == $1.key && $0.range == $1.range }) { return "matched groups \(matched.count) vs \(other.matched.count)" }
        // A first sighting touches and stores (two touches), a later frame only touches: the same entry kept
        // alive, so the comparison is of the ids, not of the touch count.
        func ids(_ touches: [RetainLog.Touch]) -> Set<GlobalElementID> {
            var out = Set<GlobalElementID>()
            for touch in touches {
                switch touch {
                case .touch(let id): out.insert(id)
                case .set(let id, _): out.insert(id)
                }
            }
            return out
        }
        if ids(touches) != ids(other.touches) { return "touched entries" }
        if paintWork != other.paintWork { return "paintWork \(paintWork) vs \(other.paintWork)" }
        // `RW-O`: every entry the fresh run read must be one this record names (and keeps live), or a change to it would
        // leave a hit replaying the old pixels.
        let known = Set(versions.map(\.0)), alive = Set(lives)
        for (id, _) in other.versions where !known.contains(id) && !StateTable.ownsItsChannel(id) { return "unrecordedRead \(sbPath(id).suffix(80))" }
        for id in other.lives where !alive.contains(id) && !known.contains(id) && !StateTable.ownsItsChannel(id) { return "unrecordedLive \(sbPath(id).suffix(80))" }
        return nil
    }
}

/// Debug path of an identity (the `METALUI_TRACE_RETAINED` prints).
func sbPath(_ id: GlobalElementID) -> String {
    var parts: [String] = []
    var current: GlobalElementID? = id
    while let c = current { parts.append("\(c.component)"); current = c.parent }
    return parts.reversed().joined(separator: "/")
}
