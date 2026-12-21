import MetalUICore
import MetalUIPlatform

/// What an element's `onKey(_:)` runs, and what its answer means.
///
/// `true` claims the event: the walk stops there and nothing above it — no
/// ancestor, and not `Window.onInput` — sees the keystroke. `false` means "not
/// mine", and the event continues outward. That is the whole of the bubbling
/// contract, and it is a `Bool` rather than a `Void` precisely so an element can
/// look at a key and decline it without having to know what else is bound.
public typealias KeyHandler = @MainActor (KeyEvent) -> Bool

/// What each element asked for on the keyboard side, this frame — design spec
/// §4.2's "focus is a tree registered in prepaint".
///
/// **It is not a tree, and that is the point (and a ruling).** A
/// `GlobalElementID` is already a persistent linked list with a parent pointer,
/// so an element's ancestors are derivable from its id alone. Building a second
/// containment structure here would mean registering parenthood, keeping it in
/// sync with an identity that already encodes it, and paying for both. So this
/// records only **which ids asked for what**, and `focusChain(from:)` supplies
/// the shape by walking the id.
///
/// **Two members rather than one, because focusability and key handling are
/// separable** — see `Handlers.onKey`. An ancestor handles keys without being
/// focusable (a container binding a shortcut for its whole subtree); a text
/// field is focusable before anything is bound to it. A single "is interactive"
/// set could express neither.
///
/// Rebuilt from scratch every frame, exactly like `Frame.hitboxes` and the
/// `LayoutTree` — which is what makes "was the focused element produced this
/// frame" answerable at all (see `Frame.resolveFocus()`).
struct FocusRegistry {
    init() {}

    /// Reserved from the last frame's counts (`HP-K`): reserves only.
    init(reserving hint: Hint) {
        if hint.focusable > 0 { focusable.reserveCapacity(hint.focusable) }
        if hint.keyHandlers > 0 { keyHandlers.reserveCapacity(hint.keyHandlers) }
        if hint.tabOrder > 0 { tabOrder.reserveCapacity(hint.tabOrder) }
    }

    /// What a registry held, for the next frame's (`HP-K`).
    struct Hint: Equatable {
        var focusable = 0
        var keyHandlers = 0
        var tabOrder = 0
    }

    var countHint: Hint { Hint(focusable: focusable.count, keyHandlers: keyHandlers.count, tabOrder: tabOrder.count) }
    var capacityHint: Hint { Hint(focusable: focusable.capacity, keyHandlers: keyHandlers.capacity, tabOrder: tabOrder.capacity) }

    /// Every id that declared `.focusable()` this frame. Membership is what
    /// lets an id **hold** focus: `resolveFocus` clears a focused id that is
    /// not in here.
    private var focusable: Set<GlobalElementID> = []

    /// Every id that bound a key handler this frame, and what it bound.
    ///
    /// A dictionary rather than an array, because the only question asked of it
    /// is "does *this* id have one", once per level of the focus chain.
    private var keyHandlers: [GlobalElementID: KeyHandler] = [:]

    /// Every id that registered an action handler this frame, and for which
    /// action types — design spec §4.1's dispatch by type identity.
    ///
    /// Nested dictionaries rather than a flat `[Pair: Handler]`, because the
    /// question dispatch asks is "does *this* id handle *this* type", once per
    /// chain level, and the outer lookup is the one that usually misses.
    private var actionHandlers: [GlobalElementID: [ObjectIdentifier: ActionHandler]] = [:]

    /// The key context each id contributed this frame — framework spec §8.3's
    /// context stack, recorded flat and given its shape by the focus chain.
    ///
    /// **Keyed by id and not accumulated here**, for `focusChain(from:)`'s
    /// reason: the nesting is already encoded in `GlobalElementID`'s parent
    /// chain, so a stack assembled at registration time would be a second copy
    /// of a structure that already exists — and a wrong one, since prepaint
    /// order is not the focus chain.
    private var contexts: [GlobalElementID: KeyContext] = [:]
    private var textTargets: [GlobalElementID: TextInputTarget] = [:]
    /// Focusable elements in registration order — the tree's order, which is
    /// the Tab order (ruling TI-J).
    private(set) var tabOrder: [GlobalElementID] = []

