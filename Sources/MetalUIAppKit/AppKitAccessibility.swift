#if os(macOS)
import AppKit
import MetalUICore
import MetalUIPlatform

// The AppKit half of the accessibility bridge (spec
// `docs/superpowers/specs/2026-09-15-accessibility-bridge-design.md`, lane 2;
// rulings AB-B, AB-D, AB-E, AB-H, AB-J, AB-K, AB-L, AB-N, AB-W, AB-X, AB-AB,
// AB-AC in `docs/superpowers/2026-09-15-accessibility-bridge-decisions.md`).
//
// **Shape.** `Window` pushes an `AccessibilityTree` value per changed frame
// through `AppKitWindow.publishAccessibilityTree`, which lands in
// `AppKitAccessibilityBridge.publish`. The host view (`MetalHostView`) is an
// `AXGroup` whose children, hit test and focused element come from the bridge.
// Every other node is an `AppKitAccessibilityElement` the bridge creates **the
// first time a client is handed it** and keeps per `AccessibilityNodeID` for as
// long as the id stays published. Every attribute is read from the bridge's
// current tree at query time; nothing is copied into an element on publish.
//
// **Ownership (AB-D).** `AppKitWindow` and the host view hold the bridge
// strongly; the bridge holds the host view weakly and its vended elements
// strongly until they detach; an element holds the bridge weakly. A detached
// element is retained only by whichever client still holds it.

/// Runs `body` with `object` on the main actor when called on the main thread,
/// and answers `fallback` without running it anywhere else (ruling AB-AE).
///
/// **Why every override needs it.** AppKit's `NSAccessibility` protocol and
/// `NSAccessibilityElement` carry no main-actor annotation, so every override
/// below — on `MetalHostView` too — is **nonisolated**, and a body reading the
/// bridge's `@MainActor` tree warns. The committed overrides probe typechecked
/// constant bodies and could not see it
/// (`docs/probes/appkit-accessibility-override-isolation-typecheck.swift`).
///
/// **Why a fallback, not a trap or a hop.** An out-of-process client's hit test
/// arrived on the main thread in all three runs of
/// `docs/probes/appkit-accessibility-override-isolation.swift`'s arm B, so the
/// fallback is expected to be unreachable. But that arm observed one entry
/// point, nothing documents the rest, `MainActor.assumeIsolated` alone
/// would trap if it were reached (CLAUDE.md's SIGTRAP history), and
/// `DispatchQueue.main.sync` would deadlock against a main thread waiting on
/// the caller. So an off-main query is answered "nothing": no element, no
/// action, no activation. `anOffMainThreadQueryAnswersNothingAndDoesNotTrap`
/// pins it.
///
/// **The box.** `assumeIsolated` requires a `Sendable` result and an override
/// returns `Any?`; `MainThreadAnswer` is built and unwrapped on the main thread,
/// so its `@unchecked Sendable` is never exercised across threads.
///
/// **Why `object` is a parameter.** A body capturing `self` from the nonisolated
/// override is rejected (`sending 'self' risks causing data races`, arm A's
/// `-D CAPTURE`); handing it in boxed is not.
nonisolated func mainActorAnswer<Object: AnyObject, T>(_ object: Object, fallback: T,
                                                       _ body: @MainActor (Object) -> T) -> T {
    guard Thread.isMainThread else { return fallback }
    let boxed = MainThreadAnswer(value: object)
    return MainActor.assumeIsolated { MainThreadAnswer(value: body(boxed.value)) }.value
}

/// See `mainActorAnswer(_:fallback:_:)`.
struct MainThreadAnswer<T>: @unchecked Sendable { let value: T }

/// Posts NSAccessibility notifications. A seam so tests can record what is
/// posted without an AX server.
@MainActor protocol AccessibilityNotificationPosting: AnyObject {
    func post(_ notification: NSAccessibility.Notification, for element: Any)
}

@MainActor final class SystemAccessibilityNotificationPoster: AccessibilityNotificationPosting {
    func post(_ notification: NSAccessibility.Notification, for element: Any) {
        NSAccessibility.post(element: element, notification: notification)
    }
}

/// Whether a screen reader is known to be running: the bridge's second
/// activation trigger (AB-B).
@MainActor protocol AccessibilityClientSignal: AnyObject {
    /// Calls `handler` with the current value **before returning**, then on
    /// every change, possibly after a main-actor hop (AB-AB).
    func observe(_ handler: @escaping @MainActor (Bool) -> Void)
}

/// `NSWorkspace.isVoiceOverEnabled`, observed.
///
/// **Exactly the spelling `docs/probes/appkit-voiceover-signal-isolation.swift`
/// typechecks with zero `warning:` lines** (AB-AB). The initial value is read
/// and delivered synchronously, AFTER the observation is installed, so a flip
/// between the two arrives late rather than being lost. A later change hops to
/// the main actor through a `Task` carrying only a `Bool`. Two spellings that
/// look simpler are wrong: `.initial` with the handler called inside the KVO
/// closure warns `[#ActorIsolatedCall]` (and `-warnings-as-errors` still exits
/// 0 on it), and `MainActor.assumeIsolated` would trap if KVO ever delivered off
/// the main thread, which nothing documents it does not.
@MainActor final class VoiceOverSignal: AccessibilityClientSignal {
    private var observation: NSKeyValueObservation?

    func observe(_ handler: @escaping @MainActor (Bool) -> Void) {
        observation = NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: [.new]) { _, change in
            let value = change.newValue ?? false
            Task { @MainActor in handler(value) }
        }
        handler(NSWorkspace.shared.isVoiceOverEnabled)
    }
}

@MainActor final class AppKitAccessibilityBridge {
    weak var hostView: NSView?
    var poster: any AccessibilityNotificationPosting

