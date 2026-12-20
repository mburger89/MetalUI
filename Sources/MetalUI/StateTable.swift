import MetalUICore

/// Cross-frame state, keyed by `GlobalElementID`, marked on access and swept
/// after each frame (spec §4.3).
///
/// ## Read this first: the table is keyed by SLOT, not by element
///
/// **Three separate implementers on the tombstones milestone independently
/// re-derived this fact from the source, and the design spec's own §5 was
/// written against the wrong version of it — so it is stated here rather than
/// left to be rediscovered a fourth time.** The key type is
/// `GlobalElementID`, which reads as "an element's id"; what is actually
/// stored under it is a **slot**, and every slot this framework mints is a
/// *child* of the owning element's id:
///
/// - `@State` slot *n* → `.child(of: elementID, at: n, name: "$state\(n)")`
///   (`State.swift`, `StateBinder.bind`)
/// - focus retention → `.child(of: elementID, at: 0, name: "$focus")`
///   (`Frame.focusRetentionSlot(for:)`)
/// - AX retention → `.child(of: elementID, at: 0, name: "$ax")`
///   (`Frame.axRetentionSlot(for:)`)
///
/// **The consequence that keeps catching people: an element with no `@State`
/// and no retention slot has NOTHING in this table at all.** So "look up the
/// element's own id and see whether it is still retained" — which is what
/// design spec §5 told `resolveFocus()` to do — is unanswerable for most of
/// the elements the rule is about, and cannot be fixed by trying harder at
/// the lookup. It is fixed by *writing a slot*, which is what `$focus` and
/// `$ax` are.
///
/// **The one exception, and it is the reason the two retention slots are
/// children rather than the id itself.** `ScrollView` really does key on the
/// element's own bare id — `pass.withState(id, initial: ScrollState())`, four
/// sites in `ScrollView.swift`, plus `Window.applyScroll`. A retention slot
/// written at `id` would land on that entry and, being a different type,
/// silently clobber it (see `write`'s own doc on mismatched types). A child
/// id can never equal its parent: `GlobalElementID.==` walks both parent
/// chains to `nil` and a child has one more component, so the walk cannot
/// terminate equal. That is structural, not a convention.
///
/// **All three slot names are reserved, none is guarded, and they are
/// recorded together on purpose.** A hand-written `.id("$state0")`,
/// `.id("$focus")` or `.id("$ax")` on the right child collides with the
/// corresponding slot, silently and with no diagnostic — design spec §8 risk
/// 1, which named only the first of the three. Guarding one alone would leave
/// one namespace defended and two open, which reads as though the other two
/// were safe.
///
/// **And as of this milestone the risk is no longer only an AUTHOR typing one
/// — a `List`'s DATA can supply it, which is a different threat model.** A
/// row's wrapping `Box` is `.child(of: listID, at: 0, name:
/// String(describing: datum.id))` and the `List`'s own AX retention slot is
/// `.child(of: listID, at: 0, name: "$ax")`, so a datum whose id describes to
/// `"$ax"` mints the identical `GlobalElementID`. `List`'s own doc already
/// records `String(describing:)` non-injectivity as a real unguarded gap; what
/// widens here is that the colliding string now comes from a caller's data
/// rather than from a literal in their source, where nobody is looking for it.
/// **No live clobber today** — nothing stores state under a bare row-`Box` id,
/// and the row's own `$focus`/`$state0` slots are children of it and so remain
/// distinct — which is why this is recorded rather than guarded, on the same
/// footing as the three names above.
///
/// What *is* pinned is that the three cannot collide with each
/// other: `theSevenRetentionSlotsAreMutuallyDistinct` (`AXNodeTests.swift`,
/// named `theThreeRetentionSlotsAreMutuallyDistinct` until the animation
/// milestone's Task 3 extended it to a fourth slot (`$anim`), Task 4's
/// own fix round extended it again to a sixth (`$anim-content`,
/// `$anim-viewport` — `ScrollView`'s own two extra reserved names), and
/// Task 4b to a seventh (`$anim-color`, `AnimatedColor.swift`)),
/// written because renaming `"$ax"` to `"$focus"` reddened **0 of 777 tests**
/// — measured at that suite size, before the pin itself was added, so the
/// number dates the claim rather than decorating it — while silently
/// dropping focus. (Dated on review: a bare "reddened nothing" reads as
/// timeless, which is ruling `TB-AA` applied to a line written by the task
/// that carried `TB-AA` into the practices doc. What the mutation costs, and
/// why it is invisible: the `AXNode` clobbers the `Bool` at the shared slot,
/// `resolveFocus`'s `peek(…, as: Bool.self)` returns `nil`, and focus is
/// dropped with nothing able to see it.)
///
/// **This dictionary plus mark-sweep IS the entire reconciliation story.** There
/// is no diffing anywhere in this framework and there is not meant to be: §4.1
/// rejects the retained-tree model outright, on the grounds that a reconciler —
/// identity, keys, state migration — is where the nastiest framework bugs live.
/// If a future change starts comparing trees, it is departing from §4.1, not
/// optimising it.
///
/// What lives here is state that must survive a rebuild and cannot be recomputed
/// from the element values: scroll offset, hover, animation progress, text
/// selection, an in-progress drag. What does *not* live here is anything `Frame`
/// owns — that is per-frame and dies with it. The two are deliberately different
/// objects so the distinction stays visible.
///
/// **Nor `MetalView` render targets**, which spec §4.3 and §7.7 put here: that
/// is refuted (MetalView, ruling `MV-E` item 6). A target is GPU state each
/// `WindowRenderer` owns in its `SurfaceTargetTable`, keyed by a window-minted
/// `SurfaceID`; the window's map from an element to that id is
/// `SurfaceRegistry`, beside `AnimationStore` — this table's sweep keeps an
/// unproduced entry for two generations (`TB-AH`), and a surface that is not
/// painted must hold no GPU memory.
///
/// ## Two consequences the sweep forces
///
/// Both are load-bearing elsewhere in the spec, so they are recorded here, at
/// the sweep, rather than in the section that will eventually depend on them.
///
/// **Accessibility identity rides this table (§9).** AX clients retain element
/// references *across* frames, so `GlobalElementID` is the only structure that
/// can back stable AX identity. A node an AX client still holds must therefore
/// survive the sweep as a **tombstone that reports itself invalid**, rather than
/// vanishing.
///
/// **Both halves of that mechanism are here now.** `sweep()` no longer removes
/// unmarked entries on the spot — every `Entry` retains its `value` past the
/// frame that stopped producing it, and `isLive` reports whether the element
/// that owns it was produced by the most recent frame. `isLive(_:)` is the
/// validity flag AX will read. What bounds the tombstone's lifetime is
/// **reaping**: once `storage.count` exceeds `sweepThreshold`, `sweep()` also
/// drops entries that are both unmarked and more than `staleAfterGenerations`
/// behind — see `staleAfterGenerations` and `sweepThreshold` for why those two
/// numbers are sized against the cold frame (ruling MP-I) rather than the
/// steady state a windowed `List` leaves behind.
///
/// **CLAUDE.md's divergences 12 and 17 are retired on the strength of this,
/// and they are retired as BOUNDED closures — the wording is part of the
/// claim** (ruling `TB-AH`, design spec §3 and §8 risk 2). A windowed `List`
/// row scrolled out and back within `staleAfterGenerations` (**2**)
/// generations keeps its `@State` (was 12) and keeps its focus (was 17); an
/// excursion of three generations keeps neither, and the reap that takes them
/// engages only once `storage.count` exceeds `sweepThreshold` (**256**), so
/// below that a tombstone is retained indefinitely. "Fixed" and "fixed for N
/// generations" are different claims and the second is the true one; anywhere
/// this closure is cited it is cited with the bound attached.
///
/// **Exit transitions are now POSSIBLE and UNBUILT, which is a different claim
/// from the "impossible until that mechanism exists" this doc used to carry**
/// (spec §4.3). The blocking mechanism — state that outlives the frame that
/// stopped producing its element — is here. What is missing is a *distinction*
/// nothing yet draws: "gone, keep animating out" against "gone, ordinary
/// tombstone". That is a future task's design decision, not a prerequisite
/// this type is waiting on. An element that stops being produced no longer
/// loses its state on that very frame; nothing here uses that survival for
/// anything yet.
///
/// **Every declared `@State` holds an entry from its first bind** (`FV-A`, ``mark(_:seeding:)``): the default's
/// first evaluation is stored then, so the table holds one entry per `@State` of a live element, not one per
/// *written* `@State`. The reset rules, the tombstone bound and the reap above treat a seeded entry as any other,
/// and `sweepThreshold` engages sooner by exactly that many entries.
@MainActor
final class StateTable {
    /// One entry's storage. `isLive` and `lastSeenGeneration` are what let an
    /// entry outlive the frame that produced it: `value` is never dropped by
    /// `sweep()`, only re-marked. See `StateTable`'s own doc for what that
    /// buys and what it still does not.
    private struct Entry {
        var value: Any
        var lastSeenGeneration: UInt64
        var isLive: Bool
        /// Unique per write (`StateTable.nextVersion`); 0 is "no entry". The
        /// content memo compares it (`IV-D`), so a removed and re-created entry
        /// never repeats a number.
        var version: UInt64 = 0
    }

    /// The last version handed out; every `withState` and `write` takes the next.
    private var versionCounter: UInt64 = 0

    /// The window's content memos (`IV-B`), hosted here because `Frame` already
    /// receives this table; swept with it, at the end of `sweep()`.
    let contentMemos = ContentMemoStore()

    /// The window's scroll-phase bookkeeping (`SP-R`), hosted here for the same reason: a field of `ScrollRequestQueue` or `Frame`, which
    /// every frame allocates, would grow every idle frame's bytes. Made by the first scroller that reports its phase, so a window with
    /// none holds nothing.
    var scrollPhases: ScrollPhaseRegistry?

    /// The window's touch-scroll bookkeeping (`UK-E`): the overscroll each scroller is drawn with and the touch scroll under way. Hosted
    /// here for `scrollPhases`'s reason; made by the first touch scroll, so a desktop window holds nothing.
    var overscroll: OverscrollRegistry?

