import Foundation
import Observation

// C14 lane 2 (`IV-B`…`IV-D`, `IV-L`): the window's content memos.

/// A liveness token for one memo session — `RedrawSentinel`'s trick, one per
/// memoized component: read inside the session, and written (the entry's serial
/// bumped first) before the next evaluation, so the previous session fires and is
/// removed instead of accumulating.
@Observable
final class ContentMemoToken {
    var tick: Int = 0
}

/// The decision flags of one occurrence (`MO-A`): written by whichever thread an observation `onChange` fires on,
/// under a lock, so the next main-actor skip, replay or graft decision sees a change made on the main actor
/// whatever thread runs it (off Darwin Swift Testing's main actor is a pool thread, record 123). References nothing,
/// so a handle may hold it strongly (`MO-B`, `IV-R`).
final class MemoFlags: @unchecked Sendable {
    private let lock = NSLock()
    private var _stale = false
    private var _observedChange = false
    /// The observation sessions a descendant's re-arm fired (`RK-AX`), a bit each (``RetainedSession/bit``): each is dead until it runs again.
    private var _consumed: UInt8 = 0
    private var _serial = 0
    private var _changes = 0
    /// The writer behind the last fire, recorded only while `RetainedTrace.active` (`DM-E`); never read by a decision.
    private var _lastFireCause: String?

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var stale: Bool {
        get { locked { _stale } }
        set { locked { _stale = newValue } }
    }
    var observedChange: Bool {
        get { locked { _observedChange || _consumed != 0 } }
        set { locked { _observedChange = newValue } }
    }
    var serial: Int {
        get { locked { _serial } }
        set { locked { _serial = newValue } }
    }
    var lastFireCause: String? {
        get { locked { _lastFireCause } }
        set { locked { _lastFireCause = newValue } }
    }
    /// Monotonic count of retained-session fires (`MO-F`).
    var changes: Int { locked { _changes } }

    /// Advances the serial and clears `stale` in one step (`MO-D`): retires the previous session.
    func advance() -> Int {
        locked { _serial &+= 1; _stale = false; return _serial }
    }
    /// A memo session of serial `s` fired: sets `stale` unless the entry moved on. Returns whether it did.
    func fireMemo(serial s: Int) -> Bool {
        locked { if _serial == s { _stale = true; return true }; return false }
    }
    /// A session of this occurrence fired because another session's token was written (`RK-AX`): nothing watches what it read, so
    /// ``observedChange`` answers true, past any clear, until that session runs again.
    func consume(_ session: UInt8) { locked { _consumed |= session } }
    /// The session is about to be armed again.
    func rearm(_ session: UInt8) { locked { _consumed &= ~session } }
    /// A retained session fired.
    func fireRetained() { locked { _observedChange = true; _changes &+= 1 } }
    /// Clears `observedChange` only if no fire landed since `changes` was read (`MO-F`).
    func clearObservedChange(ifChangesEqual c: Int) { locked { if _changes == c { _observedChange = false; _lastFireCause = nil } } }
}

/// The `onChange` side of one memo session, `Sendable` so the observation
/// machinery can call it on any thread. Holds the entry and the store **weakly**
/// (`IV-S`): the closure lives in the observed model's registrar and the entry's
/// pristine content holds the model, so a strong hold is a cycle nothing breaks.
private final class ContentMemoHandle: @unchecked Sendable {
    weak var entry: ContentMemoStore.Entry?
    weak var store: ContentMemoStore?
    let flags: MemoFlags
    let serial: Int

    init(entry: ContentMemoStore.Entry, store: ContentMemoStore, serial: Int) {
        self.entry = entry
        self.store = store
        self.flags = entry.flags
        self.serial = serial
    }