    /// The restoring scopes (`KF-AM`, `MN-AS`) each focusable was registered under, outermost first. Empty, and never
    /// touched, while no scope exists: an app without one pays one `isEmpty` check per focusable.
    private var scopeStacks: [GlobalElementID: [RestoreScopeKey]] = [:]
    /// Every restoring scope prepainted this frame: "was the scope produced".
    private(set) var producedScopes: Set<RestoreScopeKey> = []

    mutating func noteScopeProduced(_ key: RestoreScopeKey) { producedScopes.insert(key) }
    mutating func noteScopes(_ stack: [RestoreScopeKey], for id: GlobalElementID) { scopeStacks[id] = stack }
    /// Whether any restoring scope was produced this frame.
    var hasRestoreScopes: Bool { !producedScopes.isEmpty }
    /// `id`'s restoring scopes, innermost first; empty for an element under none.
    func scopeChain(of id: GlobalElementID) -> [RestoreScopeKey] { scopeStacks[id]?.reversed() ?? [] }
    /// Every `Button`'s keyboard shortcut this frame, **in registration order**
    /// — the tree's order — so the first button in tree order wins a shared
    /// shortcut (plan task 12 part 1, `IX-F` item 3, probe `B4h`). Registered
    /// behind the one disabled gate, like everything here (`B4l`).
    private var shortcuts: [(id: GlobalElementID, target: ShortcutTarget)] = []

    /// Records whatever `handlers` asked for on the keyboard side, and nothing
    /// at all when it asked for neither.
    ///
    /// **The early return IS purely an optimisation, and it is worth saying so
    /// rather than dressing it up.** An earlier version of this comment claimed
    /// the opposite — that without it the registry would grow an entry per
    /// element per frame — and that is false: `isKeyTarget` is
    /// `onKey != nil || isFocusable`, so when it is false both `if`s below are
    /// false too and nothing is added either way. Measured: delete the guard and
    /// the registry is **byte-identical** and the suite stays green.
    ///
    /// What it buys is **cost**, and the cost is not small in aggregate: every
    /// element in the tree reaches this through its `prepaint`, and the
    /// overwhelming majority of them want nothing on the keyboard side, so this
    /// is one comparison instead of two on every node of every frame.
    ///
    /// **That also explains why no test guards it, which is the useful half.**
    /// A behaviourally inert line cannot be pinned by a behavioural assertion —
    /// mutating it away reddens nothing, correctly (a broken instrument rather
    /// than a coverage gap, in `docs/practices/verifying-tests-can-fail.md`'s
    /// terms). Do not "close" that with a test; there is nothing for one to
    /// see.
    mutating func register(_ handlers: Handlers, id: GlobalElementID) {
        guard handlers.isKeyTarget else { return }
        if handlers.isFocusable, focusable.insert(id).inserted { tabOrder.append(id) }
        if let onKey = handlers.onKey { keyHandlers[id] = onKey }
        if !handlers.actions.isEmpty { actionHandlers[id] = handlers.actions }
        if let context = handlers.keyContext { contexts[id] = context }
        if let target = handlers.textInput { textTargets[id] = target }
        if let shortcut = handlers.keyboardShortcut { shortcuts.append((id, shortcut)) }
        if let presses = handlers.keyboard?.keyPresses, !presses.isEmpty { keyPressHandlers[id] = presses }
        if let capture = handlers.keyboard?.capture { keyCaptures[id] = capture }
        if let clipboard = handlers.keyboard?.clipboard { clipboardHandlers[id] = clipboard }
    }

    /// The element the window seats focus on when it first draws, if any
    /// (ruling `FC-E`): the candidate with the smallest `top`, ties kept in
    /// registration (tree) order, so the first one noted wins a tie — **unless a
    /// `List` was noted before it in tree order** (`FC-F`, probes `I13`, `I13s`..
    /// `I13v`: a list holds the first responder itself), when nothing is seated.
    ///
    /// **One id and a few numbers, not a list**: the seat is the only question
    /// asked of the candidates, and a frame that replays a prepaint ledger
    /// notes none (a replay needs no seat, since the seat is read on the very
    /// first frame only and that frame replays nothing). They are therefore
    /// not part of any prepaint record or fingerprint.
    var initialSeat: GlobalElementID? {
        guard let best = bestSeat else { return nil }
        if let holder = firstSeatHolderOrdinal, holder < Int(bestSeatOrdinal) { return nil }
        return best
    }
    private var bestSeat: GlobalElementID?
    private var bestSeatTop: Float = 0
    /// An `Int32` beside `bestSeatTop`'s `Float`: they share one 8-byte slot, which pays for `focusedValueSites` (`FCV-H`, the
    /// idle frame's `theRedoneWorkFieldsAddNothingToAnIdleFrame` byte pin).
    private var bestSeatOrdinal: Int32 = 0
    private var firstSeatHolderOrdinal: Int?
    private var seatOrdinal = 0
    /// How many candidates were noted this frame — test observability.
    private(set) var seatCandidateCount = 0