    /// The window's text-input bookkeeping (`UT-A`, record 519): the client the platform's keyboard is attached to. Made only for a
    /// platform that hosts text input, so a desktop window holds nothing.
    var textInput: TextInputRuntime?

    /// The members of a joined selection (`UT-J`): made by `joinedTextSelection(_:source:)`, so a window with none holds nothing.
    var joinedText: JoinedTextRegistry?

    /// The version of the entry at `id`, 0 when absent: changes on every
    /// `write` and `withState`, never repeats (`IV-D` item 1).
    func entryVersion(_ id: GlobalElementID) -> UInt64 { storage[id]?.version ?? 0 }

    private var storage: [GlobalElementID: Entry] = [:]

    /// Every `mark` of the frame in order (`SB-K`): the bind journal. A retained subtree
    /// reads the range its build covers to learn which `@State` slots were bound under it,
    /// and the marks a replayed paint repeats go through ``mark(_:)`` too (`SB-`). Emptied by `sweep()`.
    var markJournal: [GlobalElementID] = []

    /// Every entry a retained window may have read this frame, in order (`RW-D`): the ids of `readState`, of a compared
    /// `withState` that found its value unchanged and of `peek`. Appended only while `contentMemos.retainsSubtrees`;
    /// the slots with a retention channel of their own (`$ax`, `$focus`, `$anim...`) are left out. A window (build, prepaint,
    /// paint) takes `readJournal.count` at its start and end and keeps the range's ids with their versions. Emptied by `sweep()`.
    var readJournal: [GlobalElementID] = []
    /// The journal of the last swept build (`RW-O`).
    private(set) var lastReadJournal: [GlobalElementID] = []
    /// The mark journal of the last swept build: a record's `versions` name these too, so verify mode counts them as named (`RW-O`).
    private(set) var lastMarkJournal: [GlobalElementID] = []

    /// The open recorders' log, set by `Frame` while any is open (`SB-D`).
    var retainLog: RetainLog?

    /// The open prepaint recorders' journal (`RK-E`): a `withState` or `write` made while one is open and not
    /// allowed (the accessibility node's own retention slot) makes the occurrence ineligible for prepaint replay.
    var prepaintLog: PrepaintLog?
    private var marked: Set<GlobalElementID> = []

    // MARK: The attempt's undo log (`RK-AI`)

    /// Whether an attempt is open: the build that may be abandoned and built again (`beginAttempt`). While it is, the first
    /// write, deletion or liveness flip of each id puts the entry as it stood into `attemptUndo`.
    private(set) var attemptArmed = false
    /// The entries as the attempt found them, by id: `nil` is an id the attempt created. Kept between frames for its capacity;
    /// a quiet frame writes nothing and logs nothing.
    private var attemptUndo: [GlobalElementID: Entry?] = [:]
    /// `marked`, `readJournal.count` and `markJournal.count` at `beginAttempt`: the table's other channels a rollback restores.
    private var attemptMarked: Set<GlobalElementID> = []
    private var attemptReadCount = 0
    private var attemptMarkCount = 0
    /// The in-place reference state registered this attempt (`AttemptRestorable`), in registration order.
    private var attemptRestorables: [AttemptRestorable] = []
    /// The log is dropped, not just emptied, when it held more than this many entries at the end of an attempt: a scroll through
    /// a large table writes thousands once, and the capacity is not kept for the quiet frames after it.
    static let attemptLogRetainedEntries = 1024
    /// The entries the open attempt has logged (a test observable and the cost pin's reading).
    var attemptLogCount: Int { attemptUndo.count }
    /// What the last attempt held when it closed (a test observable: the steady-frame cost pins read it).
    struct AttemptTally: Equatable {
        var closed = 0
        var loggedEntries = 0
        var registeredStores = 0
        var rolledBack = false
    }
    private(set) var lastAttempt = AttemptTally()
    /// The in-place reference stores registered with the open attempt.
    var attemptRestorableCount: Int { attemptRestorables.count }

    /// Logs the entry at `id` as it stands, the first time the open attempt touches it. One branch when no attempt is open.
    @inline(__always) private func logUndo(_ id: GlobalElementID) {
        guard attemptArmed else { return }
        if attemptUndo.index(forKey: id) == nil { attemptUndo[id] = .some(storage[id]) }
    }

    /// Advanced by `sweep()`, once per frame. An entry's `lastSeenGeneration`
    /// is compared against this to decide staleness.
    private(set) var generation: UInt64 = 0

    /// How many times one `State.Box` was bound to two different slots inside
    /// one generation — i.e. how many times one element VALUE was placed more
    /// than once in a tree. A test observable; nothing in production reads it.
    /// See `State.bind(to:id:slot:)` for why this is counted and not trapped.
    private(set) var aliasedStateBoxes = 0

    func noteAliasedStateBox() { aliasedStateBoxes += 1 }

    // MARK: Evaluated removal (plan task 8, ruling `ID-C`)

    /// Every conditional slot noted produced by the frame being built: an
    /// `OptionalGroup`'s own slot while it has content, an `EitherGroup`'s taken
    /// branch id. Swapped into `previouslyProducedSlots` by `sweep()`.
    private var producedSlots: Set<GlobalElementID> = []

    /// `producedSlots` as the last COMPLETED frame (`Frame.render`'s sweep) left
    /// it. `noteAbsent` resets a slot only when it is here — the transition from
    /// produced to evaluated-and-absent, never the steady absent state.
    private var previouslyProducedSlots: Set<GlobalElementID> = []

    /// How many subtree resets `noteAbsent` queued: once per produced → absent
    /// transition, never per absent frame — and, since plan task 10 (`DD-C`),
    /// once per evaluated loop whose extent shrank (`queueLoopResets`). A work
    /// counter (spec C2.9; lane 1's 1.15); nothing in production reads it. The table itself is walked once per sweep for all of
    /// them together (`lastResetScanWork`, `ID-R` item 8).
    private(set) var subtreeResetScans = 0

    /// Slots `noteAbsent` found on their produced → absent transition this frame:
    /// every entry strictly under one is deleted by `sweep()`'s one pass.
    private var absentSlots: Set<GlobalElementID> = []

    /// A conditional slot produced its content this frame.
    ///
    /// A slot this frame already noted absent (evaluated twice before a sweep,
    /// absent first) is reset NOW, before its content writes, so the content
    /// starts fresh exactly as the immediate reset left it before `ID-R` item 8
    /// moved the resets into `sweep()`.
    func noteProduced(_ slot: GlobalElementID) {
        contentMemos.journal.record(.produced(slot))   // `RK-F`
        producedSlots.insert(slot)
        if absentSlots.remove(slot) != nil {
            resetScanWork += storage.count
            removeEntries { Self.descends($0, from: slot) }
        }
    }

    /// A conditional slot was EVALUATED and produced nothing this frame — an
    /// `if` whose condition is false, the branch of an `if`/`else` not taken.
    ///
    /// **Resets only on the transition**: when the last completed frame produced
    /// `slot`, every entry whose id has `slot` as a proper ancestor is deleted
    /// (by this frame's `sweep()`, in its one pass over the table), so content that returns starts fresh (SwiftUI's lifetime rule, probe
    /// V5/V9; ruling `ID-C`). **One retention slot is exempt** — an entry whose
    /// own component is `.named("$ax")` — because its lifetime is the window's
    /// (the accessibility node's republish, `AB-U`), not the element's.
    /// `.named("$focus")` was exempt too until plan task 12 part 1's `IX-I`:
    /// focus now leaves with its identity (`resetFocusSlots`). **Only an evaluated
    /// conditional calls this**: a subtree nothing evaluates (a `List` row out of
    /// the window) keeps `TB-AH`'s retention, and `sweep()` never resets a
    /// conditional slot (it resets only a departed NAME, `noteNamed`).
    func noteAbsent(_ slot: GlobalElementID) {
        contentMemos.journal.record(.absent(slot))   // `RK-F`
        // `remove`, not `contains`: a second note in the same frame (a slot
        // evaluated twice before a sweep) finds nothing and scans nothing.
        guard previouslyProducedSlots.remove(slot) != nil else { return }
        subtreeResetScans += 1
        absentSlots.insert(slot)
    }

    /// An evaluated owner dropped the element at `scope` from its data (an outline's rebuild, `OG-D`): every entry
    /// strictly under `scope` is deleted by this frame's `sweep()`, so the element returning starts fresh. Unlike
    /// `noteAbsent` it needs no earlier produced slot, because the owner (the outline index) is what knows the
    /// element was there.
    func noteRemovedSubtree(_ scope: GlobalElementID) {
        subtreeResetScans += 1
        absentSlots.insert(scope)
    }

    // MARK: A name that returns (the closeout, ruling `ID-R`)

    /// One structural position a name can sit at: the parent's id and the
    /// cursor index the named element consumed there (the index a name
    /// replaces, `GlobalElementID.child(of:at:name:)`). A plain value, so
    /// keying on it allocates nothing once the tables are warm.
    struct NamedPosition: Hashable {
        let parent: GlobalElementID?
        let index: Int
    }

    /// Which name each position held in the frame being built, and in the last
    /// COMPLETED frame (swapped by `sweep()`, as `producedSlots` is).
    private var namedPositions: [NamedPosition: GlobalElementID] = [:]
    private var previousNamedPositions: [NamedPosition: GlobalElementID] = [:]

    /// Every named id the frame being built produced, anywhere.
    private var producedNames: Set<GlobalElementID> = []

    /// Names an evaluated position held last frame and replaced this frame —
    /// the candidates `sweep()` resets unless they were produced elsewhere.
    private var departedNames: [GlobalElementID] = []

    /// Parents whose named children are a WINDOW over their data, not the
    /// data (a `List`'s rows, `ListRows`): a row's name leaving a position
    /// because the window moved is not the row going away (`TB-AH`).
    private var windowedParents: Set<GlobalElementID> = []

    /// How many names `sweep()` reset (a test observable; nothing in production
    /// reads it).
    private(set) var departedNameResets = 0

    /// Table entries the resets (`noteAbsent`'s and the departed names') visited
    /// since the last sweep, and what the last COMPLETED sweep left there — a
    /// work counter in `LayoutTree.lastNativeLayoutWork`'s shape (`SA-M`); nothing
    /// in production reads it.
    private var resetScanWork = 0
    private(set) var lastResetScanWork = 0