    /// The window's request handler (`PlatformWindow.onAccessibilityRequest`).
    ///
    /// **Assigning it delivers a pending activation, once** (AB-B). The signal
    /// reports a running screen reader inside this bridge's initializer, which
    /// `AppKitWindow.init` runs before `Window.init` assigns this handler: at
    /// that moment nobody is listening, so the bridge records `isActive` and
    /// sends the `.activate` here, synchronously, with no run-loop turn.
    var onRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)? {
        didSet {
            guard activationIsPending, let onRequest else { return }
            activationIsPending = false
            _ = onRequest(.activate)
        }
    }

    /// Retained: `VoiceOverSignal` owns the KVO observation.
    private let signal: any AccessibilityClientSignal

    /// Set by the first trigger and never cleared (AB-B).
    private(set) var isActive = false
    private var activationIsPending = false

    /// The last published tree. Stored on every publish, active or not.
    private(set) var tree = AccessibilityTree.empty

    /// Only elements a client has been handed (AB-X). Never pre-populated, and
    /// an element leaves this map exactly when it detaches.
    private(set) var elements: [AccessibilityNodeID: AppKitAccessibilityElement] = [:]

    /// The wrapper of a hosted native view by token, set by the window with its first hosted view (`NV-I`); `nil` for a window
    /// that hosts none.
    var nativeClip: ((NativeViewToken) -> HostedViewClip?)?

    /// Child → parent over `tree`, rebuilt on a structural publish only.
    private(set) var parents: [AccessibilityNodeID: AccessibilityNodeID] = [:]

    /// Whether a client read a children list, a hit test or the focused element
    /// since the last `.layoutChanged` (AB-K's coalescing). The activating query
    /// counts.
    private var clientHasReadSinceLayoutChanged = false

    /// Elements ever created. Test observable (AB-M).
    private(set) var createdElementCount = 0
    /// Publishes, while active, whose structure differed. Test observable.
    private(set) var structuralPublishCount = 0
    /// Publishes, while active, that changed geometry at most. Test observable.
    private(set) var geometryPublishCount = 0

    init(signal: any AccessibilityClientSignal, poster: any AccessibilityNotificationPosting) {
        self.signal = signal
        self.poster = poster
        // Synchronous for the current value (AB-AB): a window opened under a
        // running screen reader is active before this initializer returns.
        signal.observe { [weak self] running in
            if running { self?.activateIfNeeded() }
        }
    }

    /// Sends `.activate` the first time, or parks it until `onRequest` is
    /// assigned. Every later call is a no-op: activation is sticky.
    func activateIfNeeded() {
        guard !isActive else { return }
        isActive = true
        if let onRequest {
            _ = onRequest(.activate)
        } else {
            activationIsPending = true
        }
    }

    /// A client read something whose answer a later structural change could
    /// invalidate: arms one `.layoutChanged`.
    func noteClientRead() { clientHasReadSinceLayoutChanged = true }

    /// Replaces the tree clients read (AB-K).
    ///
    /// 1. Same structure (only geometry differs): store it and return. **No
    ///    element is touched and nothing is posted**; frames are read lazily.
    /// 2. Otherwise store it and rebuild `parents`. Before activation, return.
    /// 3. Diff, then post in this order: one `.uiElementDestroyed` per removed
    ///    id that had a vended element (detaching it); one `.layoutChanged` on
    ///    the host if the structure changed and a client read since the last
    ///    one; `.titleChanged` / `.valueChanged` / `.rowCountChanged` per changed
    ///    id with a vended element; one `.focusedUIElementChanged` on the new
    ///    focus (vending it), or on the host when focus clears. Nothing for a
    ///    created id.
    func publish(_ new: AccessibilityTree) {
        let old = tree
        tree = new
        if new.hasSameStructure(as: old) {
            if isActive { geometryPublishCount += 1 }
            return
        }
        rebuildParents()
        guard isActive else { return }
        structuralPublishCount += 1

        let changes = AccessibilityTreeChanges(from: old, to: new)
        for id in changes.removed {
            guard let element = elements.removeValue(forKey: id), let last = old.nodes[id] else { continue }
            element.detach(lastNode: last, lastGeometry: old.geometry[id])
            poster.post(.uiElementDestroyed, for: element)
        }
        if changes.structureChanged, clientHasReadSinceLayoutChanged, let hostView {
            clientHasReadSinceLayoutChanged = false
            poster.post(.layoutChanged, for: hostView)
        }
        for id in changes.labelChanged { if let element = elements[id] { poster.post(.titleChanged, for: element) } }
        for id in changes.valueChanged { if let element = elements[id] { poster.post(.valueChanged, for: element) } }
        for id in changes.rowCountChanged {
            if let element = elements[id] { poster.post(.rowCountChanged, for: element) }
        }
        if changes.focusChanged {
            if let focused = new.focused, new.nodes[focused] != nil {
                poster.post(.focusedUIElementChanged, for: element(for: focused))
            } else if let hostView {
                poster.post(.focusedUIElementChanged, for: hostView)
            }
        }
    }

    private func rebuildParents() {
        parents.removeAll(keepingCapacity: true)
        for (id, node) in tree.nodes {
            for child in node.children { parents[child] = id }
        }
    }

    /// The element for a published id, created and kept the first time it is
    /// asked for. **Only a client read or a focus post calls this** (AB-X):
    /// `publish` never creates an element for any other reason.
    func element(for id: AccessibilityNodeID) -> AppKitAccessibilityElement {
        if let existing = elements[id] { return existing }
        let created = AppKitAccessibilityElement(id: id, bridge: self)
        elements[id] = created
        createdElementCount += 1
        return created
    }

    /// The roots' elements, in published order. Reading does not activate;
    /// the host view's override does that. A root that is a hosted native view's node is vended as the view (`NV-I`).
    func rootElements() -> [Any] { tree.roots.flatMap { vended($0) } }

    /// The hosted view a node stands for, when it is shown: the wrapper's view, not hidden and in a window (`NV-I`).
    func nativeView(for id: AccessibilityNodeID) -> NSView? {
        guard let token = tree.nativeViews[id], let clip = nativeClip?(token), !clip.isHidden, clip.window != nil
        else { return nil }
        return clip.hosted
    }

    /// What a client is handed for `id` (`NV-I`): the node's element, or for a node standing for a hosted native view the
    /// view's own unignored accessibility elements **in its place** (`NSAccessibility.unignoredChildren(from:)`, so a view
    /// that is not itself an element offers the elements below it and one with none offers nothing, as SwiftUI's does: probe
    /// R10.2). A node whose view is hidden or not yet attached is its own element. The node's label reaches the view's one
    /// element as it does in SwiftUI (probe R10.4).
    func vended(_ id: AccessibilityNodeID) -> [Any] {
        guard let view = nativeView(for: id) else { return [element(for: id)] }
        let exposed = NSAccessibility.unignoredChildren(from: [view])
        if let label = tree.nodes[id]?.label, exposed.count == 1, let object = exposed.first as? any NSAccessibilityProtocol,
           object.accessibilityLabel() != label {
            object.setAccessibilityLabel(label)
        }
        return exposed
    }

    /// The accessibility parent of a hosted view: the element of the node's parent, the host view for a root node or before
    /// activation (`NV-I`, probe R10.1: a hosted view's `AXParent` is the hosting view). `HostedViewClip.accessibilityParent`
    /// answers this, so a client climbing from the view re-enters MetalUI's tree.
    func accessibilityParent(forNativeView token: NativeViewToken) -> Any? {
        guard isActive, let node = tree.nativeViews.first(where: { $0.value == token })?.key else { return hostView }
        if let parent = parents[node] { return element(for: parent) }
        return hostView
    }

    /// The published element whose **visible** frame contains `screenPoint`
    /// with the greatest `(layer, order)` — click dispatch's own ranking — or
    /// `nil` when none does (AB-W). An unclipped frame never ranks: a `List`'s
    /// overscan rows lie inside the list's frame and outside what anyone can see.
    func hitTest(screenPoint: NSPoint) -> Any? {
        guard let hostView, let window = hostView.window else { return nil }
        let local = hostView.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let x = Float(local.x), y = Float(local.y)
        var best: (id: AccessibilityNodeID, layer: Int, order: Int)?
        for (id, geometry) in tree.geometry {
            let visible = geometry.visibleFrame
            guard x >= visible.origin.x.value, x < visible.origin.x.value + visible.size.width.value,
                  y >= visible.origin.y.value, y < visible.origin.y.value + visible.size.height.value
            else { continue }
            if let current = best, (current.layer, current.order) >= (geometry.layer, geometry.order) { continue }
            best = (id, geometry.layer, geometry.order)
        }
        guard let best else { return nil }
        // A hosted view's node: the view answers for its own subtree (`NV-I`), and a view with no element is no hit.
        if let view = nativeView(for: best.id) {
            return view.accessibilityHitTest(screenPoint) ?? NSAccessibility.unignoredChildren(from: [view]).first
        }
        return element(for: best.id)
    }

    /// The focused element, or `nil` before activation or when nothing is
    /// focused — the host view then answers itself (AB-J's recorded divergence:
    /// SwiftUI reports its first focusable node).
    func focusedElement() -> Any? {
        guard isActive, let focused = tree.focused, tree.nodes[focused] != nil else { return nil }
        // A focused hosted view: the first responder's unignored ancestor, the field editor's text field, the page's focused
        // element (`NV-I`).
        if let view = nativeView(for: focused) {
            if let responder = view.window?.firstResponder, responder is NSView, (responder as? NSView)?.isDescendant(of: view) == true,
               let element = NSAccessibility.unignoredAncestor(of: responder) { return element }
            return vended(focused).first
        }
        return element(for: focused)
    }

    /// `rect`, in the host view's content space, converted to screen coordinates
    /// **now** (AB-E): a window move publishes nothing, so nothing screen-space
    /// may be stored. The host view is flipped, so `convert(_:to:)` does the
    /// flip. `.zero` once the host view or its window is gone.
    func screenFrame(forContentRect rect: Bounds<Pixels>) -> NSRect {
        guard let hostView, let window = hostView.window else { return .zero }
        let local = NSRect(x: CGFloat(rect.origin.x.value), y: CGFloat(rect.origin.y.value),
                           width: CGFloat(rect.size.width.value), height: CGFloat(rect.size.height.value))
        return window.convertToScreen(hostView.convert(local, to: nil))
    }
}