    /// Notes `id`, at window-space `top`, as a candidate for the first-draw
    /// seat. The caller has already applied the candidate rule (a
    /// click-focusable element, enabled, not hidden, outside a `List`'s rows).
    mutating func noteSeatCandidate(id: GlobalElementID, top: Float) {
        seatCandidateCount += 1
        seatOrdinal += 1
        if bestSeat == nil || top < bestSeatTop {
            bestSeat = id
            bestSeatTop = top
            bestSeatOrdinal = Int32(truncatingIfNeeded: seatOrdinal)
        }
    }

    /// Notes a `List` (enabled, not hidden) at this point of the tree order: a
    /// candidate noted after it is not seated.
    mutating func noteSeatHolder() {
        seatOrdinal += 1
        if firstSeatHolderOrdinal == nil { firstSeatHolderOrdinal = seatOrdinal }
    }

    /// A hidden element's keyboard shortcut, and nothing else of its keyboard
    /// asks (plan task 12 part 1, `IX-K` item 3; arm X1).
    mutating func registerShortcut(_ handlers: Handlers, id: GlobalElementID) {
        if let shortcut = handlers.keyboardShortcut { shortcuts.append((id, shortcut)) }
    }

    /// A `.focused` binding (ruling `IX-J`), recorded for every produced
    /// element that carries one, focusable or not.
    @MainActor mutating func registerFocusBinding(_ binding: FocusBindingTarget, id: GlobalElementID) {
        if !binding.focusedValues.isEmpty { focusedValueSites.append((id, binding.focusedValues)) }   // `FCV-C`
        guard let slot = binding.state?.currentSlot else { return }
        focusBindings[id] = (slot, binding.value)
        focusBindingOwners[FocusBindingKey(slot: slot, value: binding.value)] = id
    }

    /// The `.focusedValue`/`.focusedSceneValue` writes of the frame, in tree order (`FCV-C`): empty,
    /// one empty-array word, for a window that wrote none.
    private var focusedValueSites: [(id: GlobalElementID, entries: [FocusedValueEntry])] = []

    /// What `@FocusedValue` reads in a window whose focus is `focused` (`FCV-A`, `FCV-B`): the scene
    /// values written anywhere, the later in tree order winning, then the values on the focused
    /// element and its ancestors, the innermost winning, over them. Empty and allocation free when
    /// nothing wrote a value.
    func focusedValues(focused: GlobalElementID?) -> FocusedValues {
        guard !focusedValueSites.isEmpty else { return FocusedValues() }
        var values = FocusedValues()
        for site in focusedValueSites {
            for entry in site.entries where entry.isScene { values.storage[entry.key] = entry.value }
        }
        var set: Set<ObjectIdentifier> = []
        var cursor = focused
        while let node = cursor {
            for site in focusedValueSites where site.id == node {
                for entry in site.entries where !entry.isScene && set.insert(entry.key).inserted {
                    values.storage[entry.key] = entry.value
                }
            }
            cursor = node.parent
        }
        return values
    }

    /// Every binding registered, as a sorted line each: element, slot and value (verify mode, `RK-AS`).
    var bindingFingerprint: [String] {
        focusBindings.map { "\(sbPath($0.key))|\(sbPath($0.value.slot))|\(String(describing: $0.value.value))" }.sorted()
            + focusedValueSites.flatMap { site in
                site.entries.map { "\(sbPath(site.id))|value|\($0.key.hashValue)|\($0.isScene)|\($0.identity)" }
            }
    }

    /// The `@FocusState` slot and value `id` is bound with, if any.
    func focusBinding(for id: GlobalElementID) -> (slot: GlobalElementID, value: AnyHashable)? {
        focusBindings[id]
    }

    /// The element bound to `slot` with `value` — the LAST in tree order when
    /// several are (SwiftUI does not specify one).
    func element(boundTo slot: GlobalElementID, value: AnyHashable) -> GlobalElementID? {
        focusBindingOwners[FocusBindingKey(slot: slot, value: value)]
    }