    /// `id` was just minted at cursor `index` under its parent. A no-op unless
    /// its component is `.named` — an unnamed id IS its position, so it cannot
    /// be replaced by a different one there.
    ///
    /// **When the position held a DIFFERENT name in the last completed frame,
    /// that name departs**, and `sweep()` resets it (every entry at it or
    /// under it, except `$ax`) **unless the frame produced it
    /// somewhere else** — a name that moved to a sibling's position (a swap, a
    /// loop reorder) keeps its state. So `.id(n)` over a, b, a starts the
    /// returning a fresh, as SwiftUI's does (probe X9–X11; ruling `ID-R`).
    /// Only an EVALUATED position replaces a name: a position nothing
    /// evaluates (an `if` that went false — its own `noteAbsent` resets it; a
    /// loop that shrank — `noteLoop` resets its dropped names, `DD-C`; anything
    /// under an element no longer produced) departs nothing here, and a
    /// `List`'s rows are exempt (`noteWindowedParent`).
    func noteNamed(_ id: GlobalElementID, at index: Int) {
        guard case .named = id.component else { return }
        contentMemos.journal.record(.named(id, index))   // `RK-F`
        if let parent = id.parent, windowedParents.contains(parent) { return }
        producedNames.insert(id)
        let position = NamedPosition(parent: id.parent, index: index)
        if let previous = previousNamedPositions[position], previous != id {
            departedNames.append(previous)
        }
        namedPositions[position] = id
    }

    /// `parent`'s named children this frame are a window over its data (a
    /// `List`'s rows): `noteNamed` ignores them, so a row scrolled out keeps
    /// `TB-AH`'s bounded retention.
    func noteWindowedParent(_ parent: GlobalElementID) {
        contentMemos.journal.record(.windowedParent(parent))   // `RK-F`
        windowedParents.insert(parent)
    }

    // MARK: A loop that stops producing an element (plan task 10, ruling `DD-C`)

    /// Every loop slot the frame being built evaluated, with the inner-cursor
    /// extent it consumed; and the same for the last COMPLETED frame (swapped by
    /// `sweep()`, as `producedSlots` is).
    private var loopExtents: [GlobalElementID: Int] = [:]
    private var previousLoopExtents: [GlobalElementID: Int] = [:]

    /// A loop — a `for` loop's `ArrayGroup` or a `ForEach`, each in its untyped
    /// and typed copy — was EVALUATED at `slot` and consumed `extent` indices of
    /// its inner cursor.
    ///
    /// **`sweep()` resets what the loop stopped producing** (divergence 74
    /// retired; SwiftUI's `ForEach`, probe F2, F3, F8): the positional children
    /// at an index from this frame's extent up to last frame's (the tail an
    /// unnamed `for` loop dropped), and every named child the slot held last
    /// frame that this frame produced nowhere (a `ForEach` element dropped
    /// anywhere, a `for` iteration carrying `.id()` dropped at the tail). Both
    /// go through the one reset pass (`resetQueuedEntries`), `$ax` exempted
    /// as there. **Only the loop's DIRECT children are considered**:
    /// a `List` inside a surviving element keeps `TB-AH`'s retention for its
    /// rows. **Only an evaluated loop calls this**: a loop inside an element
    /// not produced notes nothing, and a loop with no extent recorded last
    /// frame compares nothing — which holds only because `sweep()` clears
    /// `loopExtents` after its swap (pinned by
    /// `aLoopInsideAWindowedListRowKeepsItsStateWhileTheRowIsOut`: a loop inside
    /// an out-of-window `List` row keeps `TB-AH`'s retention; mutation V11).
    func noteLoop(_ slot: GlobalElementID, extent: Int) {
        contentMemos.journal.record(.loop(slot, extent))   // `RK-F`
        loopExtents[slot] = extent
    }

    // MARK: - Departed state for `onDisappear` (lifecycle, ruling `LC-I`)

    /// Whether this sweep's resets keep what they delete — set by
    /// `Frame.render` before each sweep, true only when the last build held an
    /// `onDisappear` (`LifecycleStore.hasDisappearActions`), so a tree without
    /// one keeps nothing (`LC-M`). **No retention rule moves**: the same
    /// entries are deleted at the same sweep; the values are only copied out.
    /// `noteProduced`'s mid-frame reset keeps nothing.
    var retainsDepartedValues = false

    private var departedValues: [GlobalElementID: Any] = [:]
    private var departedRootsKept: Set<GlobalElementID> = []

    /// How many values the last `takeDepartedState()` handed over — test
    /// observability (`LC-K`): 0 for a tree without an `onDisappear`.
    private(set) var lastDepartedValueCount = 0

    /// What the last sweep's resets kept, emptied — `nil` when nothing was
    /// reset while keeping. `Frame.render` hands it to the lifecycle right
    /// after the sweep, which attaches it to that build's disappearances.
    func takeDepartedState() -> DepartedState? {
        lastDepartedValueCount = departedValues.count
        guard !departedValues.isEmpty || !departedRootsKept.isEmpty else { return nil }
        defer {
            departedValues.removeAll()
            departedRootsKept.removeAll()
        }
        return DepartedState(values: departedValues, roots: departedRootsKept)
    }

    /// The overlay a disappearance reads and writes through, `nil` outside one.
    private var departedOverlay: DepartedState?

    /// Runs `body` — one `onDisappear` — reading through `state` (`LC-I`
    /// item 2): `peek` answers an overlay value first, and a write to an id at
    /// or under one of its `roots` lands in the overlay only — never in
    /// storage, never firing `onWrite` — so the departed identity is not
    /// resurrected and content that returns starts fresh. With `state` `nil`
    /// (nothing was reset: a `List` row out of its window) reads and writes are
    /// the table's own.
    func withDepartedOverlay(_ state: DepartedState?, _ body: () -> Void) {
        let saved = departedOverlay
        departedOverlay = state
        defer { departedOverlay = saved }
        body()
    }

    // MARK: - `@FocusState` (plan task 12 part 1, ruling `IX-J`)

    /// Every `@FocusState` bound since the window last took them, by slot —
    /// filled by `FocusState.bind` (every phase re-binds; the dictionary keeps
    /// one entry per slot) and taken by `Window` after each frame, which
    /// reconciles them against the frame's focus between frames, never in a
    /// phase.
    private(set) var focusStates: [GlobalElementID: any FocusStateReconciling] = [:]

    func noteFocusState(_ state: any FocusStateReconciling, at slot: GlobalElementID) {
        contentMemos.journal.record(.focusState(state, slot))   // `RK-F`
        focusStates[slot] = state
    }

    /// The focus states bound since the last call, emptied.
    func takeFocusStates() -> [GlobalElementID: any FocusStateReconciling] {
        defer { focusStates.removeAll(keepingCapacity: true) }
        return focusStates
    }

    /// Queues the loop rule's resets for `sweep()`: the positional tail each
    /// shrunk loop dropped, then — in ONE pass over last frame's named positions
    /// for all the loops together — every named direct child produced nowhere.
    /// Counted in `subtreeResetScans` (one per shrunk loop) and
    /// `departedNameResets` (one per name not already departed by `ID-R`).
    private func queueLoopResets() {
        guard !loopExtents.isEmpty else { return }
        for (slot, extent) in loopExtents {
            guard let previous = previousLoopExtents[slot], previous > extent else { continue }
            subtreeResetScans += 1
            for index in extent..<previous {
                departedRoots.insert(GlobalElementID(component: .positional(index), parent: slot))
            }
        }
        for (position, name) in previousNamedPositions {
            guard let parent = position.parent, loopExtents[parent] != nil,
                  !producedNames.contains(name) else { continue }
            if departedRoots.insert(name).inserted { departedNameResets += 1 }
        }
    }

    /// The departed names `sweep()` resets this frame (filled from
    /// `departedNames` minus the names produced elsewhere).
    private var departedRoots: Set<GlobalElementID> = []

    /// Keys one reset pass collected, removed after the walk — never while
    /// iterating `storage.keys`, which would copy the whole table. Kept between
    /// sweeps so a warm pass allocates nothing.
    private var doomedKeys: [GlobalElementID] = []

    /// The one deletion both resets share, run ONCE per sweep for every reset
    /// the frame queued (`ID-R` item 8): an entry goes when its id is a departed
    /// name, or has a departed name or an absent slot as a PROPER ancestor —
    /// `noteAbsent`'s slot holds no entry of its own, while a renamed element's
    /// own id carries entries too (`ScrollView`'s offset, an element's
    /// `withState(id, …)`) — except the window-owned `$ax` slot. Cost: one
    /// visit per table entry plus its ancestor walk, however many names departed;
    /// the per-name scan it replaced cost (departures × table).
    private func resetQueuedEntries() {
        guard !departedRoots.isEmpty || !absentSlots.isEmpty else { return }
        resetScanWork += storage.count
        if retainsDepartedValues {
            departedRootsKept.formUnion(departedRoots)
            departedRootsKept.formUnion(absentSlots)
        }
        removeEntries(keepingDeparted: retainsDepartedValues) { id in
            if departedRoots.contains(id) { return true }
            var cursor = id.parent
            while let ancestor = cursor {
                if departedRoots.contains(ancestor) || absentSlots.contains(ancestor) { return true }
                cursor = ancestor.parent
            }
            return false
        }
        departedRoots.removeAll(keepingCapacity: true)
        absentSlots.removeAll(keepingCapacity: true)
    }

    /// Deletes every entry `doomed` selects, except `$ax`: collected in one walk
    /// of the keys, then removed. A deleted `$focus` slot is reported in
    /// `resetFocusSlots` (plan task 12 part 1, `IX-I`).
    private func removeEntries(keepingDeparted: Bool = false, where doomed: (GlobalElementID) -> Bool) {
        for id in storage.keys where !Self.isWindowRetained(id) && doomed(id) {
            doomedKeys.append(id)
        }
        for id in doomedKeys {
            logUndo(id)
            let removed = storage.removeValue(forKey: id)
            if keepingDeparted, let removed { departedValues[id] = removed.value }
            marked.remove(id)
            if id.component == Self.focusRetentionName { resetFocusSlots.insert(id) }
        }
        doomedKeys.removeAll(keepingCapacity: true)
    }