/// One published node, as a client holds it.
///
/// **Attached**, it answers every attribute from its bridge's current tree.
/// **Detached** — its id left the tree (AB-D) — it has no parent and no
/// children, refuses every action, and keeps describing what it last was: its
/// last role, label and value, and its last content rect converted through the
/// host view while that view is alive (probe arm 12). A detached element is
/// never reattached; an id that returns gets a new object.
///
/// **Two layers.** Each NSAccessibility override is nonisolated (AppKit's
/// protocol is) and does one thing: hand `self` to `mainActorAnswer`, which runs
/// the matching `@MainActor` method below on the main thread (AB-AE). The logic
/// lives in those methods.
@MainActor final class AppKitAccessibilityElement: NSAccessibilityElement {
    let id: AccessibilityNodeID
    weak var bridge: AppKitAccessibilityBridge?
    private(set) var lastNode: AccessibilityNode
    private(set) var lastGeometry: AccessibilityGeometry
    private(set) var isDetached = false

    init(id: AccessibilityNodeID, bridge: AppKitAccessibilityBridge) {
        self.id = id
        self.bridge = bridge
        let zero = Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0)))
        lastNode = bridge.tree.nodes[id] ?? AccessibilityNode(role: .group)
        lastGeometry = bridge.tree.geometry[id] ?? AccessibilityGeometry(frame: zero, visibleFrame: zero)
        super.init()
    }

    /// Called by the bridge on the first publish without this id, with the
    /// last tree's values for it.
    func detach(lastNode: AccessibilityNode, lastGeometry: AccessibilityGeometry?) {
        isDetached = true
        self.lastNode = lastNode
        if let lastGeometry { self.lastGeometry = lastGeometry }
    }

    /// The live node while attached, else the last one.
    var node: AccessibilityNode {
        guard !isDetached, let live = bridge?.tree.nodes[id] else { return lastNode }
        return live
    }

    private var liveBridge: AppKitAccessibilityBridge? { isDetached ? nil : bridge }

    // MARK: Overrides (nonisolated; AB-AE)

    override func accessibilityRole() -> NSAccessibility.Role? { mainActorAnswer(self, fallback: nil) { $0.role } }
    override func accessibilityLabel() -> String? { mainActorAnswer(self, fallback: nil) { $0.node.label } }
    override func accessibilityValue() -> Any? { mainActorAnswer(self, fallback: nil) { $0.value } }
    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { mainActorAnswer(self, fallback: false) { $0.node.isEnabled } }
    override func isAccessibilitySelected() -> Bool { mainActorAnswer(self, fallback: false) { $0.node.isSelected } }
    override func accessibilityParent() -> Any? { mainActorAnswer(self, fallback: nil) { $0.parent } }
    override func accessibilityChildren() -> [Any]? { mainActorAnswer(self, fallback: []) { $0.children } }
    override func accessibilityFrame() -> NSRect { mainActorAnswer(self, fallback: .zero) { $0.screenFrame } }
    override func accessibilityRowCount() -> Int { mainActorAnswer(self, fallback: 0) { $0.node.rowCount ?? 0 } }
    override func accessibilityRows() -> [Any]? { mainActorAnswer(self, fallback: []) { $0.rows(visibleOnly: false) } }
    override func accessibilityVisibleRows() -> [Any]? {
        mainActorAnswer(self, fallback: []) { $0.rows(visibleOnly: true) }
    }
    override func accessibilityIndex() -> Int { mainActorAnswer(self, fallback: 0) { $0.node.rowIndex ?? 0 } }
    // A data table (`Table`, ruling `TBL-T`): its column count, its header row and the header cells, a body cell's row and column
    // ranges, and a header cell's sort direction. There are no `AXColumn` elements (divergence 1107).
    override func accessibilityColumnCount() -> Int { mainActorAnswer(self, fallback: 0) { $0.node.columnCount ?? 0 } }
    override func accessibilityHeader() -> Any? { mainActorAnswer(self, fallback: nil) { $0.headerElement } }
    override func accessibilityColumnHeaderUIElements() -> [Any]? {
        mainActorAnswer(self, fallback: []) { $0.columnHeaderElements }
    }
    override func accessibilityRowIndexRange() -> NSRange {
        mainActorAnswer(self, fallback: NSRange(location: NSNotFound, length: 0)) { element in
            element.node.rowIndex.map { NSRange(location: $0, length: 1) } ?? NSRange(location: NSNotFound, length: 0)
        }
    }
    override func accessibilityColumnIndexRange() -> NSRange {
        mainActorAnswer(self, fallback: NSRange(location: NSNotFound, length: 0)) { element in
            element.node.columnIndex.map { NSRange(location: $0, length: 1) } ?? NSRange(location: NSNotFound, length: 0)
        }
    }
    override func accessibilitySortDirection() -> NSAccessibilitySortDirection {
        mainActorAnswer(self, fallback: .unknown) { element in
            switch element.node.sortDirection {
            case .ascending?: .ascending
            case .descending?: .descending
            case nil: .unknown
            }
        }
    }
    override func isAccessibilityFocused() -> Bool { mainActorAnswer(self, fallback: false) { $0.isFocused } }
    override func setAccessibilityFocused(_ focused: Bool) {
        mainActorAnswer(self, fallback: ()) { $0.requestFocus(focused) }
    }
    // A split view's divider (`HS-K`, probe `swiftui-split-divider-ax.swift`): `AXMinValue` 0, `AXMaxValue` the pair's total,
    // `AXOrientation`, and a settable `AXValue`, as `NSSplitViewSplitter` answers.
    override func accessibilityMinValue() -> Any? {
        mainActorAnswer(self, fallback: nil) { $0.node.numericRange.map { NSNumber(value: $0.lowerBound) } }
    }
    override func accessibilityMaxValue() -> Any? {
        mainActorAnswer(self, fallback: nil) { $0.node.numericRange.map { NSNumber(value: $0.upperBound) } }
    }
    override func accessibilityOrientation() -> NSAccessibilityOrientation {
        mainActorAnswer(self, fallback: .unknown) { element in
            switch element.node.orientation {
            case .vertical?: .vertical
            case .horizontal?: .horizontal
            case nil: .unknown
            }
        }
    }
    // A split divider takes a number (`HS-K`), an editable field a string (`AB-AI`).
    override func setAccessibilityValue(_ value: Any?) {
        // Boxed for the hop's `Sendable` check, as `setAccessibilitySelectedRows` does.
        let boxed = MainThreadAnswer(value: (number: (value as? NSNumber)?.doubleValue, text: Self.string(value)))
        mainActorAnswer(self, fallback: ()) { element in
            if element.node.actions.contains(.setText) {
                guard let text = boxed.value.text else { return }
                _ = element.perform(.setText, .setText(element.id, text))
            } else {
                guard let number = boxed.value.number else { return }
                _ = element.perform(.setValue, .setValue(element.id, number))
            }
        }
    }
    override func setAccessibilitySelectedText(_ text: String?) {
        mainActorAnswer(self, fallback: ()) { element in
            guard let text, element.node.textSelection != nil else { return }
            _ = element.perform(.setText, .replaceSelectedText(element.id, text))
        }
    }
    override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        mainActorAnswer(self, fallback: ()) { element in
            guard element.node.textSelection != nil, range.location != NSNotFound, range.location >= 0, range.length >= 0
            else { return }
            let (end, overflow) = range.location.addingReportingOverflow(range.length)
            _ = element.perform(.setText, .setSelectedTextRange(element.id, range.location..<(overflow ? Int.max : end)))
        }
    }
    /// A string value a client wrote, plain or attributed.
    private nonisolated static func string(_ value: Any?) -> String? {
        (value as? String) ?? (value as? NSAttributedString)?.string
    }
    // A selectable `Text` (`TXS-G`, probe `X1`): the three text-area attributes, on every selectable `Text` — the range
    // `{NSNotFound, 0}` with nothing selected. A selectable `Text`'s selection is read-only here (divergence); an editable
    // field's is settable (`AB-AI`).
    override func accessibilitySelectedTextRange() -> NSRange {
        mainActorAnswer(self, fallback: NSRange(location: NSNotFound, length: 0)) { element in
            guard let selection = element.node.textSelection?.range else { return NSRange(location: NSNotFound, length: 0) }
            return NSRange(location: selection.lowerBound, length: selection.count)
        }
    }
    override func accessibilitySelectedText() -> String? {
        mainActorAnswer(self, fallback: nil) { element in
            guard let selection = element.node.textSelection else { return nil }
            guard let range = selection.range, let value = element.node.value else { return "" }
            let units = Array(value.utf16)
            guard range.lowerBound >= 0, range.upperBound <= units.count else { return "" }
            return String(decoding: units[range], as: UTF16.self)
        }
    }
    override func accessibilityNumberOfCharacters() -> Int {
        mainActorAnswer(self, fallback: 0) { element in
            element.node.textSelection == nil ? 0 : (element.node.value?.utf16.count ?? 0)
        }
    }
    override func accessibilityPerformPress() -> Bool {
        mainActorAnswer(self, fallback: false) { $0.perform(.press, .press($0.id)) }
    }
    override func accessibilityPerformIncrement() -> Bool {
        mainActorAnswer(self, fallback: false) { $0.perform(.increment, .increment($0.id)) }
    }
    override func accessibilityPerformDecrement() -> Bool {
        mainActorAnswer(self, fallback: false) { $0.perform(.decrement, .decrement($0.id)) }
    }
    /// Opens the node's context menu (rulings `MN-G` item 2, `MN-W`): sends
    /// `.showMenu` for a node advertising it, `false` and nothing otherwise
    /// (C11n). Overridden for every node — `NSAccessibilityElement`'s own
    /// answer forwards to the legacy `accessibilityPerformAction:`, which it
    /// does not implement.
    override func accessibilityPerformShowMenu() -> Bool {
        mainActorAnswer(self, fallback: false) { $0.perform(.showMenu, .showMenu($0.id)) }
    }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        let answer: Bool? = mainActorAnswer(self, fallback: false) { $0.allows(selector) }
        return answer ?? super.isAccessibilitySelectorAllowed(selector)
    }

    // Plan task 12 part 2, lane 1 (`IX-AA`, `IX-AD`, `IX-AF` item 6): every
    // override below answers through `mainActorAnswer` too, and off the main
    // thread answers nothing (`theNewAppKitOverridesAnswerNothingOffTheMainThread`).
    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        mainActorAnswer(self, fallback: nil) { $0.subrole }
    }
    override func accessibilityHelp() -> String? { mainActorAnswer(self, fallback: nil) { $0.node.hint } }
    override func accessibilityIdentifier() -> String {
        mainActorAnswer(self, fallback: "") { $0.node.identifier ?? "" }
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        mainActorAnswer(self, fallback: []) { $0.customActions }
    }
    override func setAccessibilitySelected(_ selected: Bool) {
        mainActorAnswer(self, fallback: ()) { $0.requestSelection(selected) }
    }
    override func setAccessibilitySelectedRows(_ rows: [Any]?) {
        // Boxed for the hop's `Sendable` check, as `mainActorAnswer`'s own
        // result is; unwrapped on the main thread only.
        let boxed = MainThreadAnswer(value: rows ?? [])
        mainActorAnswer(self, fallback: ()) { element in
            element.requestSelectedRows(boxed.value.compactMap { ($0 as? AppKitAccessibilityElement)?.id })
        }
    }
    override func accessibilitySelectedRows() -> [Any]? {
        mainActorAnswer(self, fallback: []) { $0.selectedRows }
    }

    // An outline's rows (`OG-F`, probe `P-A1`/`P-A2`): `AXDisclosureLevel`, `AXDisclosing` (settable on a group),
    // `AXDisclosedByRow` and `AXDisclosedRows`. There is no `AXExpanded` on a row: `isAccessibilityExpanded` is not
    // overridden.
    override func accessibilityDisclosureLevel() -> Int {
        mainActorAnswer(self, fallback: 0) { $0.node.outlineLevel ?? 0 }
    }
    override func isAccessibilityDisclosed() -> Bool {
        mainActorAnswer(self, fallback: false) { $0.node.isExpanded ?? false }
    }
    override func setAccessibilityDisclosed(_ disclosed: Bool) {
        mainActorAnswer(self, fallback: ()) { $0.requestDisclosure(disclosed) }
    }
    override func accessibilityDisclosedByRow() -> Any? {
        mainActorAnswer(self, fallback: nil) { element in
            guard let bridge = element.liveBridge, let parent = element.node.disclosedBy else { return nil }
            return bridge.element(for: parent)
        }
    }
    override func accessibilityDisclosedRows() -> Any? {
        mainActorAnswer(self, fallback: nil) { $0.disclosedRows }
    }

    // MARK: Answers (main actor)

    private var role: NSAccessibility.Role {
        switch node.role {
        case .group: .group
        case .button: .button
        case .staticText: .staticText
        case .image: .image
        // SwiftUI's `List` is an `AXOutline` of `AXRow`s with subrole
        // `AXOutlineRow` (arms L1, R16, LA0; ruling `IX-AA` item 3). The
        // neutral role stays `.table`; AccessKit keeps `TABLE`.
        // A DATA table (`Table`, ruling `TBL-T`: it has a column count) is an `AXTable`, so VoiceOver announces its rows and
        // columns; SwiftUI's own is an `AXOutline` with no counts (probe `A1`), recorded in `TBL-AB`.
        case .table: node.columnCount != nil ? .table : .outline
        // A data table's header row is the table's `AXHeader` group; its other rows are `AXRow`s.
        case .row: isHeaderRow ? .group : .row
        case .textField, .secureTextField: .textField
        case .textArea: .textArea
        case .checkBox: .checkBox
        case .radioButton: .radioButton
        case .radioGroup: .radioGroup
        case .slider: .slider
        case .incrementor: .incrementor
        // `NSAccessibilityHeadingRole` is macOS 26 API; its value is SwiftUI's
        // `AXHeading` (arm T1), spelled by its raw value for macOS 14.
        case .heading: NSAccessibility.Role(rawValue: "AXHeading")
        case .link: .link
        // Menus (rulings `MN-R`, `MN-AE`): a check-box item is an `AXMenuItem`
        // whose on state is its value (the mark character has no modern
        // NSAccessibility method); `.menuButton` is SwiftUI's `Menu` (M1),
        // `.popover` its popover window's role (P2).
        case .menu: .menu
        case .menuItem, .menuItemCheckBox: .menuItem
        case .menuButton: .menuButton
        case .popover: .popover
        case .sheet: .sheet   // `SV-BA`
        // Platform services (ruling `SV-S`): a `.menu` picker is SwiftUI's
        // `AXPopUpButton` (`P0`–`P3`); a drawn alert an `AXGroup` with subrole
        // `AXDialog` — never published here, where the alert is native.
        case .popUpButton: .popUpButton
        case .alert: .group
        // C10 (ruling `LK-G`): SwiftUI's `ProgressView` is `AXProgressIndicator`
        // or `AXBusyIndicator` (probe `V7`, `V8`), its `ColorPicker` well
        // `AXColorWell` (`C1`).
        case .progressIndicator: .progressIndicator
        case .busyIndicator: .busyIndicator
        case .colorWell: .colorWell
        case .disclosureTriangle: .disclosureTriangle
        // A group row of an outline holds its triangle in one cell (`OG-F`, probe `P-A`).
        case .cell: .cell
        case .splitter: .splitter
        // A data table's header cell is an `AXButton` with subrole `AXSortButton`, as SwiftUI's is (probe `A1`).
        case .columnHeader: .button
        }
    }

    /// The parent's node, while attached.
    private var parentNode: AccessibilityNode? {
        guard let bridge = liveBridge, let parent = bridge.parents[id] else { return nil }
        return bridge.tree.nodes[parent]
    }

    /// A row of a data table (`TBL-T`): its parent has a column count.
    private var isDataTableRow: Bool { node.role == .row && parentNode?.columnCount != nil }

    /// A data table's header row: a row with no index inside a data table.
    private var isHeaderRow: Bool { isDataTableRow && node.rowIndex == nil }

    /// A data table's header row, as the table's `AXHeader`.
    private var headerElement: Any? {
        guard let bridge = liveBridge, node.columnCount != nil, (node.headerRowCount ?? 0) > 0 else { return nil }
        guard let header = node.children.first(where: {
            let child = bridge.tree.nodes[$0]
            return child?.role == .row && child?.rowIndex == nil
        }) else { return nil }
        return bridge.element(for: header)
    }

    /// The header row's cells, in column order (`AXColumnHeaderUIElements`).
    private var columnHeaderElements: [Any] {
        guard let bridge = liveBridge, node.columnCount != nil, (node.headerRowCount ?? 0) > 0,
              let header = node.children.first(where: {
                  let child = bridge.tree.nodes[$0]
                  return child?.role == .row && child?.rowIndex == nil
              }), let row = bridge.tree.nodes[header] else { return [] }
        return row.children.filter { bridge.tree.nodes[$0]?.role == .columnHeader }.map { bridge.element(for: $0) }
    }

    /// `AXOutlineRow` for a row (`IX-AA` item 3), `AXTableRow` for a data table's, `AXSortButton` for its header cells,
    /// `AXDialog` for a drawn alert (`SV-S`); nothing else has a subrole.
    private var subrole: NSAccessibility.Subrole? {
        switch node.role {
        case .row: isHeaderRow ? nil : (isDataTableRow ? .tableRow : .outlineRow)
        case .columnHeader: .sortButton
        case .secureTextField: .secureTextField   // `SCF-F`
        case .alert: .dialog
        default: nil
        }
    }

    /// One `NSAccessibilityCustomAction` per declared name, in published order,
    /// the i-th sending `.customAction(id, i)` (`IX-AD`); none once detached.
    private var customActions: [NSAccessibilityCustomAction] {
        guard liveBridge != nil else { return [] }
        return node.customActions.enumerated().map { index, name in
            NSAccessibilityCustomAction(name: name, handler: Self.customActionHandler(self, index))
        }
    }

    /// Built outside the main actor, so the closure AppKit calls is
    /// **nonisolated** and reaches the element only through `mainActorAnswer`
    /// (`AB-AE`): a closure formed in a `@MainActor` method would carry that
    /// isolation, and a call off the main thread would trap rather than answer
    /// `false`.
    private nonisolated static func customActionHandler(_ element: AppKitAccessibilityElement,
                                                        _ index: Int) -> () -> Bool {
        { [weak element] in
            guard let element else { return false }
            return mainActorAnswer(element, fallback: false) { $0.performCustomAction(index) }
        }
    }

    private func performCustomAction(_ index: Int) -> Bool {
        guard let bridge = liveBridge, node.customActions.indices.contains(index),
              let onRequest = bridge.onRequest else { return false }
        return onRequest(.customAction(id, index))
    }

    /// `true` on a selectable row asks the window to replace its list's
    /// selection with it (`IX-AA` item 1, LA2/LB3). `false` sends nothing: no
    /// SwiftUI arm deselects, and "select nothing here" has no one-row meaning.
    private func requestSelection(_ selected: Bool) {
        guard selected, allowsSelecting, let onRequest = bridge?.onRequest else { return }
        _ = onRequest(.select(id))
    }

    /// The outline's setter: exactly these rows (`IX-AA` item 1, LA3/LB2).
    private func requestSelectedRows(_ rows: [AccessibilityNodeID]) {
        guard allowsSettingSelectedRows, let onRequest = bridge?.onRequest else { return }
        _ = onRequest(.selectRows(id, rows))
    }

    /// `AXDisclosing` set: expands or collapses a group row through the window's disclosure handler (`OG-F`). Sends
    /// nothing for a row that is not a group, already in the wanted state, or disabled.
    private func requestDisclosure(_ disclosed: Bool) {
        guard liveBridge != nil, node.actions.contains(disclosed ? .expand : .collapse),
              let onRequest = bridge?.onRequest else { return }
        _ = onRequest(disclosed ? .expand(id) : .collapse(id))
    }

    /// The realised rows this row discloses, in published order (`AXDisclosedRows`); none for a leaf.
    private var disclosedRows: [Any] {
        guard let bridge = liveBridge, node.outlineLevel != nil else { return [] }
        let parentList = bridge.parents[id].flatMap { bridge.tree.nodes[$0] }
        return (parentList?.children ?? []).filter { bridge.tree.nodes[$0]?.disclosedBy == id }
            .map { bridge.element(for: $0) }
    }

    private var allowsSelecting: Bool { liveBridge != nil && node.isSelectable }

    /// A table with at least one selectable row.
    private var allowsSettingSelectedRows: Bool {
        guard let bridge = liveBridge, node.role == .table else { return false }
        return node.children.contains { bridge.tree.nodes[$0]?.isSelectable == true }
    }

    /// A table's selected rows, in published order.
    private var selectedRows: [Any] {
        guard let bridge = liveBridge, node.role == .table else { return [] }
        return node.children.filter {
            let child = bridge.tree.nodes[$0]
            return child?.role == .row && child?.isSelected == true
        }.map { bridge.element(for: $0) }
    }

    /// The node's value — **an `NSNumber` for a check box, radio button,
    /// slider, incrementor or progress indicator whose string parses as a
    /// number** (ruling `DD-U` item 1: SwiftUI's values there are numbers, TA0
    /// 0/1, SA0 5, STA0 1; `LK-G`: a progress view's fraction, `V7`), the
    /// string otherwise.
    private var value: Any? {
        let node = node
        guard let string = node.value else { return nil }
        switch node.role {
        case .checkBox, .radioButton, .slider, .incrementor, .menuItemCheckBox, .progressIndicator, .splitter:
            if let number = Double(string) { return NSNumber(value: number) }
            return string
        case .secureTextField:
            // `NSSecureTextFieldCell`'s `AXValue` is one U+F79A per character (measured, `SCF-F`), never the text; the
            // neutral value is one bullet per grapheme, so its count is what is kept.
            return String(repeating: "\u{F79A}", count: string.count)
        default:
            return string
        }
    }

    /// The parent node's element, or the host view for a root; `nil` detached.
    private var parent: Any? {
        guard let bridge = liveBridge else { return nil }
        if let parent = bridge.parents[id] { return bridge.element(for: parent) }
        return bridge.hostView
    }

    private var children: [Any] {
        guard let bridge = liveBridge else { return [] }
        bridge.noteClientRead()
        return node.children.flatMap { bridge.vended($0) }
    }

    /// Converted now, from the live geometry while attached and from the last
    /// geometry once detached (AB-D, AB-E).
    private var screenFrame: NSRect {
        guard let bridge else { return .zero }
        if !isDetached, let geometry = bridge.tree.geometry[id] {
            return bridge.screenFrame(forContentRect: geometry.frame)
        }
        return bridge.screenFrame(forContentRect: lastGeometry.frame)
    }

    /// A table's `.row` children (AB-L); with `visibleOnly`, those whose visible
    /// frame has area — a realized overscan row scrolled out of the viewport is
    /// a row, and not a visible one. A row's `accessibilityIndex` is its logical
    /// index, and a table's `accessibilityRowCount` its logical count, not
    /// anything counted here.
    private func rows(visibleOnly: Bool) -> [Any] {
        guard let bridge = liveBridge, node.role == .table else { return [] }
        bridge.noteClientRead()
        let isData = node.columnCount != nil
        return node.children.filter { child in
            guard bridge.tree.nodes[child]?.role == .row else { return false }
            // A data table's header row is its `AXHeader`, not one of its rows (`TBL-T`).
            if isData, bridge.tree.nodes[child]?.rowIndex == nil { return false }
            guard visibleOnly else { return true }
            let visible = bridge.tree.geometry[child]?.visibleFrame
            return (visible?.size.width.value ?? 0) > 0 && (visible?.size.height.value ?? 0) > 0
        }.map { bridge.element(for: $0) }
    }

    private var isFocused: Bool {
        guard let bridge = liveBridge else { return false }
        return bridge.tree.focused == id
    }

    /// `true` asks the window to move keyboard focus here, and the window
    /// refuses an element the last frame did not find focusable; the element
    /// reports the new focus once the next frame publishes it (AB-J). `false` is
    /// ignored: `Window.focus` has no "unfocus this one".
    private func requestFocus(_ focused: Bool) {
        guard focused, let bridge = liveBridge else { return }
        _ = bridge.onRequest?(.focus(id))
    }

    /// A disallowed action returns `false` without sending anything; an allowed
    /// one returns the window's answer (AB-H).
    private func perform(_ action: AccessibilityActions, _ request: MetalUIPlatform.AccessibilityRequest) -> Bool {
        guard allows(action), let onRequest = bridge?.onRequest else { return false }
        return onRequest(request)
    }

    private func allows(_ action: AccessibilityActions) -> Bool {
        liveBridge != nil && node.actions.contains(action)
    }

    /// Per instance, from the node's derived actions (AB-H): an element never
    /// advertises an action no live handler backs, and a detached one none at
    /// all. Table and row attributes are offered only by tables and rows.
    /// `nil` defers to `NSAccessibilityElement`'s answer.
    private func allows(_ selector: Selector) -> Bool? {
        switch selector {
        case #selector(NSAccessibilityElement.accessibilityPerformPress): allows(.press)
        case #selector(NSAccessibilityElement.accessibilityPerformIncrement): allows(.increment)
        case #selector(NSAccessibilityElement.accessibilityPerformDecrement): allows(.decrement)
        case #selector(NSAccessibilityElement.accessibilityPerformShowMenu): allows(.showMenu)
        case #selector(NSAccessibilityElement.accessibilityRowCount),
             #selector(NSAccessibilityElement.accessibilityRows),
             #selector(NSAccessibilityElement.accessibilityVisibleRows):
            node.role == .table
        case #selector(NSAccessibilityElement.accessibilityIndex): node.role == .row && !isHeaderRow
        // A data table's own and its cells' attributes (`TBL-T`): offered only where they mean something.
        case #selector(NSAccessibilityElement.accessibilityColumnCount),
             #selector(NSAccessibilityElement.accessibilityHeader),
             #selector(NSAccessibilityElement.accessibilityColumnHeaderUIElements): node.columnCount != nil
        case #selector(NSAccessibilityElement.accessibilityRowIndexRange): node.role == .cell && node.rowIndex != nil
        case #selector(NSAccessibilityElement.accessibilityColumnIndexRange): node.columnIndex != nil
        case #selector(NSAccessibilityElement.accessibilitySortDirection): node.role == .columnHeader
        // A split divider's range, orientation and settable value (`HS-K`); every other node keeps the default answer.
        case #selector(NSAccessibilityElement.accessibilityMinValue),
             #selector(NSAccessibilityElement.accessibilityMaxValue): node.numericRange != nil ? true : nil
        case #selector(NSAccessibilityElement.accessibilityOrientation): node.orientation != nil ? true : nil
        // Never the default answer for a setter (`AB-AI`): it would tell a client a write worked that reaches nothing.
        case #selector(NSAccessibilityElement.setAccessibilityValue(_:)):
            allows(node.role == .splitter ? .setValue : .setText)
        case #selector(NSAccessibilityElement.setAccessibilitySelectedText(_:)),
             #selector(NSAccessibilityElement.setAccessibilitySelectedTextRange(_:)):
            allows(.setText) && node.textSelection != nil
        // An outline row's disclosure attributes (`OG-F`): only a row inside an outline has them; `AXDisclosing` is
        // settable only on a group row the window would expand or collapse (a disabled list advertises neither).
        case #selector(NSAccessibilityElement.accessibilityDisclosureLevel),
             #selector(NSAccessibilityElement.isAccessibilityDisclosed),
             #selector(NSAccessibilityElement.accessibilityDisclosedByRow),
             #selector(NSAccessibilityElement.accessibilityDisclosedRows):
            node.outlineLevel != nil
        case #selector(NSAccessibilityElement.setAccessibilityDisclosed(_:)):
            liveBridge != nil && !node.actions.isDisjoint(with: [.expand, .collapse])
        // Plan task 12 part 2 (`IX-AA`, `IX-AG`): the selection setters only
        // where a list offers them, and `AXFocused` settable only where the
        // window would honour it (`isFocusable`, AB-J).
        case #selector(NSAccessibilityElement.setAccessibilitySelected(_:)): allowsSelecting
        case #selector(NSAccessibilityElement.setAccessibilitySelectedRows(_:)): allowsSettingSelectedRows
        case #selector(NSAccessibilityElement.accessibilitySelectedRows): node.role == .table
        case #selector(NSAccessibilityElement.setAccessibilityFocused(_:)): liveBridge != nil && node.isFocusable
        default: nil
        }
    }
}