    /// Every `@FocusState` binding on `id` or an ancestor of it, **innermost first** (`FW-A`):
    /// what a focused element implies for the states bound on it and on the containers around
    /// it. Empty, with no allocation, when nothing on the path carries a binding.
    func focusBindings(within id: GlobalElementID) -> [(slot: GlobalElementID, value: AnyHashable)] {
        guard !focusBindings.isEmpty else { return [] }
        var found: [(slot: GlobalElementID, value: AnyHashable)] = []
        var cursor: GlobalElementID? = id
        while let node = cursor {
            if let binding = focusBindings[node] { found.append(binding) }
            cursor = node.parent
        }
        return found
    }

    /// The first text input in tab order at or inside `container`, or `nil` (`SV-AU`: where a sheet's focus starts).
    func firstTextInput(within container: GlobalElementID) -> GlobalElementID? {
        for id in tabOrder where textTargets[id] != nil && Self.id(id, isWithin: container) { return id }
        return nil
    }

    /// Whether `id` is `container` or inside it.
    static func id(_ id: GlobalElementID, isWithin container: GlobalElementID) -> Bool {
        var cursor: GlobalElementID? = id
        while let node = cursor {
            if node == container { return true }
            cursor = node.parent
        }
        return false
    }

    /// Drops everything the keyboard side registered outside `container` (`SV-AU`): while a sheet is the topmost presentation
    /// its content is the whole of what takes focus, Tab, shortcuts, key handlers, text input and the clipboard — the window
    /// behind it, as a sheet's parent window, takes no key. Run on the registry a window keeps for dispatch
    /// (`Window.lastFocusRegistry`), never on a frame's own, so the next frame's focus decision still sees every element.
    mutating func restrict(toDescendantsOf container: GlobalElementID) {
        func inside(_ id: GlobalElementID) -> Bool { Self.id(id, isWithin: container) }
        focusable = focusable.filter(inside)
        keyHandlers = keyHandlers.filter { inside($0.key) }
        actionHandlers = actionHandlers.filter { inside($0.key) }
        contexts = contexts.filter { inside($0.key) }
        textTargets = textTargets.filter { inside($0.key) }
        tabOrder = tabOrder.filter(inside)
        shortcuts = shortcuts.filter { inside($0.id) }
        keyPressHandlers = keyPressHandlers.filter { inside($0.key) }
        keyCaptures = keyCaptures.filter { inside($0.key) }
        clipboardHandlers = clipboardHandlers.filter { inside($0.key) }
    }

    /// The first element in tab order that is `container` or inside it (`FW-B`), or `nil`.
    func firstFocusable(within container: GlobalElementID) -> GlobalElementID? {
        for id in tabOrder {
            var cursor: GlobalElementID? = id
            while let node = cursor {
                if node == container { return id }
                cursor = node.parent
            }
        }
        return nil
    }

    private struct FocusBindingKey: Hashable {
        let slot: GlobalElementID
        let value: AnyHashable
    }

    private var focusBindings: [GlobalElementID: (slot: GlobalElementID, value: AnyHashable)] = [:]
    private var focusBindingOwners: [FocusBindingKey: GlobalElementID] = [:]

    /// The first shortcut in tree order that `event` matches, and its owner.
    func shortcut(matching event: KeyEvent) -> (GlobalElementID, ShortcutTarget)? {
        shortcuts.first { $0.target.shortcut.matches(event) }.map { ($0.id, $0.target) }
    }

    /// Whether `id` declared itself focusable this frame.
    func isFocusable(_ id: GlobalElementID) -> Bool { focusable.contains(id) }

    /// `id`'s key handler this frame, or `nil` — the lookup `dispatchKey` makes
    /// at each level of the chain.
    func handler(for id: GlobalElementID) -> KeyHandler? { keyHandlers[id] }

    /// `id`'s handler for one action type this frame, or `nil` — the lookup
    /// `dispatchAction` makes at each level of the chain.
    func actionHandler(for id: GlobalElementID,
                       type: ObjectIdentifier) -> ActionHandler? {
        actionHandlers[id]?[type]
    }

    /// The key context `id` contributed this frame, or `nil`.
    func context(for id: GlobalElementID) -> KeyContext? { contexts[id] }
    /// The text field registered under `id` this frame (ruling TI-B).
    func textTarget(for id: GlobalElementID) -> TextInputTarget? { textTargets[id] }