    /// The `$focus` retention slots the last `sweep()`'s resets deleted — a
    /// focused element whose identity an evaluated reset took away (`ID-C`'s
    /// absent slot, `ID-R`'s departed name, `DD-C`'s dropped loop element).
    /// `Frame.render` reads it right after the sweep and clears focus **in that
    /// same frame** (ruling `IX-I`), so no input event between frames reaches a
    /// dead id. Emptied at the start of each sweep, so a reset `noteProduced`
    /// runs mid-frame (content absent and produced again in one frame, which
    /// keeps its focus) is never reported. **The reap is not a reset**: an
    /// entry `sweep()` reaps past `sweepThreshold` is not reported, and focus on
    /// it still clears one frame later through `resolveFocus` (`TB-J`, 3.6).
    private(set) var resetFocusSlots: Set<GlobalElementID> = []

    /// Whether `slot` is a PROPER ancestor of `id`.
    private static func descends(_ id: GlobalElementID, from slot: GlobalElementID) -> Bool {
        var cursor = id.parent
        while let ancestor = cursor {
            if ancestor == slot { return true }
            cursor = ancestor.parent
        }
        return false
    }

    private static let focusRetentionName = PathComponent.named(ElementID("$focus"))
    private static let axRetentionName = PathComponent.named(ElementID("$ax"))

    /// `$ax`: the window-owned retention slot every reset keeps (`AB-U`;
    /// accessibility is plan task 12's part 2). **`$focus` is no longer exempt**
    /// (plan task 12 part 1, ruling `IX-I`; probe arms F1, F2): focus leaves
    /// with its identity and does not come back when the identity returns.
    /// Restoring `|| id.component == focusRetentionName` here is mutation
    /// `MRk′`, which reddens `focusDropsWhenItsElementIsRenamedAndDoesNotReturn`
    /// (3.1), `focusDropsWhenAnIfRemovesItsElement` (3.2),
    /// `aResetKeepsTheAccessibilitySlotButNotFocus` (3.3),
    /// `aFocusedTextFieldInsideAToggledIfLosesFocusAndStartsFresh` (3.4),
    /// `aForEachThatDropsItsFocusedElementDropsFocus` (3.5) and
    /// `aFocusStateReadsTheWindowsFocusAfterEveryMover` (3.8) — plan task 12
    /// part 1's verifier round re-ran it and found the sixth (record §62).
    private static func isWindowRetained(_ id: GlobalElementID) -> Bool {
        id.component == axRetentionName
    }

    /// An entry survives being unmarked for this many generations before
    /// `sweep()` will reap it — same shape and same value as
    /// `ShapingCache.staleAfterGenerations` (`Sources/MetalUIText/ShapingCache.swift:141`),
    /// kept rather than widened: that value's own story is a grace period for
    /// a caller that touches a key on a slightly different frame than the one
    /// right before it (a windowed `List` re-touching a row it dropped one
    /// frame and picked back up the next), and a `List` row is exactly that
    /// caller here too — divergence 12/17 in CLAUDE.md are the state and
    /// focus versions of the same re-touch pattern `ShapingCache` was tuned
    /// for. There is no measurement here that argues for a different number,
    /// so this copies the constant rather than inventing one.
    static let staleAfterGenerations: UInt64 = 2

    /// The entry-count `sweep()`'s reap triggers on — a trigger, not a
    /// ceiling, on `ShapingCache.sweepThreshold`'s exact footing
    /// (`Sources/MetalUIText/ShapingCache.swift:188`): once over this, reap
    /// removes only entries that are both unmarked *and* stale, so a working
    /// set that itself exceeds this number settles above it rather than
    /// being forced under it.
    ///
    /// **Not copied from `ShapingCache` — chosen against this table's own two
    /// numbers, per the brief.** The steady state a windowed `List` leaves
    /// behind is **20** entries — **19 (the ORIGINAL measurement, on a
    /// scrolling 500-row and a scrolling 100,000-row list alike — steady
    /// state flat regardless of list size; that harness is not preserved as
    /// a runnable test and was NOT re-run this round) plus 1 (this
    /// milestone's Task 7, DIRECTLY re-measured in its fix round — see
    /// below).** Read 20 as a derivation, not a fresh measurement of the sum:
    /// the base is inherited and unverified this round, the +1 is not. The
    /// cold frame — frame 0, before a `ScrollView`'s own `prepaint` has run
    /// once (ruling MP-I) — builds every row: **100,002** on a 100k-row list,
    /// the identical derivation (100,001 inherited + 1 re-measured). **Task 7
    /// made a `List` unconditionally emit its own `AXNode`** — a permanent,
    /// every-frame-re-marked `$ax` retention slot that never goes stale, so
    /// it adds one resident entry to any windowed `List`'s steady state and
    /// one to its cold-frame peak alike. **The +1 is what Task 7's fix round
    /// actually measured**, twice, on two different harnesses: reverting the
    /// `AXNode` emission in the large-jump 10k-row suite test
    /// (`MeasurePerformanceTests.swift`) drops every figure by exactly one
    /// (10002→10001, and each of 77/127/99→76/126/98), and a separate
    /// differential steady-scroll probe (throwaway, not committed) showed the
    /// identical flat +1 under different scroll parameters — independent of
    /// scroll parameters, but not a re-derivation of 19 or 100,001
    /// themselves. `ShapingCache`'s 256 sits close to *its* measured resident
    /// set (207, ~81% of 256) on purpose, because its cost model is "an
    /// eviction that turns out to still be live re-shapes every frame
    /// forever" — thrashing near the threshold is expensive there. Nothing
    /// here re-computes a value once reaped; a reaped `@State` slot that
    /// comes back is just a fresh `initial()`, which is cheap and correct
    /// (it is what a never-produced-before element gets too). So this table
    /// has no reason to sit close to its steady state the way the cache
    /// does, and every reason not to: 20 is two orders of magnitude below
    /// 100,002, so a threshold anywhere in, say, the low thousands still
    /// reaps the cold-frame spike down to near-nothing while leaving the
    /// steady state (20) nowhere close to firing the reap on any ordinary
    /// frame. **256** would work for that alone, but this table's growth is
    /// unbounded on the number of distinct elements a session ever produces
    /// — not on a fixed viewport-driven working set the way glyph runs are —
    /// so a threshold sized only to clear 20 leaves no margin for a second,
    /// smaller list or a handful of ordinary (non-list) stateful elements
    /// coexisting with it before the sweep starts firing every frame. 256
    /// itself is kept: it is comfortably above any plausible non-list steady
    /// state this framework's own demo produces, and the cold-frame test
    /// below requires only that reaping actually runs when the table is
    /// three orders of magnitude over it — it does not require sitting close
    /// to it the way `ShapingCache` does.
    static let sweepThreshold = 256

    /// Set by `write`. **A pure test observable with no production reader —
    /// `grep -rn "isDirty" Sources/` finds the declaration, the set in
    /// `write`, the clear in `clearDirty`, and doc comments; there is no
    /// `if stateTable.isDirty` anywhere.** `Window`'s entire production
    /// mechanism is `onWrite` below, which fires unconditionally on every
    /// write and cannot be reached through this flag: `onWrite` already
    /// calls `setNeedsRedraw()` whenever `isDirty` goes true, so a
    /// hypothetical `if stateTable.isDirty { setNeedsRedraw() }` in `Window`
    /// would be unreachable dead code, not a fix. Kept anyway — this is what
    /// this task's own tests read, two of which construct no `Window` at
    /// all — and listed in CLAUDE.md's declared-but-inert table under the
    /// shape `Style.overflow` had until stage 10 deleted it (`LR-FM` item 1):
    /// a production write with no production read.
    ///
    /// **Deliberately NOT raised by `withState`.** `ScrollView`'s per-frame
    /// offset bookkeeping (`ScrollChrome.resolvedOffset`) goes through
    /// `withState` on every render, scrolled or not — if that raised this
    /// flag, every frame would mark it dirty, which would defeat the point
    /// of an observable meant to distinguish a `@State` write from routine
    /// per-frame bookkeeping. `write` is the only path in, and it exists
    /// specifically because `@State`'s setter needs a distinct one.
    private(set) var isDirty: Bool = false

    /// Fired by `write`. This is the ENTIRE production mechanism — see
    /// `isDirty`'s doc above for why a flag alone cannot be one:
    /// `Window.drawFrameIfNeeded` pauses the display link whenever the
    /// window is clean and has no reason to poll anything while paused, so a
    /// flag it merely *could* consult would stay unread for as long as the
    /// window sits idle — exactly the state a `@State` write from outside
    /// the render loop (a click handler, a completion callback) needs to
    /// escape. `Window.init` installs this pointing at its own
    /// `setNeedsRedraw()`, captured weakly: `Window` owns this table, so a
    /// strong capture here would be a retain cycle.
    var onWrite: (@MainActor () -> Void)?

    /// Who made the write `onWrite` is firing for (`FP-S`): set by `write(_:_:by:)` around the call and by
    /// `TimelineStore`'s wake, `nil` otherwise. A metatype and a number: nothing is formatted unless a trace prints it.
    var writer: DirtyOwner?

    init() {}

    /// How many entries survive. Test observability; not part of the contract.
    ///
    /// `internal`, like `peek`: `StateTable` is unreachable from outside the
    /// module anyway (`Frame.stateTable` and the passes' `frame` are internal),
    /// so `public` here bought nothing and implied a supported API.
    var count: Int { storage.count }

    /// Every id holding an entry. A test observable with no production reader,
    /// on `count`'s footing: the differential harness compares two tables' ids
    /// (plan task 7, ruling LR-D).
    var ids: Set<GlobalElementID> { Set(storage.keys) }