/// The host view is an `AXGroup` element whose children are the published
/// roots (AB-N).
///
/// **What activates (AB-B).** `accessibilityChildren` and `accessibilityHitTest`
/// send `.activate` (once, through the bridge). `accessibilityFocusedUIElement`
/// does NOT: it is the query a focus-polling utility with no screen reader
/// makes from another process (measured,
/// `docs/probes/appkit-accessibility-activation-clients.swift`), and as a
/// trigger it would turn on per-frame collection for users who run none.
///
/// Nonisolated overrides, as on the element (AB-AE).
extension MetalHostView {
    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? {
        mainActorAnswer(self, fallback: []) { host in
            guard let bridge = host.accessibilityBridge else { return [] }
            bridge.activateIfNeeded()
            bridge.noteClientRead()
            return bridge.rootElements()
        }
    }

    /// Before activation this activates and answers the host view: the window
    /// has published nothing yet.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        mainActorAnswer(self, fallback: nil) { host in
            guard let bridge = host.accessibilityBridge else { return host }
            let wasActive = bridge.isActive
            bridge.activateIfNeeded()
            bridge.noteClientRead()
            guard wasActive else { return host }
            return bridge.hitTest(screenPoint: point) ?? host
        }
    }

    override var accessibilityFocusedUIElement: Any? {
        mainActorAnswer(self, fallback: nil) { host in
            guard let bridge = host.accessibilityBridge else { return host }
            bridge.noteClientRead()
            return bridge.focusedElement() ?? host
        }
    }
}
#endif