    /// Both branches of `Window.markDirtyFromObservation` (`IV-C` item 2): a
    /// main-thread change is handled synchronously — load-bearing for the token
    /// write that retires the previous session — an off-thread one costs a hop.
    func fire() {
        // The flag first, on any thread, under the lock (`MO-A`): a serial the entry has moved past is a
        // flush (the token write before a re-evaluation, or an entry that left the tree): nothing changed.
        let changed = flags.fireMemo(serial: serial)
        if changed, RetainedTrace.active { flags.lastFireCause = "getter: " + RetainedTrace.writerCause() }
        // The bookkeeping keeps the old branch (`MO-C`): it decides nothing.
        if Thread.isMainThread {
            MainActor.assumeIsolated { self.bookkeep(changed) }
        } else {
            Task { @MainActor in self.bookkeep(changed) }
        }
    }

    @MainActor private func bookkeep(_ changed: Bool) {
        guard let store else { return }
        store.armed -= 1
        if changed { store.markDirty?() }
    }
}

/// The window's `Component.equatable()` memos (`IV-B`), hosted on `StateTable`
/// and swept with it. One entry per memoized component occurrence, keyed by its
/// identity and its type. On an equal value, with the component's own `@State`
/// versions unchanged and no observed read changed, ``materialize`` hands back
/// the pristine content of the last evaluation instead of running the getter.
@MainActor
package final class ContentMemoStore {
    struct Key: Hashable {
        let id: GlobalElementID
        let type: ObjectIdentifier
    }

    final class Entry {
        var previous: Any
        var pristine: Any
        var versions: [UInt64]
        /// The readings of the declared `@Environment` properties the last evaluation was made under (`EE-A`).
        var readings: [EnvironmentReading]
        let token = ContentMemoToken()
        /// The decision flags (`MO-A`): the old names, over one locked box.
        let flags = MemoFlags()
        var serial: Int {
            get { flags.serial }
            set { flags.serial = newValue }
        }
        var stale: Bool {
            get { flags.stale }
            set { flags.stale = newValue }
        }
        var touched = true
        // Retained subtrees (`SB-`): the occurrence's record (its paint, `SB-AA`), the observation
        // windows over its build recursion, prepaint and paint, and whether any observed property
        // changed since the record was made.
        var record: RetainedRecord?
        /// The focused element under the occurrence when `record` was painted, `nil` when none was (`RK-AQ`): the record replays only while the focus
        /// under the occurrence is this one. Here, not on the record, whose instance size a test pins.
        var recordFocus: GlobalElementID?
        /// `buildSerial` of the build whose paint stored `record` (`RK-AS`): a record stored this frame is new, one stored earlier was hit. Here, not on the record, whose instance size a test pins.
        var recordStoredAt = -1
        /// What the paint of `record` read of hover (`RK-AR`, `RetainedHover.swift`): `nil` when it read none. Here, not on the record, whose instance size a test pins.
        var recordHover: HoverReads?
        var observedChange: Bool {
            get { flags.observedChange }
            set { flags.observedChange = newValue }
        }
        /// Builds (by `ContentMemoStore.buildSerial`) before which this occurrence's prepaint is not replayed, and
        /// the exponent of the next quarantine: a redo this occurrence caused doubles it (`RK-D` item 3).
        var quarantineUntil = 0
        var redoExponent = 0
        /// The identity this entry was made for (`SB-AF`): what a fired session's ancestors are found from.
        var id: GlobalElementID?
        /// What the last build of this occurrence left for a graft (`RK-B`, `RK-F`), or `nil` (ineligible, by name in
        /// `retainedGraftIneligible`).
        var graft: GraftRecord?
        /// Whether this occurrence's build and prepaint must open an observation window this frame
        /// (`SB-V`): when it has no record, or its record covers only its paint. A valid, completely
        /// covered record keeps the sessions of the frame it was made in armed, so a steady hit opens none.
        ///
        /// **A certain miss observes too** (`DM-C`, `DM-J`): a changed occurrence (its getter ran, so the serial moved past the record's, or a
        /// read fired) misses at paint whatever its windows saw, and the record that miss makes must cover them or the next, unchanged frame
        /// misses on `coverage` (the double miss). The value decision and the serial bump are made by `materialize` before this is read
        /// at build, and `observedChange`/`serial` do not move between build and prepaint, so both windows read the same answer.
        @MainActor var needsObservation: Bool {
            guard let record else { return true }
            return !record.coverageComplete || record.contentSerial != serial || observedChange
        }
        let buildSession = RetainedSession("build", bit: 1)
        /// A content `List`'s flatten cache (`OG-O`), on the entry `flattenEntry(for:)` made for the list; nothing else reads it.
        var outlineCache: OutlineFlattenCache?
        let prepaintSession = RetainedSession("prepaint", bit: 2)
        let paintSession = RetainedSession("paint", bit: 4)
        init(previous: Any, pristine: Any, versions: [UInt64], readings: [EnvironmentReading]) {
            self.previous = previous
            self.pristine = pristine
            self.versions = versions
            self.readings = readings
        }
    }

    private var entries: [Key: Entry] = [:]

    /// Every memo entry, for a test that breaks a standing record on purpose (`XF-H`); internal, read by nothing else.
    var allEntries: [Entry] { Array(entries.values) }

    /// The build journal of this window (`RK-F`): every funnel a graft window must replay appends to it while a
    /// window is open.
    let journal = BuildJournal()

    /// Keeps the memo entry at `key` for this build without evaluating anything (a graft standing for a nested
    /// occurrence's build). Journalled so an enclosing window sees it.
    func touch(_ key: Key) {
        journal.record(.memoTouch(key))
        entries[key]?.touched = true
    }

    /// Test switch: off, every memoized component takes the miss path without
    /// retaining anything (the lane-0 baseline).
    package var isEnabled = true

    /// Test switch (`SB-B`): off, an `.equatable()` occurrence's paint runs every frame and
    /// no record is made; the memo-off arm of the retained-subtree tests'
    /// differentials. Independent of ``isEnabled`` (the getter memo).
    package var retainsSubtrees = true

    /// Test switch (`RK-E`): off, an occurrence's prepaint runs every frame and records nothing for
    /// replay; paint replay is `SB-B`'s, unchanged. The `fb9a7e42` arm of the prepaint differentials.
    package var replaysPrepaint = ProcessInfo.processInfo.environment["METALUI_RETAINED_PREPAINT"] != "0"

    /// Prepaint ledgers moved to a new position since the window was made (`FS-F`): a work count, cumulative, read by the
    /// rebase pin (a frame at a position the ledger was made over at moves nothing).
    package var ledgerMoves = 0

    /// Test switch (`FS-D`): off, an occurrence whose layout origin or scroll offset moved misses as it did before C14-d
    /// (`RK-G`'s render-effect translation stays). `METALUI_RETAINED_TRANSLATION=0` reads it when each window is made.
    package var translatesLayout = ProcessInfo.processInfo.environment["METALUI_RETAINED_TRANSLATION"] != "0"

    /// Test switch (`FS-Y`): off, an occurrence whose entry clip changed misses as it did before (the key relation does not carry a changed clip), so a
    /// fixture that needs the redo it caused can still make it.
    package var relatesChangedClip = true

    /// Test switch (`RK-B`): off, no occurrence skips its build recursion (the `fb9a7e42` arm after lane 1: prepaint replay
    /// stays, the graft goes). `METALUI_RETAINED_GRAFT=0` reads it when each window is made.
    package var graftsBuild = ProcessInfo.processInfo.environment["METALUI_RETAINED_GRAFT"] != "0"

    /// Whether an occurrence may skip its build recursion in the build in progress (`RK-B`, `RK-M`): grafting is on,
    /// prepaint replay is in force (a graft's prepaint and paint are replays) and the build is not a redo.
    var graftAllowed: Bool { graftsBuild && retainsSubtrees && prepaintReplayAllowed }

    /// Whether builds record what a graft needs: on whenever grafting is switched on, so a redo or a backed-off
    /// build still leaves records for the next one.
    var recordsGrafts: Bool { graftsBuild && replaysPrepaint && retainsSubtrees && windowRedoes }

    /// Builds completed (`endFrame`), the window-wide backoff's clock (`RK-D` item 3), the first build at which
    /// prepaint replay may run again, and whether the build in progress is a redo.
    var buildSerial = 0
    var prepaintSuspendedUntil = 0
    var redoInProgress = false
    /// The occurrences a scoped redo rebuilds (`RK-AM`): the ids whose replayed prepaint or graft met a paint-time ambient that differed. Non-empty only
    /// while attempt 2 builds; an occurrence at, under or above one neither grafts nor replays a prepaint, every other occurrence does as in attempt 1.
    var redoScopes: [GlobalElementID] = []
    /// A failed occurrence and its descendants stay out of graft and prepaint replay for a while after a scoped redo (`RK-AN`): the entry's own quarantine
    /// does not reach the occurrences below it, which graft in the next frame and fail the same way one nesting level down (record 416).
    struct QuarantinedScope {
        let id: GlobalElementID
        var until: Int
    }
    var quarantinedScopes: [QuarantinedScope] = []
    /// Test hook (`Window.testingRedoFault`): the entry attempt 2 asks to redo, as an attempt 2 that met another ambient would, inside the frame's own abandon decision.
    var testingEscalationEntry: Entry?
    /// Test hook (`Window.testingConsumesFiredSessions`): off, a descendant's re-arm consumes no session (`RK-AX`), the code of master.
    var consumesFiredSessions = true
    /// The most scopes kept; the soonest to expire goes first.
    static let quarantinedScopeLimit = 64

    /// An occurrence whose paint record could not be stored while the focused element was under it (`RK-AQ`): a focused `CodeView`'s caret blink
    /// taints every paint record, so every enclosing occurrence would make a ledger and a record each frame and store neither. It is left to run as it
    /// did before the focus was a key (prepaint unrecorded, paint plain) until `retryAt`, then tried again; each failure doubles the wait, 8 builds to 256.
    /// **Standing or transient** (`RK-AS`): a backoff made for a taint that ends without input (a glide or a fade, a state write: the recorder had no `standingTaint`)
    /// is lifted by the first frame that raised no transient taint (`transientTaintThisFrame`, `endFrame`); one made for a standing taint is never lifted by a quiet frame.
    struct FocusBackoff {
        let occurrence: GlobalElementID
        let reason: String
        var retryAt: Int
        var exponent: UInt8
        /// Made for a standing taint (`RK-AS`): not lifted by a quiet frame.
        var standing: Bool
    }
    /// Whether a transient taint (`requestAnotherFrame`, `activeAnimation`, a state write) was raised in the frame being built (`RK-AS`): one Bool, reset by `endFrame`.
    var transientTaintThisFrame = false
    /// How many paints held plain by a backoff are open (`RK-AS`): a state write under one counts as a transient taint though no recorder is open.
    var heldPaintDepth = 0
    var focusBackoffs: [FocusBackoff] = []
    /// The focused element the table was made under: it is cleared whenever the focus differs.
    var focusBackoffOwner: GlobalElementID?
    /// A focus path is one path, so the table is small; the precedent is `quarantinedScopeLimit`.
    static let focusBackoffLimit = 32

    /// The backoff holding `id` while `focus` is the focused element under it, or `nil` (`RK-AQ`).
    func focusBackoff(for id: GlobalElementID, focus: GlobalElementID) -> FocusBackoff? {
        if focusBackoffOwner != focus { focusBackoffs.removeAll(); focusBackoffOwner = focus; return nil }
        guard let entry = focusBackoffs.first(where: { $0.occurrence == id }), buildSerial < entry.retryAt else { return nil }
        return entry
    }

    /// `id` could not store the paint record it made under `focus`: wait 8 builds, then 16, doubling to 256 (`RK-AQ`).
    func noteFocusedIneligible(_ id: GlobalElementID, focus: GlobalElementID, reason: String, standing: Bool) {
        if focusBackoffOwner != focus { focusBackoffs.removeAll(); focusBackoffOwner = focus }
        var exponent: UInt8 = 0
        if let index = focusBackoffs.firstIndex(where: { $0.occurrence == id }) {
            exponent = min(focusBackoffs[index].exponent + 1, 5)
            focusBackoffs.remove(at: index)
        } else if focusBackoffs.count >= Self.focusBackoffLimit {
            focusBackoffs.removeFirst()
        }
        focusBackoffs.append(FocusBackoff(occurrence: id, reason: reason,
                                          retryAt: buildSerial + 1 + (8 << Int(exponent)), exponent: exponent, standing: standing))
    }

    /// `id` stored a record made under a focus: its backoff is forgotten.
    func clearFocusBackoff(_ id: GlobalElementID) {
        guard !focusBackoffs.isEmpty else { return }
        focusBackoffs.removeAll { $0.occurrence == id }
    }

    /// Whether `id` is at, under or above a scope of the redo in progress.
    @inline(never)   // called from the recursive build and prepaint: its locals stay out of their frames
    func isInRedoScope(_ id: GlobalElementID) -> Bool {
        redoScopes.contains { id.isOrDescends(from: $0) || $0.isOrDescends(from: id) }
    }

    /// Whether `id` is at or under a quarantined scope that has not expired.
    @inline(never)
    func isInQuarantinedScope(_ id: GlobalElementID) -> Bool {
        quarantinedScopes.contains { $0.until > buildSerial && id.isOrDescends(from: $0.id) }
    }
    /// The entries a paint record was made for while an attempt was open (`GL-K`): a rollback clears them, because the record holds the atlas
    /// slots of glyphs the attempt packed and the rollback forgets. Appended only while `recordsAttempt`; a new record is the rare case.
    var recordsAttempt = false
    var attemptRecorded: [Entry] = []
    /// Whether a window drives this store's frames and so builds an abandoned frame again (`RK-D`): a bare
    /// `Frame.render` has no one to redo it, so it never replays a prepaint.
    var windowRedoes = false
    /// Whether a redo suspends prepaint replay window-wide for the next builds (`RK-D` item 3). Always true in the product; a package test switch
    /// (`Window.testingRedoBackoff`) turns it off to read what the backoff hides (record 419).
    var redoBackoff = true
    /// How many entries held a prepaint ledger at the last `endFrame`: with none, a build cannot replay a prepaint
    /// and so cannot be redone, and the window takes no checkpoint (`RK-M`).
    private(set) var ledgerEntries = 0

    /// The retained-subtree counters of the build in progress, snapshotted by `endFrame()`.
    var retained = RetainedCounters()
    package private(set) var lastRetained = RetainedCounters()

    // Counters of the build in progress, snapshotted by `endFrame()`.
    private(set) var evaluations = 0
    /// Content getters the abandoned attempt of a redone frame evaluated (`CF-C`): the redo skips them (the entry holds
    /// the result), so the frame's only evaluation of them is added back at its `endFrame`, then cleared.
    var carriedEvaluations = 0

    /// Content evaluations so far this build: a retained subtree reads it around its build recursion
    /// to learn that a descendant's content ran, which its own observation did not subscribe to when
    /// that descendant was skipped in the frame the record was made (`SB-AC`).
    var evaluationsSoFar: Int { evaluations }
    private var skips = 0
    private var refusals = 0
    package private(set) var lastEvaluations = 0
    package private(set) var lastSkips = 0
    package private(set) var lastRefusals = 0

    /// Sessions armed and not yet fired: never above ``entryCount`` (test 2.7).
    package fileprivate(set) var armed = 0
    package var armedSessions: Int { armed }
    package var entryCount: Int { entries.count }

    /// Dirties the window through `Window.markDirtyFromObservation`.
    var markDirty: (@MainActor () -> Void)?

    func noteRefusal() { refusals += 1 }

    /// The memo entry of an occurrence, or `nil` (retained subtrees, `SB-`).
    /// Every paint record the store holds (test support: the clips a record stores, `FS-V`).
    var records: [RetainedRecord] { entries.values.compactMap(\.record) }

    /// What the paint of every record read of hover, by occurrence, for the tests of `RK-AR`; an occurrence that read none is not listed.
    var recordHovers: [(id: GlobalElementID, reads: HoverReads)] {
        entries.values.compactMap { entry in
            guard entry.record != nil, let id = entry.id, let reads = entry.recordHover else { return nil }
            return (id, reads)
        }
    }

    /// The ops that reach the scene while a replay captures the final stream of a record that crosses (`FS-Z`): set and cleared inside `replayPaint`. Here and not on
    /// `Frame`, so a frame, made every draw, holds no word for it.
    var finalTap: [RetainLog.SceneOp]?

    /// The recorder log's op and virtual-range arrays between frames, emptied, capacity kept and bounded (`FS-Z`).
    var logSceneScratch: [RetainLog.SceneOp] = []
    var logRangesScratch: [UnitRange] = []

    /// Forgets every paint record, so the next frame makes them again where the occurrences stand (test support, `FS-Z`).
    func dropRecords() { for entry in entries.values { entry.record = nil } }

    func entry(for key: Key) -> Entry? {
        if !firedIDs.isEmpty { flagAncestorsOfFires() }
        return entries[key]
    }

    /// Identities of the occurrences whose retained session fired since the last build looked at an entry (`SB-AF`),
    /// appended on the main actor by the fire's bookkeeping and read by ``flagAncestorsOfFires``.
    var firedIDs: [GlobalElementID] = []

    /// A retained session fired for `entry`: remember it for the next build (`SB-AF`).
    func noteRetainedFire(_ entry: Entry) {
        if let id = entry.id { firedIDs.append(id) }
    }

    /// Marks every occurrence enclosing a fired one as changed (`SB-AF`). A session sees only the reads made while it
    /// is open: an ancestor that re-armed in a frame where this descendant replayed its prepaint or paint holds
    /// none of the descendant's reads, so a write to one fires the descendant's session alone, and the ancestor
    /// (its record complete, its flag clear) would replay over the descendant for ever. The flag makes the
    /// ancestor run its windows again, which reaches the descendant, whose own flag then re-runs it. Costs nothing
    /// in a frame no session fired for: one emptiness check per entry lookup.
    private func flagAncestorsOfFires() {
        var enclosing = Set<GlobalElementID>()
        for fired in firedIDs {
            var up = fired.parent
            while let id = up, enclosing.insert(id).inserted { up = id.parent }
        }
        firedIDs.removeAll(keepingCapacity: true)
        guard !enclosing.isEmpty else { return }
        for (key, entry) in entries where enclosing.contains(key.id) { entry.flags.fireRetained() }
    }

    /// Test switch (`OG-O`): off, a content `List` flattens its tree on every frame, as it did before lane 8.
    package var cachesOutlineContent = true

    /// The entry a content `List` keeps its flatten cache and its observation session on (`OG-O`): made on first use, kept
    /// for this build like a memoized component's (journalled, so a grafting ancestor keeps it), swept with the list.
    func flattenEntry(for list: GlobalElementID) -> Entry {
        let key = Key(id: list, type: ObjectIdentifier(OutlineFlattenCache.self))
        journal.record(.memoTouch(key))
        if let entry = entries[key] {
            entry.touched = true
            return entry
        }
        let entry = Entry(previous: (), pristine: (), versions: [], readings: [])
        entry.id = list
        entries[key] = entry
        return entry
    }

    /// The content of `component` for this build: the pristine copy of the last
    /// evaluation when nothing it depends on changed, else the getter's result,
    /// evaluated inside this entry's own observation session.
    func materialize<C: Component & Equatable>(_ component: C, id: GlobalElementID,
                                               stateIDs: [GlobalElementID], table: StateTable,
                                               readings: [EnvironmentReading],
                                               getter: () -> C.Content) -> C.Content {
        guard isEnabled else {
            evaluations += 1
            return getter()
        }
        let key = Key(id: id, type: ObjectIdentifier(C.self))
        journal.record(.memoTouch(key))   // `RK-F`: a nested occurrence's entry must survive a grafting parent
        var versions: [UInt64] = []
        versions.reserveCapacity(stateIDs.count)
        for stateID in stateIDs { versions.append(table.entryVersion(stateID)) }

        if let entry = entries[key] {
            entry.touched = true
            if !entry.stale, entry.versions == versions, entry.readings == readings,
               let previous = entry.previous as? C, previous == component,
               let pristine = entry.pristine as? C.Content {
                skips += 1
                return pristine
            }
        }

        evaluations += 1
        let entry: Entry
        if let existing = entries[key] {
            entry = existing
        } else {
            entry = Entry(previous: component, pristine: (), versions: versions, readings: readings)
            entry.id = id
            entries[key] = entry
        }
        // Retire the previous session first (`IV-L` item 5): the serial moves on,
        // then the token write fires it, and its handler finds a stale serial.
        // The same step clears `stale` (`MO-D`): a write that lands during the getter survives it.
        let newSerial = entry.flags.advance()
        RetainedSession.retiringThread = Thread.current   // `RK-AQ`: the fires this tick raises are the build's own
        entry.token.tick &+= 1
        RetainedSession.retiringThread = nil
        let handle = ContentMemoHandle(entry: entry, store: self, serial: newSerial)
        armed += 1
        let content = withObservationTracking {
            _ = entry.token.tick
            return getter()
        } onChange: {
            handle.fire()
        }
        // The pristine copy is the getter's result, taken before `requestGroupLayout`
        // runs on the caller's copy (`IV-J`).
        entry.previous = component
        entry.pristine = content
        entry.versions = versions
        entry.readings = readings
        return content
    }

    /// The keys of the entries a component touched this build (`RK-N`): what the sweep at `endFrame` keeps.
    var keptKeys: Set<Key> { Set(entries.filter { $0.value.touched }.map(\.key)) }

    /// The shared fingerprint equal to `value` among the last few made (`G47`): the keys of one frame and of the next hold one box for
    /// one environment, so their comparison is a pointer test. **Bounded:** at most `fingerprintSlotLimit` boxes (most recent
    /// first), each the size of one fingerprint; an environment not among them gets a new box and pushes the oldest out. A fingerprint
    /// that equals nothing (an uncomparable reading) is never found, so it is always new.
    private var fingerprintSlots: [SharedFingerprint] = []
    static let fingerprintSlotLimit = 8
    package var fingerprintSlotCount: Int { fingerprintSlots.count }

    func canonicalFingerprint(_ value: EnvironmentFingerprint) -> SharedFingerprint {
        for index in fingerprintSlots.indices where fingerprintSlots[index].value == value {
            if index != 0 { fingerprintSlots.insert(fingerprintSlots.remove(at: index), at: 0) }
            return fingerprintSlots[0]
        }
        let made = SharedFingerprint(value)
        guard made.box.comparable else { return made }
        fingerprintSlots.insert(made, at: 0)
        if fingerprintSlots.count > Self.fingerprintSlotLimit { fingerprintSlots.removeLast() }
        return made
    }

    /// Calls `body` on every stored graft record and answers how many there were (`RK-N`'s exit tests).
    func mutateGraftRecords(_ body: (GraftRecord) -> Void) -> Int {
        var count = 0
        for entry in entries.values { if let graft = entry.graft { body(graft); count += 1 } }
        return count
    }

    /// Why occurrences could leave no graft record, or could not stand on the one they had, in the build in progress and in the last one, one name each (`RK-F`, `RK-AS`).
    /// At most two names an occurrence the build reaches; the arrays keep the capacity of one frame's peak.
    var graftRefusals: [String] = []
    /// The occurrences whose graft windows closed this frame and whose records `Frame.flushPendingGrafts` makes (`RK-AG`).
    var pendingGrafts: [PendingGraft] = [] {
        didSet {
            // The journal's `held` is the pending count: a window that closed holds its slice until its record is made or dropped.
            journal.held = pendingGrafts.count
            if pendingGrafts.isEmpty { journal.clearIfIdle() }
        }
    }
    package private(set) var lastGraftRefusals: [String] = []

    /// Hands every entry that holds a paint record to `body` (`RK-AR`'s test hook): its hover reads, which `body` may change.
    func mutateRecordHovers(_ body: (inout HoverReads?) -> Void) -> Int {
        var count = 0
        for entry in entries.values where entry.record != nil { body(&entry.recordHover); count += 1 }
        return count
    }

    /// Calls `body` on every stored prepaint ledger and answers how many there were (`RK-N`'s exit tests).
    func mutatePrepaintLedgers(_ body: (PrepaintLedger) -> Void) -> Int {
        var count = 0
        for entry in entries.values { if let ledger = entry.record?.prepaint { body(ledger); count += 1 } }
        return count
    }

    /// The build in progress's counters, and the means to make a later build report them (`RK-N`): verify mode
    /// builds a frame twice and the build it presents reports the work of the first (the replayed one), so the
    /// counts the suite pins are the counts of the build under test.
    struct BuildCounters {
        let retained: RetainedCounters
        let evaluations: Int, skips: Int, refusals: Int
    }

    var buildCounters: BuildCounters {
        BuildCounters(retained: retained, evaluations: evaluations, skips: skips, refusals: refusals)
    }

    func reportLast(_ counters: BuildCounters) {
        lastRetained = counters.retained
        lastEvaluations = counters.evaluations; lastSkips = counters.skips; lastRefusals = counters.refusals
    }

    /// Starts this build's counters over (`RK-D`): the abandoned attempt's work was thrown away.
    func resetBuildCounters() {
        retained = RetainedCounters()
        graftRefusals.removeAll(keepingCapacity: true)   // `RK-AS`: the names are made every frame under a steady scroll, so the two arrays keep their capacity
        pendingGrafts = []
        evaluations = 0; skips = 0; refusals = 0
    }

    /// The end of a build (`StateTable.sweep()`): snapshot the counters, and drop
    /// every entry no component touched, firing its session so it is spent.
    func endFrame() {
        if replaysPrepaint, retainsSubtrees, buildSerial < prepaintSuspendedUntil { retained.backoffFrames = 1 }
        // `RK-AS`: the first frame with no transient taint lifts the backoffs made for one (at most `focusBackoffLimit` entries, and only on a frame that lifts).
        if !transientTaintThisFrame, !focusBackoffs.isEmpty { focusBackoffs.removeAll { !$0.standing } }
        transientTaintThisFrame = false
        buildSerial &+= 1
        lastEvaluations = evaluations + carriedEvaluations; lastSkips = skips; lastRefusals = refusals
        carriedEvaluations = 0
        lastRetained = retained; retained = RetainedCounters()
        swap(&lastGraftRefusals, &graftRefusals); graftRefusals.removeAll(keepingCapacity: true)   // `RK-AS`: a ping-pong, no array made a frame
        evaluations = 0; skips = 0; refusals = 0
        guard !entries.isEmpty else { ledgerEntries = 0; return }
        var gone: [Key] = []
        var withLedger = 0
        for (key, entry) in entries {
            if entry.record?.prepaint != nil { withLedger += 1 }
            if entry.touched {
                entry.touched = false
            } else {
                gone.append(key)
            }
        }
        ledgerEntries = withLedger
        for key in gone {
            guard let entry = entries.removeValue(forKey: key) else { continue }
            entry.serial &+= 1
            entry.token.tick &+= 1
        }
    }
}