    /// How many times `withState` has actually run its `body` and written an
    /// entry, cumulative since this table was created. Test observability, on
    /// `isDirty`'s exact footing — no production reader, `internal` for the
    /// same reason `count` is.
    ///
    /// **Added for the animation milestone's Task 3 fix round, ruling C2.**
    /// Neither `count` nor `isDirty` can see write *frequency*: `withState`
    /// overwriting an EXISTING key changes neither the dictionary's size nor
    /// `isDirty` (`withState` never sets it — see that flag's own doc for
    /// why). A caller that re-writes a settled, unchanging entry every frame
    /// — precisely what `$anim`'s Ruling I forbids — is invisible to both.
    /// This counter is what makes that frequency assertable at all.
    private(set) var writeCount: Int = 0

    /// The compared `withState`s that found a changed value and wrote (`RW-O`): verify mode reads it to find a write a
    /// replay skipped. Never reset; a window reads a difference.
    private(set) var comparedWriteCount: Int = 0
    /// The ids of those writes in order, kept only in verify mode: a rebuild that recreates a rolled-back entry writes it
    /// again, which is not a write the replay skipped (`rollbackAttempt`).
    private(set) var comparedWriteIDs: [GlobalElementID] = []

    /// Read-modify-write the state at `id`, creating it from `initial` on first
    /// access, and **mark it as still live**.
    ///
    /// Marking happens on access rather than on production because an element
    /// that is produced but never touches its state has nothing worth keeping —
    /// and because `Element`'s phases have no "I exist" callback separate from
    /// the work they do.
    ///
    /// **There is no longer an unidentified caller.** This took a
    /// `GlobalElementID?` and gave an anonymous element a scratch value that was
    /// discarded on return; structural identity removed the `nil` from the type,
    /// so every element that calls this has a real key and a real entry. The
    /// scratch branch is gone rather than unreachable — the mechanism is
    /// `GlobalElementID.child(of:at:name:)`'s non-optional return, which the
    /// compiler checks, not a convention a reader has to remember.
    ///
    /// **`marked` — not `write` — is what `sweep()` reads to decide who was
    /// actually produced.** `withState` and `mark` insert into it; `write`
    /// deliberately does not (see `write`'s own doc for why). **Correction to
    /// an earlier draft of this comment, caught by a review rather than by
    /// a test:** it claimed `withState` "runs only from inside a frame's own
    /// construction," which is false — `Window.applyScroll`
    /// (`Window.swift:711`) calls `stateTable.withState` directly, from raw
    /// scroll-wheel handling, entirely outside `Frame.render`. `mark`'s only
    /// path in (`StateBinder.bind`, `ElementGroup.swift:112` and
    /// `Frame.swift:896`) really is exclusively frame construction — checked
    /// by grepping every call site of `StateBinder.bind`, not assumed — but
    /// `withState` is not, so "both run only from inside a frame's own
    /// construction" overstated it for one of the two. What actually
    /// distinguishes `withState` from `write` is narrower: `withState`'s
    /// callers are a small, framework-owned set (`LayoutPass`/`PrepaintPass`/
    /// `PaintPass`'s wrappers, `ScrollView`'s own bookkeeping, and
    /// `Window.applyScroll`'s scroll-offset write) that are all tied to a
    /// scroll region's continued existence — a wheel event that reaches
    /// `applyScroll` always calls `setNeedsRedraw()` right after, so the
    /// region is about to be produced again regardless. `write` has exactly
    /// one caller (`@State`'s `wrappedValue` setter, `State.swift:64`) and
    /// says nothing at all about whether its element still exists. The
    /// single field every one of the three flips is still `Entry.isLive`,
    /// and `marked` membership is still the one thing allowed to differ
    /// between them — that part of the "one path" claim holds; only the
    /// reason given for `withState`'s half did not.
    func withState<S>(_ id: GlobalElementID,
                      initial: @autoclosure () -> S,
                      _ body: (inout S) -> Void) {
        if retainLog != nil || contentMemos.heldPaintDepth > 0 { contentMemos.transientTaintThisFrame = true }   // a paint that writes state: not the routine writes of build and prepaint
        retainLog?.taint("stateWrite", transient: true)   // a paint that rewrites an entry cannot be replayed (`SB-U`)
        if let log = prepaintLog, log.allowedStateWrites == 0 { log.taint("stateWrite") }
        // A build that writes an entry cannot be grafted, except an animation baseline, whose value is a function
        // of what the graft's key holds: it stays live (`RK-F`).
        if contentMemos.journal.isRecording {
            if case .named(let name) = id.component, name.name.hasPrefix("$anim") {
                contentMemos.journal.record(.liveState(id))
            } else {
                contentMemos.journal.taint("stateWrite")
            }
        }
        marked.insert(id)
        // An absent entry takes `initial()` whatever `S` is (plan task 15's
        // lane-1 fix round, `CX-F`'s rule applied here too): the old
        // `(storage[id]?.value as? S) ?? initial()` cast an absent entry's
        // `nil` to an optional `S` as `.some(nil)`, so the public
        // `LayoutPass`/`PrepaintPass`/`PaintPass.withState(id, initial:
        // Optional(5))` handed its body `nil` — divergence 85's shape. Pinned
        // by `thePublicWithStateHandsAnOptionalStateItsInitialValueOnFirstAccess`.
        var value: S
        if let entry = storage[id], let stored = entry.value as? S {
            value = stored
        } else {
            value = initial()
        }
        body(&value)
        logUndo(id)
        versionCounter &+= 1
        storage[id] = Entry(value: value, lastSeenGeneration: generation, isLive: true,
                            version: versionCounter)
        writeCount += 1
    }

    // MARK: Beginning, rolling back and accepting an attempt (`RK-AI`)

    /// Opens an attempt: the build that follows may be abandoned after its paint and built again (`RK-C`, `RK-N`). The first
    /// write of each id from here is logged until `acceptAttempt` or `rollbackAttempt`, so the redo starts from the table the
    /// attempt did (`rollbackAttempt`). Costs nothing until something writes.
    func beginAttempt() {
        attemptRestorables.removeAll(keepingCapacity: true)
        attemptUndo.removeAll(keepingCapacity: true)
        attemptMarked = marked
        contentMemos.attemptRecorded.removeAll(keepingCapacity: true)
        contentMemos.recordsAttempt = true
        attemptReadCount = readJournal.count
        attemptMarkCount = markJournal.count
        attemptArmed = true
    }

    /// Puts the table back as `beginAttempt` found it, and returns the ids the attempt created (verify mode's `writeMissed`
    /// check names them). The entries (value, generation, liveness and **version**, so a standing ledger's versions still
    /// match), `marked`, the two journals and every registered in-place store (`AttemptRestorable`). `versionCounter` stays
    /// monotonic, so a version is never handed out twice. The attempt's own `@State` writes did fire `onWrite`: the window may draw one frame more
    /// than it needed, never one fewer. A table with no open attempt is untouched.
    /// `recordIsValid` answers whether a paint record the attempt made still holds only what the rollback left standing (`GL-K`: every glyph
    /// slot it names is still packed); the others are cleared and the redo paints those occurrences again. The default clears them all.
    @discardableResult
    func rollbackAttempt(recordIsValid: (RetainedRecord) -> Bool = { _ in false }) -> Set<GlobalElementID> {
        guard attemptArmed else { return [] }
        var created = Set<GlobalElementID>()
        for (id, prior) in attemptUndo {
            if let prior {
                storage[id] = prior
            } else {
                storage.removeValue(forKey: id)
                created.insert(id)
            }
        }
        marked = attemptMarked
        if readJournal.count > attemptReadCount { readJournal.removeSubrange(attemptReadCount...) }
        if markJournal.count > attemptMarkCount { markJournal.removeSubrange(attemptMarkCount...) }
        for restorable in attemptRestorables { restorable.rollbackAttempt() }
        // A paint record the attempt made may hold the atlas slots of glyphs the rollback forgets (`GL-K`): the redo paints those occurrences again.
        for entry in contentMemos.attemptRecorded { if let record = entry.record, !recordIsValid(record) { entry.record = nil } }
        closeAttempt(rolledBack: true)
        return created
    }

    /// The attempt is the frame that is kept: the log is dropped (its capacity kept up to `attemptLogRetainedEntries`).
    func acceptAttempt() {
        guard attemptArmed else { return }
        closeAttempt()
    }

    private func closeAttempt(rolledBack: Bool = false) {
        lastAttempt = AttemptTally(closed: lastAttempt.closed + 1, loggedEntries: attemptUndo.count,
                                   registeredStores: attemptRestorables.count, rolledBack: rolledBack)
        for restorable in attemptRestorables { restorable.endAttempt() }
        attemptRestorables.removeAll(keepingCapacity: true)
        if attemptUndo.count > Self.attemptLogRetainedEntries {
            attemptUndo = [:]
        } else {
            attemptUndo.removeAll(keepingCapacity: true)
        }
        attemptMarked = []
        contentMemos.recordsAttempt = false
        contentMemos.attemptRecorded.removeAll(keepingCapacity: true)
        attemptArmed = false
    }

    /// Registers in-place reference state the open attempt is about to mutate (`RK-AJ`). The store is told to begin the moment it
    /// is registered, so a store registered before its first mutation can be rolled back to it; one registered twice is begun once.
    /// A no-op when no attempt is open.
    func restorable(_ store: AttemptRestorable) {
        guard attemptArmed else { return }
        for held in attemptRestorables where held === store { return }
        attemptRestorables.append(store)
        store.beginAttempt()
    }

    // MARK: Read-only access (`RW-C`, `RW-D`, `RW-E`)

    /// Whether `id` is a slot with a retention channel of its own (`$ax`, `$focus`, `$anim...`): the read set leaves it out.
    static func ownsItsChannel(_ id: GlobalElementID) -> Bool {
        guard case .named(let name) = id.component else { return false }
        let text = name.name
        return text.hasPrefix("$anim") || text.hasPrefix("$ax") || text.hasPrefix("$focus")
    }

    /// The ids of every stored entry (verify mode snapshots them before a build).
    func entryIDs() -> Set<GlobalElementID> { Set(storage.keys) }

    /// The entries the open (unswept) frame read or re-noted (`RW-O`): verify mode takes an abandoned replayed build's set this way before it
    /// builds the frame again, since only a completed frame sweeps. **The journals are not emptied**: the rollback truncates them to what they
    /// held when the attempt began (`RK-AI`), which keeps what an input handler noted between frames (the rollback channel compares them).
    func takeUnsweptJournals() -> Set<GlobalElementID> {
        Set(readJournal).union(markJournal)
    }