    /// Calls `body` with the joined-selection id and element of each text target a joined member's prepaint recorded this frame
    /// (`UT-J`). Walks the text targets only, never the tree; a window with no joined selection never calls it.
    func forEachJoinedMember(_ body: (AnyHashable, GlobalElementID) -> Void) {
        for (id, target) in textTargets { if let joined = target.joined { body(joined.id, id) } }
    }

    /// How many ids declared themselves focusable — test observability, and the
    /// only way to assert that registration happened for an element that binds
    /// no key handler.
    var focusableCount: Int { focusable.count }

    /// Every id that registered `onKeyPress` handlers this frame, in written
    /// order (ruling `KF-C`) — the lookup `dispatchKeyPress` makes at each
    /// level of the key chain.
    private var keyPressHandlers: [GlobalElementID: [KeyPressHandler]] = [:]

    /// Every id whose layer is a key capture layer this frame (`TRM-U`).
    private var keyCaptures: [GlobalElementID: KeyCapture] = [:]

    /// `id`'s key capture, or `nil` when its layer is none.
    func keyCapture(for id: GlobalElementID) -> KeyCapture? { keyCaptures[id] }

    /// How many ids registered a key capture: with none, a key event walks no chain for one.
    var keyCaptureCount: Int { keyCaptures.count }

    /// `id`'s `onKeyPress` handlers this frame, in written order.
    func keyPresses(for id: GlobalElementID) -> [KeyPressHandler] { keyPressHandlers[id] ?? [] }

    /// How many ids registered `onKeyPress` handlers this frame: with none, a
    /// key event walks no chain for them.
    var keyPressCount: Int { keyPressHandlers.count }

    /// Every id that registered clipboard handlers this frame (`CB-M`), behind
    /// the one disabled gate like everything here.
    private var clipboardHandlers: [GlobalElementID: ClipboardAttachment] = [:]

    /// `id`'s clipboard handlers this frame, or `nil`.
    func clipboardHandler(for id: GlobalElementID) -> ClipboardAttachment? { clipboardHandlers[id] }

    /// How many ids registered clipboard handlers, counted apart from
    /// `keyPressCount` (`CB-M`): with none, a key event walks no chain for them.
    var clipboardRegionCount: Int { clipboardHandlers.count }
}

/// The focused element's id and every ancestor of it, **innermost first** —
/// `[focused, its parent, …, the root]`, and empty when nothing is focused.
///
/// **Derived from the id, not from a registry.** `GlobalElementID` is a
/// persistent linked list of `PathComponent` with a parent pointer, so this is a
/// walk of a structure that already exists rather than a lookup into one this
/// milestone built. Nothing has to be kept in sync, and an id that no longer
/// corresponds to a produced element still yields its ancestors (which is
/// harmless: `dispatchKey` finds no handler for any of them).
///
/// **Innermost first is the order §4.3 requires**, and it is why this is a
/// function of its own rather than a loop inside `dispatchKey`. Task 10 matches
/// context predicates against this chain and calls no handler at all, so the
/// chain has to be reachable without going through dispatch.
///
/// A `@State` slot id cannot appear here. Slots are children of their element
/// (`.child(of: elementID, at: n, name: "$state\(n)")`), so they hang *below* an
/// element and never sit on the path from one up to the root.
func focusChain(from id: GlobalElementID?) -> [GlobalElementID] {
    var chain: [GlobalElementID] = []
    var cursor = id
    while let node = cursor {
        chain.append(node)
        cursor = node.parent
    }
    return chain
}

/// Runs the first handler along `chain` that claims `event`, and reports
/// whether one did.
///
/// **Innermost first**, because `chain` is: the focused element gets the first
/// look and each ancestor the next, which is what "bubbling" means and is the
/// opposite of the capture phase design spec §3.5 deliberately cuts.
///
/// A free function over an explicit chain and registry, rather than a method on
/// `Window`, for `topmostOpaqueHitbox(in:at:)`'s reason: the ranking rule is the
/// interesting part and a test should be able to drive it without building a
/// window, a device and a frame.
@MainActor
func dispatchKey(_ event: KeyEvent, along chain: [GlobalElementID],
                 in registry: FocusRegistry) -> Bool {
    for id in chain {
        guard let handler = registry.handler(for: id) else { continue }
        // Each level owns its own handler's dispatch (ruling ID-F).
        if StateDispatch.dispatching(to: id, { handler(event) }) { return true }
    }
    return false
}