    /// Appends `id` to the read journal and the graft journal (`RW-D`). No version moves and nothing is tainted.
    func noteRead(_ id: GlobalElementID) {
        guard contentMemos.retainsSubtrees, !Self.ownsItsChannel(id) else { return }
        readJournal.append(id)
        contentMemos.journal.record(.stateRead(id, entryVersion(id)))
    }

    /// Marks `id` live without a version, a write or a journal read (`RW-E`): what a replay of a record's liveness
    /// repeats, and what a read-only access does besides noting its read. Idempotent with a fresh frame's access.
    func touchLive(_ id: GlobalElementID) {
        marked.insert(id)
        if let index = storage.index(forKey: id) {
            if attemptArmed, !storage.values[index].isLive { logUndo(id) }
            storage.values[index].isLive = true
        }
    }

    /// A read-only access: live in every open window's liveness channel, and a read.
    private func noteLiveRead(_ id: GlobalElementID) {
        touchLive(id)
        retainLog?.lives.append(id)
        prepaintLog?.lives.append(id)
        contentMemos.journal.record(.liveState(id))
        noteRead(id)
    }

    /// The stored value at `id` as an `S`, or `nil` (absent or another type): no write, no version, no `writeCount`, no taint, no
    /// journal entry and no liveness mark. For input-time reads (`Window.editState`, `RK-AT`), which are not part of any build window.
    func stored<S>(_ id: GlobalElementID, as type: S.Type = S.self) -> S? { storage[id]?.value as? S }

    /// The entry at `id` read without writing it back (`RW-C`): no version, no `writeCount`, no taint; the access
    /// marks the entry live and joins the read set. An absent entry, or one of another type, is today's `withState`
    /// (a creation: a write).
    func readState<S>(_ id: GlobalElementID, initial: @autoclosure () -> S) -> S {
        if let entry = storage[id], let stored = entry.value as? S {
            noteLiveRead(id)
            return stored
        }
        let seed = initial()
        var result = seed
        withState(id, initial: seed) { result = $0 }
        // The creating frame's windows read (and keep live) what they created: a record made there that hits later must
        // validate against this version, and replay this entry's liveness (`RW-E`, `RW-F`).
        noteLiveRead(id)
        return result
    }

    /// A `withState` whose body may re-store what is there (`RW-B`): when `unchanged(old, new)` the access is a
    /// `readState` (no version, no taint), otherwise exactly the plain write. An absent entry or another type is a write.
    func withState<S>(_ id: GlobalElementID,
                      initial: @autoclosure () -> S,
                      unchanged: (S, S) -> Bool,
                      _ body: (inout S) -> Void) {
        guard let entry = storage[id], let old = entry.value as? S else {
            withState(id, initial: initial(), body)
            noteLiveRead(id)   // as `readState`'s creation: the window that created the entry names it
            return
        }
        var value = old
        body(&value)
        if unchanged(old, value) {
            noteLiveRead(id)
            return
        }
        // The body already ran: the plain write stores its result without running it again.
        comparedWriteCount += 1
        if retainedVerifiesFromEnvironment { comparedWriteIDs.append(id) }
        let result = value
        withState(id, initial: result) { $0 = result }
        noteLiveRead(id)   // the write taints every open window; a prepaint-only taint still leaves a paint record, which owes the entry its liveness
    }


    /// Mark `id` live for this frame's sweep, without reading or creating an
    /// entry for it.
    ///
    /// `withState` marks on access because an element that never touches its
    /// state has nothing worth keeping. That rule is wrong for `@State`: a
    /// value read only inside an `if` would go unmarked on frames where the
    /// branch is not taken, and the next `sweep()` would discard it — a
    /// counter that silently resets. Declaring `@State` is sufficient intent
    /// to keep it, so `StateBinder` calls this for every slot, every frame,
    /// independent of whether that frame ever reads `wrappedValue`.
    ///
    /// **Resurrects a tombstoned entry immediately.** A tombstone's `isLive`
    /// would otherwise stay `false` until the next `sweep()` ran, and a
    /// caller that marks an entry and then reads `isLive(_:)` in the same
    /// frame — before any `sweep()` — must see it as live right away. This is
    /// the same field `withState`/`write` set via a freshly-built `Entry`;
    /// there being no existing entry to resurrect here is a no-op, not an
    /// error — `mark` is called for slots that may not have been written to
    /// yet.
    func mark(_ id: GlobalElementID) {
        if contentMemos.retainsSubtrees { markJournal.append(id) }
        contentMemos.journal.record(.mark(id))   // `RK-F`
        retainLog?.marks.append(id)
        marked.insert(id)
        // `PA-E`: through the index; `storage[id]?.isLive = true` runs a `modify` coroutine that allocates.
        if let index = storage.index(forKey: id) {
            if attemptArmed, !storage.values[index].isLive { logUndo(id) }
            storage.values[index].isLive = true
        }
    }

    /// `mark`, and on a slot with **no entry** stores `initial` as its first evaluation (`FV-A`, overturns `LC-S`
    /// item 1): a `@State` keeps the default it was first built with for the view's lifetime, as SwiftUI does (probe
    /// `swiftui-lifecycle.swift` `D2`, `D3`), instead of reading the freshly built struct's default every build.
    ///
    /// **Not a write.** No `isDirty`, no `onWrite`, no `writeCount`, no taint: the entry holds what the bind would
    /// have read anyway, and any window opened on this build reads the seeded version afterwards, so a seed taints
    /// nothing (`FV-B`, amends `RW-F`). The entry is versioned from the same counter as a
    /// write, so a slot that was reset and seeded again never repeats a number. It is journalled as the plain `.mark`:
    /// a replay marks an entry that is still there, and recording the value would make a `GraftRecord` hold the
    /// instance past its reset. A slot that already has an entry, of any type, is untouched. One `storage.index` lookup
    /// (`PA-E`); `initial` is evaluated, and boxed into `Any`, only on a miss.
    func mark<S>(_ id: GlobalElementID, seeding initial: @autoclosure () -> S) {
        if contentMemos.retainsSubtrees { markJournal.append(id) }
        contentMemos.journal.record(.mark(id))   // `RK-F`; `FV-B`: no value in the journal
        retainLog?.marks.append(id)
        marked.insert(id)
        if let index = storage.index(forKey: id) {
            if attemptArmed, !storage.values[index].isLive { logUndo(id) }
            storage.values[index].isLive = true
        } else {
            logUndo(id)
            versionCounter &+= 1
            storage[id] = Entry(value: initial(), lastSeenGeneration: generation, isLive: true, version: versionCounter)
        }
    }

    /// Write `value` at `id`, setting the entry live immediately, and —
    /// unlike `withState`/`mark` — raising `isDirty` and firing `onWrite`.
    ///
    /// **Deliberately does NOT join `marked`, and this is a decision this
    /// task made rather than one the brief specified — see the report.**
    /// `mark`'s only call path (`StateBinder.bind`) runs exclusively from
    /// inside a frame's own construction, so its `marked.insert` is a true
    /// "this element was produced this frame" signal. `withState` is looser
    /// — it is also called from `Window.applyScroll` in direct response to a
    /// raw scroll-wheel event, outside any frame — but every one of its
    /// callers is a small, framework-owned set tied to a scroll region's
    /// continued existence, and a wheel event that reaches `applyScroll`
    /// always triggers `setNeedsRedraw()`, so the region is about to be
    /// produced again regardless of exactly which call marked it (see
    /// `withState`'s own doc for the correction to an earlier, overstated
    /// version of this claim). `write` is different in kind, not degree: it
    /// is `@State`'s `wrappedValue` setter, has exactly one call site
    /// (`State.swift:64`), and can run from *anywhere* — most often a click
    /// handler firing between frames — with no relationship at all to
    /// whether its element still exists. Treating a write as equivalent to
    /// production would let an element that was never rendered this frame
    /// masquerade as live for exactly one sweep, which is wrong for what
    /// `isLive` promises AX (spec §9): produced, not merely poked. If the
    /// owning element genuinely is being produced this frame, its own
    /// `mark`/`withState` call already keeps the entry live; this only
    /// changes what happens to a write whose element is NOT being produced —
    /// its value still survives the next `sweep()` (tombstones keep every
    /// value, unconditionally), it just is not reported live until something
    /// marks it again. Pinned by `anUnmarkedEntryIsRetainedAsATombstoneWithItsValue`
    /// (`TombstoneTests.swift`): `write` then an immediate `sweep()`, with
    /// nothing else touching the id, ends with `isLive == false` and
    /// `peek == 42`.
    ///
    /// This is `@State`'s `wrappedValue` setter's path and is meant to have
    /// no other caller: anything that reads-then-maybe-writes on its own
    /// schedule (`ScrollView`'s offset, `withState`'s other callers) must not
    /// dirty the window on every frame it happens to run on. A `@State`
    /// write, by contrast, is exactly the SwiftUI-authority signal that
    /// something changed and a redraw is owed (ruling: SwiftUI is the design
    /// authority where it and CSS differ; CSS has no opinion on invalidation
    /// at all). **"Meant to" is a comment, not an enforced constraint**:
    /// `S` is unconstrained and unconnected to any prior value at `id`, so
    /// nothing here stops a second, differently-typed caller from reaching
    /// this method at all.
    ///
    /// **Measured, unconstrained-type behaviour, not a regression:** writing
    /// to a slot that does not yet exist creates it — an ordinary first
    /// write. Writing a value of a DIFFERENT type than what is already
    /// stored at `id` silently clobbers it: `storage[id]` becomes the new
    /// value under the new type, `peek(id, as: OldType.self)` then returns
    /// `nil`, and a `State<OldType>` bound to that slot reads back its own
    /// `initialValue` with no trap and no diagnostic. This is identical to
    /// `withState(id, initial:)`'s own long-standing clobber semantics — `S`
    /// was never anchored to the slot's stored type there either — so this
    /// is not a new hazard `write` introduces, only one it inherits.
    func write<S>(_ id: GlobalElementID, _ value: S, by owner: DirtyOwner? = nil) {
        if retainLog != nil || contentMemos.heldPaintDepth > 0 { contentMemos.transientTaintThisFrame = true }   // a paint that writes state: not the routine writes of build and prepaint
        retainLog?.taint("stateWrite", transient: true)
        prepaintLog?.taint("stateWrite")
        contentMemos.journal.taint("stateWrite")   // `RK-F`
        if departedOverlay?.roots.contains(where: { id.isOrDescends(from: $0) }) == true {
            departedOverlay?.values[id] = value   // `LC-I` item 2: discarded with the overlay
            return
        }
        logUndo(id)
        versionCounter &+= 1
        storage[id] = Entry(value: value, lastSeenGeneration: generation, isLive: true,
                            version: versionCounter)
        isDirty = true
        writer = owner
        onWrite?()
        writer = nil
    }

    /// Clear `isDirty`. `Window.drawFrameIfNeeded` calls this at the same
    /// point it sets `needsRedraw = false` — BEFORE `renderRoot` runs, not
    /// after. Clearing after would swallow a write made during the frame
    /// itself: the flag would go true during `renderRoot` and then false
    /// again on the very next line, with nothing left to observe it. Clearing
    /// before means a write during the frame re-raises the flag, and the next
    /// `drawFrameIfNeeded` sees it — the same shape `frame.wantsAnotherFrame`
    /// already uses for exactly this reason.
    func clearDirty() { isDirty = false }

    /// Whether an entry exists at `id` (`RK-F`: a graft's live baselines must still be there).
    func hasEntry(_ id: GlobalElementID) -> Bool { storage[id] != nil }

    /// Keeps the entry at `id` live for this frame's sweep without writing it: what a graft stands for when the
    /// build it replaces rewrote an animation baseline (`RK-F`). Journalled again so an enclosing window sees it.
    func markLive(_ id: GlobalElementID) {
        contentMemos.journal.record(.liveState(id))
        marked.insert(id)
        if let index = storage.index(forKey: id) {
            if attemptArmed, !storage.values[index].isLive { logUndo(id) }
            storage.values[index].isLive = true
        }
    }

    /// Read the state at `id` without marking it. Test observability: a reader
    /// that marked would make liveness assertions pass by the act of checking
    /// them.
    ///
    /// **Returns a tombstone's value too.** Since this task, `sweep()` no
    /// longer deletes an unmarked entry, so `peek` after a sweep can return a
    /// value for an element that was not produced this frame — that is the
    /// whole point of a tombstone. Use `isLive(_:)` to ask whether the owning
    /// element was actually produced.
    ///
    /// **An absent entry is `nil` whatever `S` is** (plan task 15, ruling
    /// `CX-F`, divergence 85 retired). This read `storage[id]?.value as? S`,
    /// and for an optional `S` the cast of an absent entry's `nil` to `S`
    /// succeeds as `.some(nil)` — so `State.wrappedValue`'s `?? initialValue`
    /// never ran and `@State var x: Int? = 2` read `nil` until its first
    /// write, where SwiftUI reads 2 (`docs/probes/swiftui-closeout.swift` O1).
    /// A STORED `nil` is still a value and still reads `nil` (O2) — the absent
    /// case is told apart by the dictionary lookup, never by the stored value.
    /// Pinned by `anOptionalStateWithANonNilInitialValueReadsItBeforeItsFirstWrite`
    /// and its separating arm `aNilWrittenToAnOptionalStateReadsNilNotItsInitialValue`.
    func peek<S>(_ id: GlobalElementID, as type: S.Type = S.self) -> S? {
        if contentMemos.retainsSubtrees { noteRead(id) }
        if let overlay = departedOverlay {
            if let value = overlay.values[id] { return value as? S }
            if overlay.roots.contains(where: { id.isOrDescends(from: $0) }) { return nil }
        }
        guard let entry = storage[id] else { return nil }
        return entry.value as? S
    }

    /// Whether `id`'s element was produced by the frame now being built (more
    /// precisely: whether it was marked since the last `sweep()`).
    ///
    /// **`false` does NOT mean "gone."** A tombstoned entry keeps its value —
    /// `peek(_:as:)` still returns it — and is resurrected by the next `mark`,
    /// `withState` or `write` naming it. This reports only whether the
    /// element was produced, which is what an AX handle will read as invalid
    /// (spec §9) once that layer exists.
    func isLive(_ id: GlobalElementID) -> Bool { storage[id]?.isLive ?? false }

    /// Re-mark every entry's liveness for the frame just finished, retain
    /// every entry regardless of the answer, and — only once the table has
    /// grown past `sweepThreshold` — reap the ones that are both unmarked and
    /// stale.
    ///
    /// Called once per frame, **after** the frame is built.
    ///
    /// **The liveness pass no longer deletes anything — that was this
    /// milestone's Task 1.** Before it, this was `storage = storage.filter {
    /// marked.contains($0.key) }`: an unmarked entry vanished, value and all,
    /// on the very sweep after its element stopped being produced. Now every
    /// entry survives that pass; only its `isLive` flag (and, for the marked
    /// ones, `lastSeenGeneration`) moves.
    ///
    /// **Clearing `marked` here is what makes the ordering matter, and it is
    /// subtler than it looks.** Because marks are cleared only inside this
    /// function, sweeping at the *start* of a frame still sees the previous
    /// frame's marks — so the wrong ordering does not lose everything, it
    /// introduces a **one-frame liveness lag** (before this task, when
    /// `sweep()` still deleted, the same ordering mistake was a one-frame
    /// *eviction* lag — the whole value stayed an extra frame rather than
    /// just the `isLive` flag). An earlier version of this
    /// comment claimed the stronger, false thing and named
    /// `stateSurvivesARebuildWhenTheElementIsProducedAgain` as the witness; that
    /// test stays green under the ordering mutation. The test that actually
    /// reddens is `anElementThatStopsBeingProducedLosesLivenessButKeepsItsValue`
    /// (formerly `anElementThatStopsBeingProducedIsSweptByTheNextFrame`, before
    /// this task inverted it — see that test's own comment).
    ///
    /// **The reap runs second, guarded on `storage.count > sweepThreshold`, so
    /// the steady state pays nothing at all** — a table sitting at 20 entries
    /// (this type's own doc above, `sweepThreshold`'s own comment) never even
    /// evaluates a single entry's staleness. `entry.lastSeenGeneration
    /// + staleAfterGenerations < generation` — addition against the just-
    /// advanced `generation`, not subtraction from it — is deliberate:
    /// `generation` is a `UInt64` starting at 0, and a subtracting form
    /// (`generation - staleAfterGenerations`) underflows and traps on any of
    /// the first `staleAfterGenerations` sweeps of this table's life. The
    /// addition form asks the identical question and cannot underflow.
    /// **`isLive` is checked too, and today that check is REDUNDANT BY
    /// CONSTRUCTION — not the line the "never reap a live entry" promise
    /// rests on.** The liveness loop directly above this one is what the
    /// promise actually rests on: for every key, unconditionally, it sets
    /// `isLive := isMarked` and, exactly when marked, stamps
    /// `lastSeenGeneration := generation` — the value just incremented at
    /// the top of this same call. So by the time this loop runs,
    /// `isLive == true ⟺ lastSeenGeneration == generation` is a structural
    /// invariant of the pass above, not a probabilistic fact about who
    /// happens to be current. Substitute that equality into the staleness
    /// test and a live entry's `lastSeenGeneration + staleAfterGenerations
    /// < generation` becomes `generation + staleAfterGenerations <
    /// generation` — false for any `staleAfterGenerations >= 1` — so no
    /// live entry can ever be stale here, with or without `!entry.isLive`.
    /// Proved both ways: read the two loops together, and empirically —
    /// deleting the `!entry.isLive` conjunct produces a byte-identical
    /// **782/782** test run (re-run 2026-09-02 at the whole-branch fix wave;
    /// it read 758/758 when first measured, which was that task's own suite
    /// size — the claim is "byte-identical", and the count only dates it).
    ///
    /// **Kept anyway, on purpose, as an honest label rather than dead
    /// code.** The redundancy is an accident of *this* ordering, not a law:
    /// it breaks the moment either (1) the liveness loop stops stamping
    /// `lastSeenGeneration` together with `isLive` in the same pass — e.g.
    /// a future caller resurrects an entry (`mark`) without the stamp
    /// happening until some later sweep — or (2) the reap runs *before*
    /// the liveness loop instead of after it. Either change makes this
    /// conjunct the only thing standing between a live entry and getting
    /// reaped. Delete it today and nothing reddens; delete it and make
    /// either of those changes later and something will, silently, unless
    /// this line is still here to catch it.
    func sweep() {
        acceptAttempt()   // `RK-AI`: a frame that reaches its sweep is the attempt that is kept; nothing after it is undone
        resetFocusSlots.removeAll(keepingCapacity: true)
        // `ID-R`: a name an evaluated position replaced, and that this frame
        // produced nowhere, is reset before the next frame can return to it.
        // Both resets — these names and `noteAbsent`'s slots — share one pass.
        for name in departedNames where !producedNames.contains(name) {
            departedNameResets += 1
            departedRoots.insert(name)
        }
        // `DD-C`: what an evaluated loop stopped producing joins the same pass.
        queueLoopResets()
        resetQueuedEntries()
        departedNames.removeAll(keepingCapacity: true)
        lastResetScanWork = resetScanWork
        resetScanWork = 0
        swap(&namedPositions, &previousNamedPositions)
        namedPositions.removeAll(keepingCapacity: true)
        producedNames.removeAll(keepingCapacity: true)
        windowedParents.removeAll(keepingCapacity: true)
        swap(&loopExtents, &previousLoopExtents)
        loopExtents.removeAll(keepingCapacity: true)

        lastMarkJournal = markJournal
        markJournal.removeAll(keepingCapacity: true)
        lastReadJournal = readJournal   // `RW-O`: verify mode compares a replayed build's reads with a fresh one's after the sweep
        readJournal.removeAll(keepingCapacity: true)
        generation += 1
        for id in storage.keys {
            let isMarked = marked.contains(id)
            storage[required: id].isLive = isMarked
            if isMarked {
                storage[required: id].lastSeenGeneration = generation
            }
        }
        marked.removeAll(keepingCapacity: true)
        // `ID-C`: this frame's produced conditional slots become the set the next
        // frame's `noteAbsent` compares against. A swap, so no allocation once warm.
        swap(&producedSlots, &previouslyProducedSlots)
        producedSlots.removeAll(keepingCapacity: true)

        if storage.count > Self.sweepThreshold {
            for (id, entry) in storage
            where !entry.isLive && entry.lastSeenGeneration + Self.staleAfterGenerations < generation {
                storage.removeValue(forKey: id)
            }
        }
        contentMemos.endFrame()   // `IV-B`: untouched memos go, their sessions are spent
    }
}

/// What one sweep's resets deleted while a disappearance might read it
/// (ruling `LC-I`): the deleted values by id, and the reset roots — an id at
/// or under one is departed. A value type, so an overlay's writes stay in the
/// copy the disappearance holds.
struct DepartedState {
    var values: [GlobalElementID: Any]
    let roots: Set<GlobalElementID>
}


// MARK: - The build channels (`RK-N`, verify mode and the graft's journal tests)

/// What a build writes into the table's sweep-visible sets, as comparable values (`RK-N`): the marks, the produced
/// conditional slots, the named positions and names, the loop extents, the windowed parents, the memo entries kept for
/// the sweep and the animation entries touched. A grafted build and a fresh one must leave the same sets.
struct BuildChannels: Equatable {
    var marked: Set<GlobalElementID> = []
    var produced: Set<GlobalElementID> = []
    var names: Set<GlobalElementID> = []
    var positions: [StateTable.NamedPosition: GlobalElementID] = [:]
    var loops: [GlobalElementID: Int] = [:]
    var windowed: Set<GlobalElementID> = []
    var memoKept: Set<ContentMemoStore.Key> = []
    var animationTouched: Set<GlobalElementID> = []
    /// The slots of the `@FocusState`s bound this build, read before `Window` takes them (`RK-AS`).
    var focusStates: Set<GlobalElementID> = []
    /// The lifecycle store's notes this build (`RL-D`).
    var lifecycle: [String] = []

    /// The first channel that differs, named, or `nil`.
    func difference(from other: BuildChannels) -> String? {
        if marked != other.marked { return "marks: only here \(marked.subtracting(other.marked).count), only there \(other.marked.subtracting(marked).count)" }
        if produced != other.produced { return "produced slots" }
        if names != other.names { return "produced names" }
        if positions != other.positions { return "named positions" }
        if loops != other.loops { return "loop extents" }
        if windowed != other.windowed { return "windowed parents" }
        if memoKept != other.memoKept { return "memo entries kept" }
        if animationTouched != other.animationTouched { return "animation entries touched" }
        if focusStates != other.focusStates { return "focus states" }
        if lifecycle != other.lifecycle { return "lifecycleStore: \(Set(lifecycle).symmetricDifference(other.lifecycle).sorted().prefix(3))" }
        return nil
    }
}

extension StateTable {
    func buildChannels(animation: AnimationStore) -> BuildChannels {
        BuildChannels(marked: marked, produced: producedSlots, names: producedNames, positions: namedPositions,
                      loops: loopExtents, windowed: windowedParents, memoKept: contentMemos.keptKeys,
                      animationTouched: animation.touchedIDs, focusStates: Set(focusStates.keys), lifecycle: animation.lifecycle.currentDigest)
    }

    /// The `@State` entries and their versions and liveness, sorted: what a test compares across two windows.
    var entryDigest: [String] {
        storage.map { "\(sbPath($0.key))|live:\($0.value.isLive)" }.sorted()
    }
}

// MARK: - In-place reference state (`RK-AJ`)

/// A class held in a state entry that is mutated in place (`RowExtentIndex` inside `LazyOrigin` and `ListOrigin`): the entry's
/// undo log restores the value, which still holds the same reference, so the object journals its own writes. It is registered
/// through `StateTable.restorable(_:)` before its first mutation of an attempt; `beginAttempt` then starts its journal,
/// `rollbackAttempt` undoes it exactly (the same bits, not the same up to rounding) and `endAttempt` frees it, after either.
protocol AttemptRestorable: AnyObject {
    func beginAttempt()
    func rollbackAttempt()
    func endAttempt()
    /// Everything the store holds that a frame can read, exactly (a test's before and after comparison).
    var attemptContents: String { get }
}

extension StateTable {
    /// Every entry, its liveness, generation, version and a description of its value, sorted: what a rollback test compares before an
    /// attempt and after the rollback (a `class` in a value prints its type and identity, so a reference swapped for a copy shows).
    var attemptDigest: [String] {
        storage.map { id, entry in
            let held = (entry.value as? LazyOrigin)?.extents ?? (entry.value as? ListOrigin)?.extents
            let contents = (held as? AttemptRestorable)?.attemptContents ?? ""
            return "\(sbPath(id))|live:\(entry.isLive)|gen:\(entry.lastSeenGeneration)|v:\(entry.version)|\(String(reflecting: entry.value))|\(contents)"
        }.sorted() + ["marked:\(marked.map { sbPath($0) }.sorted())|reads:\(readJournal.count)|marks:\(markJournal.count)"]
    }
}

// MARK: - The census of references held in state (`RK-AJ`, record 419)

/// What a class held in a state entry is, for the rollback: it journals its own writes (`restorable`: conforms to `AttemptRestorable`), it is a cache
/// whose answers are a pure function of an exact key (`cache`), or nothing mutates it after it is stored (`immutable`).
enum ReferenceKind: String {
    case restorable, cache, immutable
}

extension StateTable {
    /// The classes held in state entries, by name (generic arguments dropped), and one entry path each. Walks each value's stored properties to a depth of 6 and 16
    /// elements a collection; a class is not entered (its contents are its own contract). A test and verify mode read it.
    func referenceClasses() -> [String: String] {
        var found: [String: String] = [:]
        for (id, entry) in storage { Self.collectReferences(in: entry.value, path: sbPath(id), into: &found, depth: 0) }
        return found
    }

    private static func collectReferences(in value: Any, path: String, into found: inout [String: String], depth: Int) {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .class {
            if found[referenceName(of: value)] == nil { found[referenceName(of: value)] = "\(referenceModule(of: value))|\(path)" }
            return
        }
        guard depth < 6 else { return }
        for child in mirror.children.prefix(16) { collectReferences(in: child.value, path: path, into: &found, depth: depth + 1) }
    }

    static func referenceName(of value: Any) -> String {
        let name = String(describing: type(of: value))
        return String(name.prefix { $0 != "<" })
    }

    /// The module a value's type is declared in.
    static func referenceModule(of value: Any) -> String {
        String(String(reflecting: type(of: value)).prefix { $0 != "." })
    }

    /// Whether a class is the framework's (or the standard library's) to classify; an app's own model class held in `@State` is the app's contract: written by
    /// its actions, and a build must not write it (the doc contract of `RK-AJ`).
    static func isFrameworkReference(_ value: Any) -> Bool { frameworkModules.contains(referenceModule(of: value)) }

    /// The classification of a class held in an entry, `nil` for one nobody has classified.
    static func kind(ofReference value: Any, named name: String) -> ReferenceKind? {
        if value is AttemptRestorable { return .restorable }
        return classifiedReferences[name]
    }

    static let frameworkModules: Set<String> = ["MetalUI", "MetalUICore", "MetalUILayout", "MetalUIScene", "MetalUIText", "MetalUITextSystem", "MetalUIPortableText", "Swift"]

    /// The classes held in state entries that are neither `AttemptRestorable` nor classified, among `modules`' (the framework's by default): the rollback cannot digest
    /// what such a class holds, so an in-place write to it would go unseen (`RK-AJ`).
    func unclassifiedReferences(inModules modules: Set<String> = StateTable.frameworkModules) -> [String] {
        var samples: [String: Any] = [:]
        for (_, entry) in storage { Self.collectSamples(in: entry.value, into: &samples, depth: 0) }
        return samples.filter { modules.contains(Self.referenceModule(of: $0.value)) && Self.kind(ofReference: $0.value, named: $0.key) == nil }.keys.sorted()
    }

    /// Verify mode traps on a framework class held in state that is neither `AttemptRestorable` nor classified.
    func verifyReferencesAreClassified() {
        if let name = unclassifiedReferences().first {
            preconditionFailure("METALUI_VERIFY_RETAINED: rollback: a class held in state is neither AttemptRestorable nor classified: \(name)")
        }
    }

    private static func collectSamples(in value: Any, into samples: inout [String: Any], depth: Int) {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .class {
            let name = referenceName(of: value)
            if samples[name] == nil { samples[name] = value }
            return
        }
        guard depth < 6 else { return }
        for child in mirror.children.prefix(16) { collectSamples(in: child.value, into: &samples, depth: depth + 1) }
    }

    /// Classes known to be held in state entries that are not `AttemptRestorable`. A new one owes a row here, and the census test names it.
    static let classifiedReferences: [String: ReferenceKind] = [
        // Copy-on-write: `AXNode.declarations`' setter copies, the stored box is never written.
        "AXDeclarationsBox": .immutable,
        // Swift's key paths are immutable objects.
        "KeyPath": .immutable, "WritableKeyPath": .immutable, "ReferenceWritableKeyPath": .immutable, "PartialKeyPath": .immutable,
        // A memo whose answer is a pure function of its argument (asking twice answers the same, so a retained double build is safe).
        "MarkdownSourceMemo": .cache,
        // An outline's flattened rows: the group's per-frame cache, validated against its data by a read each frame and rebuilt from it, so a build twice answers once
        // (`OG-K`).
        "OutlineIndex": .cache,
        // Immutable: a parent and a component, both `let`.
        "GlobalElementID": .immutable,
        // The recorder's "a key already ended this recording" flag: written by a key event, read by the focus loss it causes; a build neither reads nor writes it.
        "RecordingEnd": .immutable,
        // A hint of row positions that every reader verifies with one read (`TBL-N`).
        "TableRowPositionCache": .cache,
        // The divider drag in progress: written by the drag gesture (input), never by a build (`TBL-S`).
        "TableResizeDragBox": .immutable
    ]
}
